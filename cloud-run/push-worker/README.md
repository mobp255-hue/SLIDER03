# SLIDE Cloud Run FCM worker

This replaces only the old Supabase Edge Function sender. It preserves the production Supabase queue and RPC contract:

- `claim_slide_push_jobs(p_limit)`
- `finish_slide_push_job(p_job_id, p_status, p_error, p_retry_seconds, p_max_attempts)`
- `public.user_device_tokens`

The worker uses Google Application Default Credentials (ADC) from its attached Cloud Run service identity. No Firebase service-account private key or `google-services.json` is needed. The runtime service account needs `roles/firebasecloudmessaging.admin` on Firebase project `slider-827c3`.

## Runtime configuration

Required environment variables:

- `SUPABASE_URL`: `https://uhqjqtgqtbmvklcmnfeo.supabase.co`
- `SUPABASE_SERVICE_ROLE_KEY`: Supabase server-side service-role key, supplied from Google Secret Manager.
- `SLIDE_PUSH_WORKER_SECRET`: long random secret shared with Supabase Vault.

The service exposes `GET /healthz` and `POST /dispatch`. The dispatch endpoint checks the `x-slide-push-secret` header using a constant-time comparison. The HTTP endpoint must be reachable from Supabase pg_net; the shared secret is mandatory for dispatch.

## Deploy from Codespaces

Run from this directory after authenticating the Google Cloud CLI:

```bash
gcloud config set project slider-827c3
gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com iam.googleapis.com fcm.googleapis.com
gcloud iam service-accounts create slide-fcm-sender --display-name="SLIDE FCM sender"
gcloud projects add-iam-policy-binding slider-827c3 \
  --member="serviceAccount:slide-fcm-sender@slider-827c3.iam.gserviceaccount.com" \
  --role="roles/firebasecloudmessaging.admin"
```

Create Secret Manager secrets without putting values in shell history:

```bash
read -rsp "Supabase service-role key: " SUPABASE_SERVICE_ROLE_KEY; echo
printf '%s' "$SUPABASE_SERVICE_ROLE_KEY" | gcloud secrets create slide-supabase-service-role --data-file=- 2>/dev/null || printf '%s' "$SUPABASE_SERVICE_ROLE_KEY" | gcloud secrets versions add slide-supabase-service-role --data-file=-
unset SUPABASE_SERVICE_ROLE_KEY

read -rsp "SLIDE push worker secret: " SLIDE_PUSH_WORKER_SECRET; echo
printf '%s' "$SLIDE_PUSH_WORKER_SECRET" | gcloud secrets create slide-push-worker-secret --data-file=- 2>/dev/null || printf '%s' "$SLIDE_PUSH_WORKER_SECRET" | gcloud secrets versions add slide-push-worker-secret --data-file=-
unset SLIDE_PUSH_WORKER_SECRET
```

Grant the runtime identity access to those two secrets:

```bash
gcloud secrets add-iam-policy-binding slide-supabase-service-role \
  --member="serviceAccount:slide-fcm-sender@slider-827c3.iam.gserviceaccount.com" \
  --role="roles/secretmanager.secretAccessor"
gcloud secrets add-iam-policy-binding slide-push-worker-secret \
  --member="serviceAccount:slide-fcm-sender@slider-827c3.iam.gserviceaccount.com" \
  --role="roles/secretmanager.secretAccessor"
```

Deploy. Supabase pg_net cannot mint a Google-signed Cloud Run identity token, so the service is reachable over HTTPS without Cloud Run IAM invocation authentication; the random shared secret is mandatory for the dispatch route:

```bash
gcloud run deploy slide-push-worker \
  --source . \
  --region us-central1 \
  --service-account slide-fcm-sender@slider-827c3.iam.gserviceaccount.com \
  --set-env-vars SUPABASE_URL=https://uhqjqtgqtbmvklcmnfeo.supabase.co \
  --set-secrets SUPABASE_SERVICE_ROLE_KEY=slide-supabase-service-role:latest,SLIDE_PUSH_WORKER_SECRET=slide-push-worker-secret:latest \
  --no-invoker-iam-check \
  --min 0 --max 2 --concurrency 1 --timeout 300

gcloud run services describe slide-push-worker --region us-central1 --format='value(status.url)'
```

If organization policy prevents disabling the invoker check, stop and arrange a project-level exception or use an authenticated relay architecture. Do not weaken an organization-wide policy.

## Supabase schedule

Store the same worker secret in Supabase Vault under `slide_push_worker_secret`. Then schedule this job (replace the URL with the exact Cloud Run URL returned after deployment):

```sql
select cron.schedule(
  'slide-send-push-every-minute',
  '* * * * *',
  $job$
  select net.http_post(
    url := 'CLOUD_RUN_URL/dispatch',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-slide-push-secret',
      (select decrypted_secret from vault.decrypted_secrets where name = 'slide_push_worker_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  );
  $job$
);
```

Before scheduling, check for an existing job with this name to avoid duplicates. The database worker continues to claim at most 25 jobs per run. Queue retries, two-minute stale leases, and the eight-attempt ceiling remain controlled by the existing SQL RPCs.

## Validation

- `GET CLOUD_RUN_URL/healthz` returns `{"ok":true,...}`.
- An unauthenticated `POST /dispatch` returns HTTP 401.
- A test-account notification is inserted and the queue row becomes `sent` or `skipped`.
- A test Android device receives the push.
- Inspect Cloud Run logs and `public.push_notification_jobs` after the test.

Never commit secrets or service-account key files.
