-- Trigger-only SECURITY DEFINER functions must not be callable via the Data API.
revoke all on function public.guard_driver_offer_acceptance() from public, anon, authenticated;
revoke all on function public.notify_rider_driver_rejection() from public, anon, authenticated;
