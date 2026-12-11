BEGIN;

CREATE TABLE IF NOT EXISTS public.push_notification_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notification_id uuid NOT NULL UNIQUE REFERENCES public.notifications(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','processing','sent','skipped','failed')),
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  next_attempt_at timestamptz NOT NULL DEFAULT now(),
  locked_at timestamptz,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_push_jobs_due
  ON public.push_notification_jobs(next_attempt_at, created_at)
  WHERE status IN ('pending','failed','processing');

ALTER TABLE public.push_notification_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.push_notification_jobs FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.push_notification_jobs TO service_role;

CREATE OR REPLACE FUNCTION public.enqueue_notification_push()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  INSERT INTO public.push_notification_jobs(notification_id, user_id)
  VALUES (NEW.id, NEW.user_id)
  ON CONFLICT (notification_id) DO NOTHING;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.enqueue_notification_push() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notifications_enqueue_push ON public.notifications;
CREATE TRIGGER trg_notifications_enqueue_push
AFTER INSERT ON public.notifications
FOR EACH ROW EXECUTE FUNCTION public.enqueue_notification_push();

-- Existing dispatch creates assignment rows but no driver-facing notification.
-- This adds only a notification side effect; dispatch eligibility and status remain untouched.
CREATE OR REPLACE FUNCTION public.notify_driver_of_offer()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid;
  v_booking public.bookings;
  v_service_name text;
BEGIN
  IF NEW.status <> 'offered' OR (TG_OP = 'UPDATE' AND OLD.status = 'offered') THEN
    RETURN NEW;
  END IF;

  SELECT dp.user_id INTO v_user_id
  FROM public.driver_profiles dp
  WHERE dp.id = NEW.driver_id;

  SELECT b.* INTO v_booking
  FROM public.bookings b
  WHERE b.id = NEW.booking_id;

  SELECT s.name INTO v_service_name
  FROM public.bookings b
  JOIN public.services s ON s.id = b.service_id
  WHERE b.id = NEW.booking_id;

  IF v_user_id IS NOT NULL AND v_booking.id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id, type, title, body, data)
    VALUES (
      v_user_id, 'driver_offer', 'New ride request',
      format('A %s ride request is available. Open SLIDE to review.', v_service_name),
      jsonb_build_object('booking_id', v_booking.id, 'assignment_id', NEW.id,
                         'reference', v_booking.reference)
    );
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.notify_driver_of_offer() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_driver_assignment_push_offer ON public.driver_assignments;
CREATE TRIGGER trg_driver_assignment_push_offer
AFTER INSERT OR UPDATE OF status ON public.driver_assignments
FOR EACH ROW EXECUTE FUNCTION public.notify_driver_of_offer();

-- Atomic worker claim. A stale processing lease is reclaimed after two minutes.
CREATE OR REPLACE FUNCTION public.claim_slide_push_jobs(p_limit integer DEFAULT 25)
RETURNS TABLE (
  id uuid, notification_id uuid, user_id uuid, notification_type text,
  title text, body text, data jsonb, attempt_count integer, device_tokens text[]
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  UPDATE public.push_notification_jobs
     SET status = 'failed', locked_at = NULL,
         last_error = 'Worker lease expired after final attempt', updated_at = now()
   WHERE status = 'processing'
     AND locked_at < now() - interval '2 minutes'
     AND attempt_count >= 8;

  RETURN QUERY
  WITH picked AS (
    SELECT j.id
    FROM public.push_notification_jobs j
    WHERE (
      (j.status IN ('pending','failed') AND j.attempt_count < 8 AND j.next_attempt_at <= now())
      OR (j.status = 'processing' AND j.attempt_count < 8
          AND j.locked_at < now() - interval '2 minutes')
    )
    ORDER BY j.created_at
    FOR UPDATE SKIP LOCKED
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 25), 1), 25)
  ), claimed AS (
    UPDATE public.push_notification_jobs j
       SET status = 'processing', locked_at = now(),
           attempt_count = j.attempt_count + 1, updated_at = now()
      FROM picked p
     WHERE j.id = p.id
    RETURNING j.id, j.notification_id, j.user_id, j.attempt_count
  )
  SELECT c.id, n.id, n.user_id, n.type, n.title, n.body, n.data, c.attempt_count,
         COALESCE(array_agg(t.token) FILTER (WHERE t.token IS NOT NULL), ARRAY[]::text[])
  FROM claimed c
  JOIN public.notifications n ON n.id = c.notification_id
  LEFT JOIN public.user_device_tokens t ON t.user_id = c.user_id
  GROUP BY c.id, n.id, n.user_id, n.type, n.title, n.body, n.data, c.attempt_count;
END;
$$;

CREATE OR REPLACE FUNCTION public.finish_slide_push_job(
  p_job_id uuid, p_status text, p_error text DEFAULT NULL,
  p_retry_seconds integer DEFAULT 0, p_max_attempts integer DEFAULT 8
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE v_job public.push_notification_jobs;
BEGIN
  IF p_status NOT IN ('sent','skipped','failed') THEN
    RAISE EXCEPTION 'INVALID_PUSH_JOB_STATUS';
  END IF;
  UPDATE public.push_notification_jobs
     SET status = CASE
           WHEN p_status = 'failed' AND attempt_count < GREATEST(p_max_attempts,1) THEN 'pending'
           WHEN p_status = 'failed' THEN 'failed'
           ELSE p_status
         END,
         next_attempt_at = CASE
           WHEN p_status = 'failed' AND attempt_count < GREATEST(p_max_attempts,1)
             THEN now() + make_interval(secs => LEAST(GREATEST(p_retry_seconds,15),3600))
           ELSE next_attempt_at
         END,
         locked_at = NULL, last_error = left(p_error,1000), updated_at = now()
   WHERE id = p_job_id
   RETURNING * INTO v_job;
  RETURN jsonb_build_object('status', v_job.status, 'attempt_count', v_job.attempt_count);
END;
$$;

REVOKE ALL ON FUNCTION public.claim_slide_push_jobs(integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.finish_slide_push_job(uuid,text,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_slide_push_jobs(integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.finish_slide_push_job(uuid,text,text,integer,integer) TO service_role;

COMMIT;
