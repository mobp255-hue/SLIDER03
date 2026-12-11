# SLIDE free GitHub Actions FCM worker

This is the no-Cloud-Run, no-service-account-key delivery path for the SLIDE pilot.
It preserves the production Supabase queue and its existing RPC contract:

- `claim_slide_push_jobs(p_limit)`
- `finish_slide_push_job(p_job_id, p_status, p_error, p_retry_seconds, p_max_attempts)`
- `public.user_device_tokens`

The same Node worker can still run as an HTTP server for the historical Cloud Run
path, but GitHub Actions runs it in one-shot mode. In one-shot mode it claims one
batch (up to 25 jobs), sends FCM HTTP v1 messages, applies the existing retry
backoff, and exits.

## What remains unchanged

- Notification and driver-offer database triggers.
- Atomic queue claiming and two-minute stale-lease recovery.
- Eight-attempt retry ceiling and bounded retry delay.
- Device-token deletion only after FCM returns `UNREGISTERED`.
- Flutter FCM token registration and Android channel `slide_ride_updates`.

## No-card architecture

1. Supabase Cron calls GitHub's workflow-dispatch API once per minute.
2. GitHub Actions checks out `build/slide-platform` and runs this worker.
3. GitHub OIDC issues a short-lived identity token.
4. Google Workload Identity Federation exchanges it for short-lived Google
   credentials for the FCM sender service account.
5. The worker claims and processes one Supabase queue batch.

The repository is public, so standard GitHub-hosted Actions runners are free.
Firebase Cloud Messaging is a no-cost product. This design does not deploy Cloud
Run, does not require an active Google Cloud billing account, and does not create
or download a service-account private key. Google may still enforce organization
policies or project permissions that prevent IAM federation setup.

GitHub-hosted execution is not a continuously running server. Workflow startup
and queueing introduce latency; Supabase requests a run every minute, but
GitHub does not guarantee a one-minute start or completion time. This is a
pilot-friendly free path, not a hard real-time dispatch guarantee.

## 1. Google keyless federation setup

From the authenticated Codespaces terminal, run:

```bash
cd /workspaces/SLIDER03/cloud-run/push-worker
bash setup-workload-identity.sh
```

The script uses project `slider-827c3`, creates/reuses the service account
`slide-fcm-sender`, creates/reuses a GitHub OIDC workload identity pool/provider,
and grants only the FCM sender role plus workload-identity impersonation.
The provider condition is restricted to repository
`mobp255-hue/SLIDER03` and branch `build/slide-platform`.

This script enables IAM, STS, IAM Credentials and FCM APIs; it does not enable
Cloud Run, Cloud Build or Artifact Registry. It does not ask for billing or
payment information. If an organization policy blocks service-account creation,
pool/provider creation or IAM binding, stop and ask the Google project
administrator to permit the specific required action. Do not weaken an
organization-wide policy.

## 2. GitHub Actions repository secrets

In GitHub, open **Settings → Secrets and variables → Actions → New repository
secret** for `mobp255-hue/SLIDER03`. Add:

| Secret name | Value |
|---|---|
| `GCP_WORKLOAD_IDENTITY_PROVIDER` | Full provider resource printed by setup script |
| `GCP_SERVICE_ACCOUNT` | `slide-fcm-sender@slider-827c3.iam.gserviceaccount.com` |
| `SUPABASE_URL` | `https://uhqjqtgqtbmvklcmnfeo.supabase.co` |
| `SUPABASE_SERVICE_ROLE_KEY` | Current Supabase service-role key |

Never put the service-role key in source code, workflow YAML, issue comments or
chat. It is a GitHub Actions secret used only by the worker job.

The existing `FIREBASE_ANDROID_CONFIG_BASE64` secret is for building the Android
app and is not the Google server credential needed by this worker.

## 3. Supabase GitHub-dispatch token

Use the existing GitHub fine-grained token if it was already created. It must be
restricted to repository `SLIDER03` and have **Actions: Read and write**.
Store it in Supabase Vault with the exact name
`slide_github_actions_token`. Do not store it in the Git repository or send it
in chat. If it is already stored under another name, use that name consistently
in the SQL script instead of creating a duplicate token.

The token is used only by Supabase Cron to call GitHub's workflow-dispatch API.
It is not exposed to the GitHub worker job.

## 4. Configure the one-minute Supabase trigger

After the workflow exists on the repository's default branch and the worker
code has been merged into `build/slide-platform`, run the SQL in:

`supabase/scripts/configure_slide_github_push_cron.sql`

Run it once in the Supabase SQL Editor. It replaces any existing job with the
same name before creating the one-minute schedule. It fails safely if the Vault
secret `slide_github_actions_token` is missing.

The workflow file must exist on the repository's default branch for GitHub to
accept `workflow_dispatch`; the dispatch payload selects
`build/slide-platform` as the execution ref.

## 5. Validate

1. Manually run **Actions → SLIDE FCM Push Worker → Run workflow** and choose
   `build/slide-platform`.
2. Confirm the job authenticates through OIDC and completes the Node worker.
3. Confirm a test notification's queue row changes to `sent` or `skipped`.
4. Confirm a physical Android test device receives the push.
5. Confirm a deliberately invalid token is removed only on `UNREGISTERED`.
6. Confirm failed jobs are returned to pending with bounded retry scheduling.

A successful GitHub workflow alone does not prove push delivery. Do not mark
production notifications complete until the Android device test passes.

## Rollback

Disable the Supabase Cron job `slide-send-push-via-github` with:

```sql
select cron.unschedule(jobid)
from cron.job
where jobname = 'slide-send-push-via-github';
```

The Supabase queue, notification triggers and Flutter registration remain
untouched by this worker migration.
