-- Apply the approved passenger tiers to private as well as shared rides.
-- The one-passenger fare remains the existing service-specific baseline.
begin;
create or replace function public.quote_fare_v2(
  p_service_id uuid,
  p_pickup_lat double precision,
  p_pickup_lng double precision,
  p_dropoff_lat double precision,
  p_dropoff_lng double precision,
  p_pickup_address text,
  p_dropoff_address text,
  p_passenger_count integer,
  p_currency_code text
)
returns public.fare_quotes
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_service public.services;
  v_area public.service_areas;
  v_rule public.pricing_rules;
  v_distance numeric(8,2);
  v_duration numeric(8,2);
  v_base numeric(14,2);
  v_dist_fare numeric(14,2);
  v_time_fare numeric(14,2);
  v_total numeric(14,2);
  v_minimum numeric(14,2);
  v_rate numeric(14,8);
  v_passenger_factor numeric(10,4) := 1;
  v_fx numeric(18,8);
  v_fx_source text;
  v_fx_effective_from timestamptz;
  v_conversion numeric(18,8) := 1;
  v_ttl integer;
  v_quote public.fare_quotes;
  v_snapshot jsonb;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  if p_currency_code is null or p_currency_code not in ('USD', 'ZAR') then
    raise exception 'UNSUPPORTED_CURRENCY' using errcode = 'check_violation';
  end if;
  if p_passenger_count is null or p_passenger_count < 1 or p_passenger_count > 4 then
    raise exception 'INVALID_PASSENGER_COUNT' using errcode = 'check_violation';
  end if;

  select * into v_service from public.services where id = p_service_id;
  if not found or not v_service.is_active then
    raise exception 'SERVICE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;
  if p_passenger_count > v_service.max_passengers then
    raise exception 'INVALID_PASSENGER_COUNT'
      using errcode = 'check_violation',
            detail = format('service allows 1..%s passengers', v_service.max_passengers);
  end if;

  select * into v_area from public.service_areas where id = v_service.service_area_id;
  if not found or not v_area.is_active then
    raise exception 'SERVICE_AREA_INACTIVE' using errcode = 'no_data_found';
  end if;

  select rate, source, effective_from
    into v_fx, v_fx_source, v_fx_effective_from
  from public.exchange_rates
  where base_code = 'USD' and quote_code = 'ZAR'
    and effective_from <= now()
  order by effective_from desc
  limit 1;
  if v_fx is null or v_fx <= 0 then
    raise exception 'EXCHANGE_RATE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;

  select * into v_rule
  from public.pricing_rules
  where service_id = p_service_id
    and currency_code = v_area.currency_code
    and effective_from <= now()
    and (effective_to is null or effective_to > now())
  order by effective_from desc
  limit 1;
  if not found then
    raise exception 'NO_ACTIVE_PRICING_RULE' using errcode = 'no_data_found';
  end if;

  if p_currency_code <> v_area.currency_code then
    if v_area.currency_code = 'ZAR' and p_currency_code = 'USD' then
      v_conversion := 1 / v_fx;
    elsif v_area.currency_code = 'USD' and p_currency_code = 'ZAR' then
      v_conversion := v_fx;
    else
      raise exception 'CURRENCY_CONVERSION_UNSUPPORTED' using errcode = 'check_violation';
    end if;
  end if;

  v_distance := public.road_distance_km(p_pickup_lat, p_pickup_lng, p_dropoff_lat, p_dropoff_lng);
  if v_rule.maximum_distance_km is not null and v_distance > v_rule.maximum_distance_km then
    raise exception 'DISTANCE_EXCEEDS_LIMIT'
      using errcode = 'check_violation',
            detail = format('distance %s km exceeds maximum %s km', v_distance, v_rule.maximum_distance_km);
  end if;
  v_duration := round((v_distance / 25.0 * 60)::numeric, 2);

  if v_service.is_shared then
    -- The original shared-seat USD rates, converted using the stored SARB rate.
    v_rate := case p_passenger_count
      when 1 then 0.20
      when 2 then 0.18
      when 3 then 0.16
      when 4 then 0.15
    end;
    if p_currency_code = 'ZAR' then
      v_rate := round(v_rate * v_fx, 2);
      v_minimum := round(0.75 * v_fx, 2);
    else
      v_minimum := 0.75;
    end if;
    v_base := 0;
    v_dist_fare := public.round_money(v_distance * v_rate * p_passenger_count);
    v_time_fare := 0;
    v_total := greatest(
      public.round_money(v_dist_fare),
      public.round_money(v_minimum * p_passenger_count)
    );
  else
    -- Preserve each private service's one-passenger fare as its baseline,
    -- then apply the approved declining per-seat tier for larger groups:
    -- 1 seat = 1.00x, 2 = 1.80x, 3 = 2.40x, 4 = 3.00x total fare.
    v_passenger_factor := case p_passenger_count
      when 1 then 1.00
      when 2 then 1.80
      when 3 then 2.40
      when 4 then 3.00
    end;
    v_rate := v_rule.per_km_rate * v_conversion * v_passenger_factor;
    v_base := public.round_money(v_rule.base_fare * v_conversion * v_passenger_factor);
    v_dist_fare := public.round_money(v_distance * v_rule.per_km_rate * v_conversion * v_passenger_factor);
    v_time_fare := public.round_money(v_duration * v_rule.per_minute_rate * v_conversion * v_passenger_factor);
    v_minimum := public.round_money(v_rule.minimum_fare * v_conversion * v_passenger_factor);
    v_total := greatest(
      public.round_money(v_base + v_dist_fare + v_time_fare),
      v_minimum
    );
  end if;

  v_ttl := coalesce((public.setting('fare_quote_ttl_seconds', '300'::jsonb) #>> '{}')::integer, 300);
  v_snapshot := jsonb_build_object(
    'rule_id', v_rule.id,
    'source_currency', v_area.currency_code,
    'currency', p_currency_code,
    'passenger_count', p_passenger_count,
    'passenger_factor', v_passenger_factor,
    'base_fare', v_base,
    'per_km_rate', v_rate,
    'per_minute_rate', case when v_service.is_shared then 0 else public.round_money(v_rule.per_minute_rate * v_conversion * v_passenger_factor) end,
    'minimum_fare', v_minimum,
    'minimum_fare_total', case when v_service.is_shared then v_minimum * p_passenger_count else v_minimum end,
    'maximum_distance_km', v_rule.maximum_distance_km,
    'exchange_rate_usd_zar', v_fx,
    'exchange_rate_source', v_fx_source,
    'exchange_rate_as_of', v_fx_effective_from::date,
    'conversion_factor', v_conversion,
    'pricing_model', case when v_service.is_shared then 'shared_per_passenger_km' else 'service_area_rule' end,
    'road_factor', 1.25,
    'calculated_at', now()
  );

  insert into public.fare_quotes (
    rider_id, service_id, service_area_id, pricing_rule_id,
    pickup_lat, pickup_lng, pickup_address,
    dropoff_lat, dropoff_lng, dropoff_address,
    distance_km, duration_min, base_fare, distance_fare, time_fare, total_fare,
    currency_code, pricing_snapshot, expires_at
  ) values (
    v_uid, v_service.id, v_area.id, v_rule.id,
    p_pickup_lat, p_pickup_lng, p_pickup_address,
    p_dropoff_lat, p_dropoff_lng, p_dropoff_address,
    v_distance, v_duration, v_base, v_dist_fare, v_time_fare, v_total,
    p_currency_code, v_snapshot,
    now() + make_interval(secs => v_ttl)
  )
  returning * into v_quote;

  return v_quote;
end;
$$;
commit;
