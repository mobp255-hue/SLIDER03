#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="slider-827c3"
REPOSITORY="mobp255-hue/SLIDER03"
BRANCH="build/slide-platform"
POOL_ID="github-actions"
PROVIDER_ID="slide-push-worker"
SERVICE_ACCOUNT_NAME="slide-fcm-sender"
SERVICE_ACCOUNT="${SERVICE_ACCOUNT_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

command -v gcloud >/dev/null || { echo "ERROR: Install Google Cloud CLI first."; exit 1; }
ACTIVE_PROJECT="$(gcloud config get-value project 2>/dev/null)"
if [[ "$ACTIVE_PROJECT" != "$PROJECT_ID" ]]; then
  echo "ERROR: Active gcloud project is '$ACTIVE_PROJECT', expected '$PROJECT_ID'."
  exit 1
fi

echo "Enabling IAM, federation and FCM APIs (not Cloud Run)..."
gcloud services enable iam.googleapis.com sts.googleapis.com iamcredentials.googleapis.com fcm.googleapis.com --project="$PROJECT_ID"

PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
if ! gcloud iam service-accounts describe "$SERVICE_ACCOUNT" --project="$PROJECT_ID" >/dev/null 2>&1; then
  gcloud iam service-accounts create "$SERVICE_ACCOUNT_NAME" --display-name="SLIDE GitHub FCM sender" --project="$PROJECT_ID"
fi

if ! gcloud iam workload-identity-pools describe "$POOL_ID" --location="global" --project="$PROJECT_ID" >/dev/null 2>&1; then
  gcloud iam workload-identity-pools create "$POOL_ID" --location="global" --display-name="GitHub Actions" --project="$PROJECT_ID"
fi

if ! gcloud iam workload-identity-pools providers describe "$PROVIDER_ID" --workload-identity-pool="$POOL_ID" --location="global" --project="$PROJECT_ID" >/dev/null 2>&1; then
  gcloud iam workload-identity-pools providers create-oidc "$PROVIDER_ID" \
    --workload-identity-pool="$POOL_ID" \
    --location="global" \
    --display-name="SLIDE GitHub Actions" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.ref=assertion.ref" \
    --attribute-condition="assertion.repository == '$REPOSITORY' && assertion.ref == 'refs/heads/$BRANCH'" \
    --project="$PROJECT_ID"
fi

POOL_RESOURCE="projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL_ID}"
gcloud iam service-accounts add-iam-policy-binding "$SERVICE_ACCOUNT" \
  --role="roles/iam.workloadIdentityUser" \
  --member="principalSet://iam.googleapis.com/${POOL_RESOURCE}/attribute.repository/${REPOSITORY}" \
  --project="$PROJECT_ID"

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${SERVICE_ACCOUNT}" \
  --role="roles/firebasecloudmessaging.admin" \
  --condition=None >/dev/null

PROVIDER_FULL_NAME="${POOL_RESOURCE}/providers/${PROVIDER_ID}"
echo
echo "Google Workload Identity Federation is configured."
echo "Add these GitHub Actions repository secrets to $REPOSITORY:"
echo "GCP_WORKLOAD_IDENTITY_PROVIDER=$PROVIDER_FULL_NAME"
echo "GCP_SERVICE_ACCOUNT=$SERVICE_ACCOUNT"
echo "SUPABASE_URL=https://uhqjqtgqtbmvklcmnfeo.supabase.co"
echo "SUPABASE_SERVICE_ROLE_KEY=<your Supabase service-role key>"
echo
echo "No service-account JSON key or Google Cloud billing account is used by this setup."
