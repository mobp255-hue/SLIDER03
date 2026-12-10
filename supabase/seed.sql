-- =============================================================================
-- SLIDE reference data — safe to run on every environment (idempotent)
-- =============================================================================

insert into public.currencies (code, name, symbol, decimal_places) values
  ('ZAR', 'South African Rand', 'R', 2),
  ('USD', 'United States Dollar', '$', 2),
  ('ZWG', 'Zimbabwe Gold', 'ZiG', 2)
on conflict (code) do nothing;

insert into public.exchange_rates (base_code, quote_code, rate, source)
select 'USD', 'ZAR', 18.50, 'seed-placeholder'
where not exists (
  select 1 from public.exchange_rates where base_code = 'USD' and quote_code = 'ZAR'
);

-- ---------------------------------------------------------------------------
-- Launch market: Beitbridge, Zimbabwe (operating currency ZAR)
-- ---------------------------------------------------------------------------
insert into public.service_areas
  (code, name, city, country_code, currency_code, timezone, centre_lat, centre_lng, is_active, launch_date)
values
  ('beitbridge', 'Beitbridge', 'Beitbridge', 'ZW', 'ZAR', 'Africa/Harare', -22.2167, 30.0000, true, '2026-12-01')
on conflict (code) do nothing;

insert into public.service_areas
  (code, name, city, country_code, currency_code, timezone, centre_lat, centre_lng, is_active, launch_date)
values
  ('bulawayo', 'Bulawayo', 'Bulawayo', 'ZW', 'USD', 'Africa/Harare', -20.1500, 28.5833, false, null),
  ('harare', 'Harare', 'Harare', 'ZW', 'USD', 'Africa/Harare', -17.8252, 31.0335, false, null)
on conflict (code) do nothing;

insert into public.service_zones (service_area_id, code, name, centre_lat, centre_lng, radius_km)
select sa.id, z.code, z.name, z.lat, z.lng, z.radius
from public.service_areas sa
cross join (values
  ('central', 'Beitbridge Central', -22.2167::double precision, 30.0000::double precision, 5.0::numeric),
  ('border',  'Border Post',        -22.2085::double precision, 30.0169::double precision, 3.0::numeric),
  ('lutumba', 'Lutumba',            -22.1960::double precision, 29.9380::double precision, 8.0::numeric)
) as z(code, name, lat, lng, radius)
where sa.code = 'beitbridge'
on conflict (service_area_id, code) do nothing;

-- ---------------------------------------------------------------------------
-- Services (initial launch configuration)
-- ---------------------------------------------------------------------------
insert into public.services
  (service_area_id, code, name, description, category, max_passengers, is_shared, sort_order, icon)
select sa.id, s.code, s.name, s.description, s.category::public.service_category,
       s.max_passengers, s.is_shared, s.sort_order, s.icon
from public.service_areas sa
cross join (values
  ('chipi_shared',     'CHIPI shared local', 'Shared local ride. Fixed price per seat.', 'shared',   4::smallint, true,  1::smallint, 'groups'),
  ('solo_town_border', 'SOLO Town–Border',   'Private ride between town and the border post.', 'solo', 4::smallint, false, 2::smallint, 'flag'),
  ('solo_local',       'SOLO local',         'Private ride within town.', 'solo',                 4::smallint, false, 3::smallint, 'directions_car'),
  ('solo_lutumba',     'SOLO Lutumba',       'Private ride to or from Lutumba.', 'solo',           4::smallint, false, 4::smallint, 'place'),
  ('far',              'FAR',                'Distance-based fare: R15 base + R10/km.', 'distance', 4::smallint, false, 5::smallint, 'route')
) as s(code, name, description, category, max_passengers, is_shared, sort_order, icon)
where sa.code = 'beitbridge'
on conflict (service_area_id, code) do nothing;

-- ---------------------------------------------------------------------------
-- Pricing rules (initial fares). Fixed services carry per-km 0; FAR is metered.
-- ---------------------------------------------------------------------------
insert into public.pricing_rules
  (service_id, currency_code, base_fare, per_km_rate, per_minute_rate,
   minimum_fare, maximum_distance_km, effective_from, notes)
select s.id, 'ZAR', p.base, p.per_km, 0, p.minimum, p.max_distance, now() - interval '1 day', p.note
from public.services s
join public.service_areas sa on sa.id = s.service_area_id and sa.code = 'beitbridge'
join (values
  ('chipi_shared',      0::numeric,  0::numeric, 13.08::numeric, null::numeric, 'Tiered shared-seat fare: USD 0.20/0.18/0.16/0.15 per passenger/km; USD 0.75 minimum per passenger'),
  ('solo_town_border', 25::numeric,  0::numeric, 25::numeric, null::numeric, 'Initial fixed fare'),
  ('solo_local',       40::numeric,  0::numeric, 40::numeric, null::numeric, 'Initial fixed fare'),
  ('solo_lutumba',    120::numeric,  0::numeric, 120::numeric, null::numeric, 'Initial fixed fare'),
  ('far',              15::numeric, 10::numeric, 15::numeric, 100::numeric, 'R15 base + R10/km')
) as p(code, base, per_km, minimum, max_distance, note) on p.code = s.code
where not exists (
  select 1 from public.pricing_rules pr where pr.service_id = s.id
);

-- ---------------------------------------------------------------------------
-- Commission: drivers keep 100% for the first six months after launch.
-- ---------------------------------------------------------------------------
insert into public.commission_settings
  (service_area_id, percentage, driver_full_share_until, effective_from, notes)
select sa.id, 0.00, (sa.launch_date + interval '6 months')::date, sa.launch_date::timestamptz,
       'Initial policy: 0% commission, drivers keep 100% for six months.'
from public.service_areas sa
where sa.code = 'beitbridge'
  and not exists (
    select 1 from public.commission_settings cs where cs.service_area_id = sa.id
  );

-- ---------------------------------------------------------------------------
-- Platform settings
-- ---------------------------------------------------------------------------
insert into public.platform_settings (key, value, description) values
  ('dispatch_mode', '"auto_nearest"'::jsonb, 'auto_nearest or broadcast'),
  ('dispatch_radius_km', '10'::jsonb, 'Maximum pickup distance for dispatch'),
  ('dispatch_accept_timeout_seconds', '30'::jsonb, 'Offer acceptance window'),
  ('dispatch_max_offers', '5'::jsonb, 'Offers sent per broadcast'),
  ('fare_quote_ttl_seconds', '300'::jsonb, 'Fare quote lifetime'),
  ('cancellation_policy', '{"rider_free_before":"driver_arrived","driver_cancel_penalty":0,"rider_cancel_fee":0}'::jsonb, 'Cancellation rules'),
  ('emergency_contact', '{"label":"SLIDE Safety","phone":"+263 000 000 000"}'::jsonb, 'Emergency number shown in apps'),
  ('commission_max_percent', '5'::jsonb, 'Hard cap on platform commission'),
  ('platform_launch_date', '"2026-12-01"'::jsonb, 'Official launch date'),
  ('payments', '{"ecocash":{"enabled":false,"reason":"provider approval pending"},"innbucks":{"enabled":false,"reason":"provider approval pending"},"card":{"enabled":false,"reason":"provider approval pending"}}'::jsonb, 'Payment provider availability')
on conflict (key) do nothing;
