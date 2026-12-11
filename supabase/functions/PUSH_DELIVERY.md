# SLIDE push delivery (FCM)

Production push delivery now uses **Google Cloud Run**, not the Supabase Edge Function sender. The migration already deployed to Supabase remains unchanged.

Implementation and deployment instructions:
- `cloud-run/push-worker/README.md`
- Worker source: `cloud-run/push-worker/index.js`

## Preserved Supabase behavior

- Every inserted `public.notifications` row is queued by the existing database trigger.
- Driver-offer notifications continue to be created by the existing assignment trigger.
- Cloud Run calls the existing service-role-only `claim_slide_push_jobs` and `finish_slide_push_job` RPCs.
- Queue claims remain atomic; stale leases are reclaimed after two minutes.
- Retry/backoff remains bounded to eight attempts.
- Device tokens are removed only after FCM explicitly reports `UNREGISTERED`.
- Flutter FCM registration and the Android `slide_ride_updates` channel are unchanged.

## Authentication change

The Cloud Run worker uses Application Default Credentials from its attached Google service identity to send FCM HTTP v1 messages. No downloaded Firebase service-account private key is required. The Supabase service-role key and a random worker shared secret are stored in Google Secret Manager; the same worker secret is stored in Supabase Vault for the scheduled pg_net call.

Do not deploy `supabase/functions/send-push` for the Cloud Run architecture. It is retained as historical implementation/reference code only.

## Production acceptance checks

1. Cloud Run `GET /healthz` returns HTTP 200.
2. Calling `POST /dispatch` without the shared secret returns HTTP 401.
3. Supabase Cron calls the Cloud Run `/dispatch` endpoint every minute.
4. A notification for a controlled test account is claimed and marked `sent` or `skipped`.
5. A physical Android test device receives the notification.

CI success or a healthy endpoint alone does not prove push delivery.
