-- Run once in the Supabase SQL Editor after storing the GitHub fine-grained
-- token in Supabase Vault as slide_github_actions_token.
-- Token permissions: repository SLIDER03 only; Actions: Read and write.
-- This calls GitHub workflow_dispatch every minute. The workflow processes one
-- atomic batch (up to 25 jobs) and uses Google Workload Identity Federation.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM vault.secrets WHERE name = 'slide_github_actions_token'
  ) THEN
    RAISE EXCEPTION 'Missing Vault secret slide_github_actions_token. Store the GitHub Actions token in Supabase Vault first.';
  END IF;

  PERFORM cron.unschedule(jobid)
  FROM cron.job
  WHERE jobname = 'slide-send-push-via-github';

  PERFORM cron.schedule(
    'slide-send-push-via-github',
    '* * * * *',
    $job$
      SELECT net.http_post(
        url := 'https://api.github.com/repos/mobp255-hue/SLIDER03/actions/workflows/slide-push-worker.yml/dispatches',
        headers := jsonb_build_object(
          'Accept', 'application/vnd.github+json',
          'Authorization', 'Bearer ' || (
            SELECT decrypted_secret
            FROM vault.decrypted_secrets
            WHERE name = 'slide_github_actions_token'
          ),
          'X-GitHub-Api-Version', '2022-11-28',
          'Content-Type', 'application/json'
        ),
        body := '{"ref":"build/slide-platform"}'::jsonb,
        timeout_milliseconds := 10000
      );
    $job$
  );
END;
$$;
