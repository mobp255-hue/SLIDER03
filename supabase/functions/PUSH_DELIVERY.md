# SLIDE push delivery (FCM)

This worker sends rows from `public.notifications` through Firebase Cloud Messaging HTTP v1. It does not change booking, dispatch, fare, payment, or trip state.

## Secrets (production only)

Firebase project: `slider-827c3`.

Create a Firebase service account in Google Cloud IAM with the **Firebase Cloud Messaging API Admin** role on this project. Download its JSON private-key file to a private location in the Codespace. Do not commit it, upload it to GitHub, or put it in the Flutter app.

From the repository root, run:

```bash
read -rp "Path to Firebase service-account JSON: " FIREBASE_KEY_FILE
test -f "$FIREBASE_KEY_FILE" || { echo "File not found"; exit 1; }
jq -e '.project_id == "slider-827c3" and .client_email and .private_key' "$FIREBASE_KEY_FILE" >/dev/null || { echo "Wrong/invalid Firebase service account"; exit 1; }
PUSH_SECRET="$(openssl rand -hex 32)"
umask 077
printf 'FIREBASE_SERVICE_ACCOUNT_JSON=%s\nSLIDE_PUSH_WORKER_SECRET=%s\n' "$(jq -c . "$FIREBASE_KEY_FILE")" "$PUSH_SECRET" > /tmp/slide-push-secrets.env
npx --yes supabase@3.6.0 secrets set --project-ref uhqjqtgqtbmvklcmnfeo --env-file /tmp/slide-push-secrets.env
rm -f /tmp/slide-push-secrets.env
unset FIREBASE_KEY_FILE PUSH_SECRET
```

The Supabase Edge Function runtime already provides `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`. The Firebase private key and worker shared secret are stored only as Supabase Edge Function secrets.

## Deploy

After reviewing the migration and confirming the production extension prerequisites (see below):

```bash
npx --yes supabase@3.6.0 db push --dry-run --project-ref uhqjqtgqtbmvklcmnfeo
npx --yes supabase@3.6.0 db push --project-ref uhqjqtgqtbmvklcmnfeo
npx --yes supabase@3.6.0 functions deploy send-push --project-ref uhqjqtgqtbmvklcmnfeo --no-verify-jwt
```

The endpoint is intentionally not protected by gateway JWT validation because the scheduled database worker uses a service-to-service call. The function independently checks the private `x-slide-push-secret` header before it accesses the queue.

## Retry schedule

The migration creates the queue, enqueue trigger, driver-offer notification trigger, and service-role-only atomic claim/finish RPCs. Schedule `send-push` every minute with Supabase Cron + pg_net. Store these three values in Supabase Vault (never in a migration or Git):
- `slide_project_url`: `https://uhqjqtgqtbmvklcmnfeo.supabase.co`
- `slide_push_gateway_key`: the project's server-side Supabase secret/service-role API key
- `slide_push_worker_secret`: the same random value used for `SLIDE_PUSH_WORKER_SECRET`

Once Vault secrets are created, schedule:

```sql
select cron.schedule(
  'slide-send-push-every-minute',
  '* * * * *',
  $job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'slide_project_url')
      || '/functions/v1/send-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', (select decrypted_secret from vault.decrypted_secrets where name = 'slide_push_gateway_key'),
      'x-slide-push-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'slide_push_worker_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 10000
  );
  $job$
);
```

Before scheduling, confirm `pg_cron`, `pg_net`, and `supabase_vault` are installed and `cron.schedule`, `net.http_post`, and `vault.decrypted_secrets` exist in the target production database. If an extension is missing, enable it in Supabase Database > Extensions first.

## Behavior and safeguards

- Every newly inserted in-app notification is queued automatically.
- Driver assignment rows entering `offered` create a driver notification, which is queued by the same trigger.
- Queue claims use `FOR UPDATE SKIP LOCKED`; stale processing leases are reclaimed after two minutes.
- Retries use bounded exponential backoff, up to eight attempts.
- Device tokens are deleted only for FCM's explicit `UNREGISTERED` response.
- The function processes at most 25 jobs per invocation and sends to every registered device for the recipient.
- Android notification channel: `slide_ride_updates`.

## Validation

After deployment, insert a test notification for a test account with a registered Android device, then inspect:
```sql
select status, attempt_count, last_error, created_at, updated_at
from public.push_notification_jobs
order by created_at desc
limit 20;

select jobname, schedule, active
from cron.job
where jobname = 'slide-send-push-every-minute';
```

Confirm a test push appears on a physical Android device. CI build success alone does not prove FCM delivery.
