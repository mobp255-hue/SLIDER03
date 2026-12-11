# SLIDE push delivery (FCM)

The selected no-card pilot architecture uses **GitHub Actions + Google Workload Identity Federation** to send FCM HTTP v1 messages. It does not deploy Cloud Run or require a service-account private key.

Implementation:
- Worker: `cloud-run/push-worker/index.js`
- GitHub workflow: `.github/workflows/slide-push-worker.yml`
- Google federation setup: `cloud-run/push-worker/setup-workload-identity.sh`
- Supabase Cron setup: `supabase/scripts/configure_slide_github_push_cron.sql`
- Full operator guide: `cloud-run/push-worker/README.md`

## Preserved Supabase and Flutter behavior

- Every inserted `public.notifications` row is enqueued by the existing DB trigger.
- Driver-offer notifications continue to be created by the existing assignment trigger.
- The worker calls the service-role-only `claim_slide_push_jobs` and `finish_slide_push_job` RPCs.
- Queue claims remain atomic; stale leases are reclaimed after two minutes.
- Retry/backoff remains bounded to eight attempts.
- Device tokens are removed only after FCM explicitly reports `UNREGISTERED`.
- Flutter FCM registration and Android channel `slide_ride_updates` are unchanged.

## Runtime and authentication

Supabase Cron dispatches the GitHub Actions workflow. GitHub OIDC and Google Workload Identity Federation provide short-lived Google credentials to the worker. The Supabase service-role key is stored as a GitHub Actions repository secret; the GitHub fine-grained Actions-write token is stored in Supabase Vault.

The old Cloud Run deployment files remain for reference only and must not be used for this no-billing setup. Do not deploy `supabase/functions/send-push` for this architecture.

## Production acceptance checks

1. The GitHub Actions worker authenticates via OIDC without a JSON key.
2. Supabase Cron successfully dispatches the workflow.
3. A controlled test notification is claimed and marked `sent` or `skipped`.
4. A physical Android test device receives the notification.
5. Retry and invalid-token cleanup behavior is verified.

GitHub-hosted execution introduces queue/startup latency and is not a hard real-time delivery guarantee. Keep this limitation in mind for live driver offers.
