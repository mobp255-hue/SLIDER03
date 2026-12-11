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

Prerequisites:
- Google Cloud CLI installed and authenticated with an account that can enable APIs, create service accounts/secrets, grant IAM roles, and deploy Cloud Run.
- Billing enabled for Google Cloud project `slider-827c3`. Cloud Run has a no-cost usage allowance, but the project still needs an active billing account.
- Firebase Cloud Messaging API enabled for the same project.

From Codespaces:

```bash
cd /workspaces/SLIDER03/cloud-run/push-worker
bash deploy.sh
```

The script enables required APIs, creates the runtime service account if missing, grants the Firebase Cloud Messaging API Admin role, prompts privately for the Supabase service-role key, generates and stores a random worker secret, grants Secret Manager access, and deploys the service. It does not create or require a service-account private key.

The script stores the shared worker secret locally at `~/.config/slide/slide-push-worker-secret` with owner-only permissions. Keep it private; the next step is to place the same value in Supabase Vault.

The deployed Cloud Run endpoint is reachable over HTTPS because Supabase pg_net cannot mint a Google-signed Cloud Run identity token. Cloud Run invocation IAM is therefore disabled for this service, but the dispatch route rejects every request without the high-entropy `x-slide-push-secret` header. If organization policy prevents this configuration, stop and arrange a project-level exception or use an authenticated relay architecture. Do not weaken an organization-wide policy.

## Supabase schedule

After deployment, store the same worker secret in Supabase Vault under `slide_push_worker_secret` by running this from the worker directory. The script reads the secret file without displaying its contents and safely creates or updates the Vault entry:\n\n```bash\nbash configure-vault.sh\n```\n\nUse the exact Cloud Run URL printed by the deploy script:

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
