-- =============================================================================
-- 20261210150000: USD/ZAR rider choice and passenger-aware fare quotes
-- =============================================================================

-- Ensure both currencies exist before inserting the exchange-rate row.
-- CI applies migrations before loading supabase/seed.sql, so seed data cannot
-- be assumed to have created these referenced currency records yet.
insert into public.currencies (code, name, symbol, decimal_places)
values
  ('USD', 'United States Dollar', '
with closed_rule as (
  update public.pricing_rules pr
     set effective_to = now()
    from public.services s
    join public.service_areas sa on sa.id = s.service_area_id
   where pr.service_id = s.id
     and s.code = 'chipi_shared'
     and sa.code = 'beitbridge'
     and pr.currency_code = 'ZAR'
     and pr.effective_from <= now()
     and (pr.effective_to is null or pr.effective_to > now())
  returning pr.service_id, pr.maximum_distance_km
)
insert into public.pricing_rules (
  service_id, currency_code, base_fare, per_km_rate, per_minute_rate,
  minimum_fare, maximum_distance_km, effective_from, notes
)
select
  service_id, 'ZAR', 0, 0, 0, 13.08, maximum_distance_km, now(),
  'Tiered shared-seat fare: USD 0.20/0.18/0.16/0.15 per passenger/km; USD 0.75 minimum per passenger'
from closed_rule;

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
    v_rate := v_rule.per_km_rate * v_conversion;
    v_base := public.round_money(v_rule.base_fare * v_conversion);
    v_dist_fare := public.round_money(v_distance * v_rate);
    v_time_fare := public.round_money(v_duration * v_rule.per_minute_rate * v_conversion);
    v_minimum := public.round_money(v_rule.minimum_fare * v_conversion);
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
    'base_fare', v_base,
    'per_km_rate', v_rate,
    'per_minute_rate', case when v_service.is_shared then 0 else public.round_money(v_rule.per_minute_rate * v_conversion) end,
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

-- Preserve the original RPC for older app builds, but route it through the
-- same server-side pricing and passenger-count rules using the area's currency.
create or replace function public.quote_fare(
  p_service_id uuid,
  p_pickup_lat double precision,
  p_pickup_lng double precision,
  p_dropoff_lat double precision,
  p_dropoff_lng double precision,
  p_pickup_address text default null,
  p_dropoff_address text default null
)
returns public.fare_quotes
language plpgsql
security definer
set search_path = public, pg_temp
as $quote_fare_wrapper$
declare
  v_currency text;
begin
  select sa.currency_code into v_currency
  from public.services s
  join public.service_areas sa on sa.id = s.service_area_id
  where s.id = p_service_id;

  if not found then
    raise exception 'SERVICE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;

  return public.quote_fare_v2(
    p_service_id,
    p_pickup_lat,
    p_pickup_lng,
    p_dropoff_lat,
    p_dropoff_lng,
    p_pickup_address,
    p_dropoff_address,
    1,
    v_currency
  );
end;
$quote_fare_wrapper$;

revoke all on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) from public, anon;
grant execute on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) to authenticated;

-- A quote cannot be booked using a different passenger count from the one priced.
create or replace function public.enforce_quote_passenger_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_snapshot jsonb;
begin
  select pricing_snapshot into v_snapshot
  from public.fare_quotes
  where id = new.quote_id;

  if found and v_snapshot ? 'passenger_count'
     and (v_snapshot->>'passenger_count')::integer <> new.passenger_count then
    raise exception 'QUOTE_PASSENGER_COUNT_MISMATCH'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_booking_quote_passenger_count on public.bookings;
create trigger trg_booking_quote_passenger_count
before insert on public.bookings
for each row execute function public.enforce_quote_passenger_count();
, 2),
  ('ZAR', 'South African Rand', 'R', 2)
on conflict (code) do nothing;

