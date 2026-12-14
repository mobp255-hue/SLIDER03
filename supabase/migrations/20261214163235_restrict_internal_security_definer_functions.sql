-- Internal SECURITY DEFINER helpers are callable only by their owning
-- database functions, triggers, scheduled service role or trusted operators.
-- Some helpers are optional across schema versions; skip absent signatures
-- rather than aborting the complete migration chain.
do $$
declare
  v_signature text;
begin
  foreach v_signature in array array[
    'public._eligible_drivers(public.bookings,numeric,integer)',
    'public.calculate_commission(uuid,timestamptz)',
    'public.check_shared_capacity()',
    'public.dispatch_sweep()',
    'public.enforce_active_service_coverage()',
    'public.enforce_api_rate_limit()',
    'public.enforce_cash_only_pilot()',
    'public.enforce_quote_passenger_count()',
    'public.enforce_quote_passenger_match()',
    'public.expire_stale_quotes()',
    'public.is_service_area_point_covered(uuid,double precision,double precision)',
    'public.prune_driver_locations(integer)',
    'public.rls_auto_enable()',
    'public.setting(text,jsonb)'
  ]
  loop
    if to_regprocedure(v_signature) is not null then
      execute format(
        'revoke execute on function %s from authenticated',
        to_regprocedure(v_signature)
      );
    else
      raise notice 'Skipping absent internal function: %', v_signature;
    end if;
  end loop;
end;
$$;
