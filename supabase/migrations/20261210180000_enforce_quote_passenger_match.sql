BEGIN;

CREATE OR REPLACE FUNCTION public.enforce_quote_passenger_match()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_snapshot jsonb;
  v_quote_passengers text;
BEGIN
  IF NEW.quote_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT pricing_snapshot
  INTO v_snapshot
  FROM public.fare_quotes
  WHERE id = NEW.quote_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'QUOTE_NOT_FOUND';
  END IF;

  v_quote_passengers := v_snapshot ->> 'passenger_count';

  IF v_quote_passengers IS NULL
     OR v_quote_passengers IS DISTINCT FROM NEW.passenger_count::text THEN
    RAISE EXCEPTION 'QUOTE_PASSENGER_COUNT_MISMATCH'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS bookings_quote_passenger_match
ON public.bookings;

CREATE TRIGGER bookings_quote_passenger_match
BEFORE INSERT OR UPDATE OF quote_id, passenger_count
ON public.bookings
FOR EACH ROW
EXECUTE FUNCTION public.enforce_quote_passenger_match();

COMMIT;