-- Store the official SARB reference rate used for the initial ZAR conversion.
-- USD 1 = ZAR 17.4390, published for 9 December 2026.
-- Avoid duplicate rows if this migration's SQL is manually replayed.
insert into public.exchange_rates (base_code, quote_code, rate, source, effective_from)
select 'USD', 'ZAR', 17.4390,
       'South African Reserve Bank reference rate (2026-12-09)',
       '2026-12-09 00:00:00+00'
where not exists (
  select 1
  from public.exchange_rates
  where base_code = 'USD'
    and quote_code = 'ZAR'
    and effective_from = '2026-12-09 00:00:00+00'
);

-- Version the visible CHIPI pricing row instead of rewriting historical rules.
with closed_rule as (
  update public.pricing_rules pr
     set effective_to = now()
    from public.services s
    join public.service_areas sa on sa.id = s.service_area_id
   where pr.service_id = s.id
     and s.code = 'chipi_shared'
     and sa.code = 'beitbridge'
     and pr.currency_code = 'ZAR'
     and pr.effective_from <= now()
     and (pr.effective_to is null or pr.effective_to > now())
  returning pr.service_id, pr.maximum_distance_km
)
insert into public.pricing_rules (
  service_id, currency_code, base_fare, per_km_rate, per_minute_rate,
  minimum_fare, maximum_distance_km, effective_from, notes
)
select
  service_id, 'ZAR', 0, 0, 0, 13.08, maximum_distance_km, now(),
  'Tiered shared-seat fare: USD 0.20/0.18/0.16/0.15 per passenger/km; USD 0.75 minimum per passenger'
from closed_rule;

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
    v_rate := v_rule.per_km_rate * v_conversion;
    v_base := public.round_money(v_rule.base_fare * v_conversion);
    v_dist_fare := public.round_money(v_distance * v_rate);
    v_time_fare := public.round_money(v_duration * v_rule.per_minute_rate * v_conversion);
    v_minimum := public.round_money(v_rule.minimum_fare * v_conversion);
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
    'base_fare', v_base,
    'per_km_rate', v_rate,
    'per_minute_rate', case when v_service.is_shared then 0 else public.round_money(v_rule.per_minute_rate * v_conversion) end,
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

-- Preserve the original RPC for older app builds, but route it through the
-- same server-side pricing and passenger-count rules using the area's currency.
create or replace function public.quote_fare(
  p_service_id uuid,
  p_pickup_lat double precision,
  p_pickup_lng double precision,
  p_dropoff_lat double precision,
  p_dropoff_lng double precision,
  p_pickup_address text default null,
  p_dropoff_address text default null
)
returns public.fare_quotes
language plpgsql
security definer
set search_path = public, pg_temp
as $quote_fare_wrapper$
declare
  v_currency text;
begin
  select sa.currency_code into v_currency
  from public.services s
  join public.service_areas sa on sa.id = s.service_area_id
  where s.id = p_service_id;

  if not found then
    raise exception 'SERVICE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;

  return public.quote_fare_v2(
    p_service_id,
    p_pickup_lat,
    p_pickup_lng,
    p_dropoff_lat,
    p_dropoff_lng,
    p_pickup_address,
    p_dropoff_address,
    1,
    v_currency
  );
end;
$quote_fare_wrapper$;

revoke all on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) from public, anon;
grant execute on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) to authenticated;

-- A quote cannot be booked using a different passenger count from the one priced.
create or replace function public.enforce_quote_passenger_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_snapshot jsonb;
begin
  select pricing_snapshot into v_snapshot
  from public.fare_quotes
  where id = new.quote_id;

  if found and v_snapshot ? 'passenger_count'
     and (v_snapshot->>'passenger_count')::integer <> new.passenger_count then
    raise exception 'QUOTE_PASSENGER_COUNT_MISMATCH'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_booking_quote_passenger_count on public.bookings;
create trigger trg_booking_quote_passenger_count
before insert on public.bookings
for each row execute function public.enforce_quote_passenger_count();
, 2),
  ('ZAR', 'South African Rand', 'R', 2)
on conflict (code) do nothing;

