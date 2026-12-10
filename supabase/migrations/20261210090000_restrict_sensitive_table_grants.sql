-- SLIDE: persist the live sensitive-table privilege hardening.
-- This migration mirrors the corrective SQL already applied to the live
-- Supabase database on 2026-12-10. RLS policies remain responsible for
-- authorizing authenticated row-level access.

BEGIN;

REVOKE ALL PRIVILEGES ON TABLE
  public.bookings,
  public.booking_events,
  public.payments,
  public.payment_transactions,
  public.shared_trip_passengers,
  public.driver_documents,
  public.user_roles
FROM anon;

REVOKE TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
ON TABLE
  public.bookings,
  public.booking_events,
  public.payments,
  public.payment_transactions,
  public.shared_trip_passengers,
  public.driver_documents,
  public.user_roles
FROM authenticated;

COMMIT;
