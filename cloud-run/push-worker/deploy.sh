#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="slider-827c3"
REGION="${CLOUD_RUN_REGION:-us-central1}"
SERVICE="slide-push-worker"
SA_NAME="slide-fcm-sender"
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
SUPABASE_URL="https://uhqjqtgqtbmvklcmnfeo.supabase.co"
SECRET_DIR="${HOME}/.config/slide"
WORKER_SECRET_FILE="${SECRET_DIR}/slide-push-worker-secret"

command -v gcloud >/dev/null || { echo "ERROR: Install Google Cloud CLI first."; exit 1; }
command -v openssl >/dev/null || { echo "ERROR: openssl is required."; exit 1; }

ACTIVE_ACCOUNT="$(gcloud auth list --filter=status:ACTIVE --format='value(account)' | head -n 1)"
if [[ -z "$ACTIVE_ACCOUNT" ]]; then
  echo "No active Google account. Run: gcloud auth login"
  exit 1
fi

echo "Using Google account: $ACTIVE_ACCOUNT"
gcloud config set project "$PROJECT_ID"

echo "Enabling required Google APIs..."
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com secretmanager.googleapis.com \
  iam.googleapis.com fcm.googleapis.com

if ! gcloud iam service-accounts describe "$SA_EMAIL" --project="$PROJECT_ID" >/dev/null 2>&1; then
  gcloud iam service-accounts create "$SA_NAME" \
    --project="$PROJECT_ID" --display-name="SLIDE FCM sender"
fi

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_EMAIL" \
  --role="roles/firebasecloudmessaging.admin" --quiet

mkdir -p "$SECRET_DIR"
chmod 700 "$SECRET_DIR"

read -rsp "Paste the Supabase service-role key (input hidden): " SUPABASE_SERVICE_ROLE_KEY
echo
if [[ -z "$SUPABASE_SERVICE_ROLE_KEY" ]]; then
  echo "ERROR: Supabase service-role key cannot be empty."
  exit 1
fi

if [[ ! -s "$WORKER_SECRET_FILE" ]]; then
  openssl rand -hex 32 > "$WORKER_SECRET_FILE"
  chmod 600 "$WORKER_SECRET_FILE"
fi
SLIDE_PUSH_WORKER_SECRET="$(cat "$WORKER_SECRET_FILE")"

put_secret() {
  local name="$1"
  local value="$2"
  if gcloud secrets describe "$name" --project="$PROJECT_ID" >/dev/null 2>&1; then
    printf '%s' "$value" | gcloud secrets versions add "$name" \
      --project="$PROJECT_ID" --data-file=-
  else
    printf '%s' "$value" | gcloud secrets create "$name" \
      --project="$PROJECT_ID" --replication-policy=automatic --data-file=-
  fi
}

echo "Storing runtime credentials in Google Secret Manager..."
put_secret "slide-supabase-service-role" "$SUPABASE_SERVICE_ROLE_KEY"
put_secret "slide-push-worker-secret" "$SLIDE_PUSH_WORKER_SECRET"
unset SUPABASE_SERVICE_ROLE_KEY SLIDE_PUSH_WORKER_SECRET

for secret_name in slide-supabase-service-role slide-push-worker-secret; do
  gcloud secrets add-iam-policy-binding "$secret_name" \
    --project="$PROJECT_ID" \
    --member="serviceAccount:$SA_EMAIL" \
    --role="roles/secretmanager.secretAccessor" --quiet
done

echo "Deploying Cloud Run worker..."
gcloud run deploy "$SERVICE" \
  --source . \
  --project="$PROJECT_ID" \
  --region="$REGION" \
  --service-account="$SA_EMAIL" \
  --set-env-vars="SUPABASE_URL=$SUPABASE_URL" \
  --set-secrets="SUPABASE_SERVICE_ROLE_KEY=slide-supabase-service-role:latest,SLIDE_PUSH_WORKER_SECRET=slide-push-worker-secret:latest" \
  --no-invoker-iam-check \
  --min=0 --max=2 --concurrency=1 --timeout=300

SERVICE_URL="$(gcloud run services describe "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --format='value(status.url)')"

echo
echo "Cloud Run deployment complete."
echo "Service URL: $SERVICE_URL"
echo "Worker secret stored locally at: $WORKER_SECRET_FILE"
echo "Keep that file private. Use it to create the Supabase Vault secret."