-- Store the official SARB reference rate used for the initial ZAR conversion.
-- USD 1 = ZAR 17.4390, published for 9 December 2026.
-- Avoid duplicate rows if this migration's SQL is manually replayed.
insert into public.exchange_rates (base_code, quote_code, rate, source, effective_from)
select 'USD', 'ZAR', 17.4390,
       'South African Reserve Bank reference rate (2026-12-09)',
       '2026-12-09 00:00:00+00'
where not exists (
  select 1
  from public.exchange_rates
  where base_code = 'USD'
    and quote_code = 'ZAR'
    and effective_from = '2026-12-09 00:00:00+00'
);

-- Version the visible CHIPI pricing row instead of rewriting historical rules.
with closed_rule as (
  update public.pricing_rules pr
     set effective_to = now()
    from public.services s
    join public.service_areas sa on sa.id = s.service_area_id
   where pr.service_id = s.id
     and s.code = 'chipi_shared'
     and sa.code = 'beitbridge'
     and pr.currency_code = 'ZAR'
     and pr.effective_from <= now()
     and (pr.effective_to is null or pr.effective_to > now())
  returning pr.service_id, pr.maximum_distance_km
)
insert into public.pricing_rules (
  service_id, currency_code, base_fare, per_km_rate, per_minute_rate,
  minimum_fare, maximum_distance_km, effective_from, notes
)
select
  service_id, 'ZAR', 0, 0, 0, 13.08, maximum_distance_km, now(),
  'Tiered shared-seat fare: USD 0.20/0.18/0.16/0.15 per passenger/km; USD 0.75 minimum per passenger'
from closed_rule;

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
    v_rate := v_rule.per_km_rate * v_conversion;
    v_base := public.round_money(v_rule.base_fare * v_conversion);
    v_dist_fare := public.round_money(v_distance * v_rate);
    v_time_fare := public.round_money(v_duration * v_rule.per_minute_rate * v_conversion);
    v_minimum := public.round_money(v_rule.minimum_fare * v_conversion);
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
    'base_fare', v_base,
    'per_km_rate', v_rate,
    'per_minute_rate', case when v_service.is_shared then 0 else public.round_money(v_rule.per_minute_rate * v_conversion) end,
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

-- Preserve the original RPC for older app builds, but route it through the
-- same server-side pricing and passenger-count rules using the area's currency.
create or replace function public.quote_fare(
  p_service_id uuid,
  p_pickup_lat double precision,
  p_pickup_lng double precision,
  p_dropoff_lat double precision,
  p_dropoff_lng double precision,
  p_pickup_address text default null,
  p_dropoff_address text default null
)
returns public.fare_quotes
language plpgsql
security definer
set search_path = public, pg_temp
as $quote_fare_wrapper$
declare
  v_currency text;
begin
  select sa.currency_code into v_currency
  from public.services s
  join public.service_areas sa on sa.id = s.service_area_id
  where s.id = p_service_id;

  if not found then
    raise exception 'SERVICE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;

  return public.quote_fare_v2(
    p_service_id,
    p_pickup_lat,
    p_pickup_lng,
    p_dropoff_lat,
    p_dropoff_lng,
    p_pickup_address,
    p_dropoff_address,
    1,
    v_currency
  );
end;
$quote_fare_wrapper$;

revoke all on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) from public, anon;
grant execute on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) to authenticated;

-- A quote cannot be booked using a different passenger count from the one priced.
create or replace function public.enforce_quote_passenger_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_snapshot jsonb;
begin
  select pricing_snapshot into v_snapshot
  from public.fare_quotes
  where id = new.quote_id;

  if found and v_snapshot ? 'passenger_count'
     and (v_snapshot->>'passenger_count')::integer <> new.passenger_count then
    raise exception 'QUOTE_PASSENGER_COUNT_MISMATCH'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_booking_quote_passenger_count on public.bookings;
create trigger trg_booking_quote_passenger_count
before insert on public.bookings
for each row execute function public.enforce_quote_passenger_count();
, 2),
  ('ZAR', 'South African Rand', 'R', 2)
on conflict (code) do nothing;

