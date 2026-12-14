-- Internal SECURITY DEFINER helpers are callable only by their owning
-- database functions, triggers, scheduled service role or trusted operators.
revoke execute on function public._eligible_drivers(public.bookings,numeric,integer) from authenticated;
revoke execute on function public.calculate_commission(uuid,timestamptz) from authenticated;
revoke execute on function public.check_shared_capacity() from authenticated;
revoke execute on function public.dispatch_sweep() from authenticated;
revoke execute on function public.enforce_active_service_coverage() from authenticated;
revoke execute on function public.enforce_api_rate_limit() from authenticated;
revoke execute on function public.enforce_cash_only_pilot() from authenticated;
revoke execute on function public.enforce_quote_passenger_count() from authenticated;
revoke execute on function public.enforce_quote_passenger_match() from authenticated;
revoke execute on function public.expire_stale_quotes() from authenticated;
revoke execute on function public.is_service_area_point_covered(uuid,double precision,double precision) from authenticated;
revoke execute on function public.prune_driver_locations(integer) from authenticated;
revoke execute on function public.rls_auto_enable() from authenticated;
revoke execute on function public.setting(text,jsonb) from authenticated;