-- Store the official SARB reference rate used for the initial ZAR conversion.
-- USD 1 = ZAR 17.4390, published for 9 December 2026.
-- Avoid duplicate rows if this migration's SQL is manually replayed.
insert into public.exchange_rates (base_code, quote_code, rate, source, effective_from)
select 'USD', 'ZAR', 17.4390,
       'South African Reserve Bank reference rate (2026-12-09)',
       '2026-12-09 00:00:00+00'
where not exists (
  select 1
  from public.exchange_rates
  where base_code = 'USD'
    and quote_code = 'ZAR'
    and effective_from = '2026-12-09 00:00:00+00'
);

-- Version the visible CHIPI pricing row instead of rewriting historical rules.
with closed_rule as (
  update public.pricing_rules pr
     set effective_to = now()
    from public.services s
    join public.service_areas sa on sa.id = s.service_area_id
   where pr.service_id = s.id
     and s.code = 'chipi_shared'
     and sa.code = 'beitbridge'
     and pr.currency_code = 'ZAR'
     and pr.effective_from <= now()
     and (pr.effective_to is null or pr.effective_to > now())
  returning pr.service_id, pr.maximum_distance_km
)
insert into public.pricing_rules (
  service_id, currency_code, base_fare, per_km_rate, per_minute_rate,
  minimum_fare, maximum_distance_km, effective_from, notes
)
select
  service_id, 'ZAR', 0, 0, 0, 13.08, maximum_distance_km, now(),
  'Tiered shared-seat fare: USD 0.20/0.18/0.16/0.15 per passenger/km; USD 0.75 minimum per passenger'
from closed_rule;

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
    v_rate := v_rule.per_km_rate * v_conversion;
    v_base := public.round_money(v_rule.base_fare * v_conversion);
    v_dist_fare := public.round_money(v_distance * v_rate);
    v_time_fare := public.round_money(v_duration * v_rule.per_minute_rate * v_conversion);
    v_minimum := public.round_money(v_rule.minimum_fare * v_conversion);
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
    'base_fare', v_base,
    'per_km_rate', v_rate,
    'per_minute_rate', case when v_service.is_shared then 0 else public.round_money(v_rule.per_minute_rate * v_conversion) end,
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

-- Preserve the original RPC for older app builds, but route it through the
-- same server-side pricing and passenger-count rules using the area's currency.
create or replace function public.quote_fare(
  p_service_id uuid,
  p_pickup_lat double precision,
  p_pickup_lng double precision,
  p_dropoff_lat double precision,
  p_dropoff_lng double precision,
  p_pickup_address text default null,
  p_dropoff_address text default null
)
returns public.fare_quotes
language plpgsql
security definer
set search_path = public, pg_temp
as $quote_fare_wrapper$
declare
  v_currency text;
begin
  select sa.currency_code into v_currency
  from public.services s
  join public.service_areas sa on sa.id = s.service_area_id
  where s.id = p_service_id;

  if not found then
    raise exception 'SERVICE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;

  return public.quote_fare_v2(
    p_service_id,
    p_pickup_lat,
    p_pickup_lng,
    p_dropoff_lat,
    p_dropoff_lng,
    p_pickup_address,
    p_dropoff_address,
    1,
    v_currency
  );
end;
$quote_fare_wrapper$;

revoke all on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) from public, anon;
grant execute on function public.quote_fare_v2(uuid, double precision, double precision, double precision, double precision, text, text, integer, text) to authenticated;

-- A quote cannot be booked using a different passenger count from the one priced.
create or replace function public.enforce_quote_passenger_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_snapshot jsonb;
begin
  select pricing_snapshot into v_snapshot
  from public.fare_quotes
  where id = new.quote_id;

  if found and v_snapshot ? 'passenger_count'
     and (v_snapshot->>'passenger_count')::integer <> new.passenger_count then
    raise exception 'QUOTE_PASSENGER_COUNT_MISMATCH'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_booking_quote_passenger_count on public.bookings;
create trigger trg_booking_quote_passenger_count
before insert on public.bookings
for each row execute function public.enforce_quote_passenger_count();
