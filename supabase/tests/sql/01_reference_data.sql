\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 01 — Reference data and pricing configuration
-- =============================================================================
select tests.assert_true(
  (select count(*) from public.currencies where code in ('ZAR','USD','ZWG')) = 3,
  'seed creates ZAR, USD and ZWG');

select tests.assert_true(
  (select currency_code from public.service_areas where code = 'beitbridge') = 'ZAR',
  'Beitbridge operates in ZAR');

select tests.assert_true(
  (select count(*) from public.services s
   join public.service_areas sa on sa.id = s.service_area_id
   where sa.code = 'beitbridge') = 5,
  'five launch services exist');

select tests.assert_true(
  (select pr.base_fare = 0
          and pr.per_km_rate = 0
          and pr.minimum_fare = 13.08
   from public.pricing_rules pr
   join public.services s on s.id = pr.service_id
   where s.code = 'chipi_shared'
     and pr.currency_code = 'ZAR'
     and pr.effective_to is null),
  'CHIPI shared uses tiered per-passenger pricing with R13.08 minimum');

select tests.assert_true(
  (select pr.base_fare from public.pricing_rules pr
   join public.services s on s.id = pr.service_id
   where s.code = 'solo_town_border' and pr.effective_to is null) = 25,
  'SOLO Town-Border fare is R25');

select tests.assert_true(
  (select pr.base_fare from public.pricing_rules pr
   join public.services s on s.id = pr.service_id
   where s.code = 'solo_local' and pr.effective_to is null) = 40,
  'SOLO local fare is R40');

select tests.assert_true(
  (select pr.base_fare from public.pricing_rules pr
   join public.services s on s.id = pr.service_id
   where s.code = 'solo_lutumba' and pr.effective_to is null) = 120,
  'SOLO Lutumba fare is R120');

select tests.assert_true(
  (select pr.base_fare = 15 and pr.per_km_rate = 10 from public.pricing_rules pr
   join public.services s on s.id = pr.service_id
   where s.code = 'far' and pr.effective_to is null),
  'FAR is R15 base + R10/km');

select tests.assert_true(
  (select percentage from public.commission_settings cs
   join public.service_areas sa on sa.id = cs.service_area_id
   where sa.code = 'beitbridge') = 0,
  'launch commission is 0%');

select tests.assert_true(
  public.calculate_commission(
    (select id from public.service_areas where code = 'beitbridge'), now()) = 0,
  'commission is zero inside the full-share window');

select tests.assert_true(
  public.calculate_commission(
    (select id from public.service_areas where code = 'beitbridge'),
    (select driver_full_share_until::timestamptz + interval '1 day'
     from public.commission_settings
     where service_area_id = (select id from public.service_areas where code='beitbridge'))
  ) <= 5,
  'commission after the full-share window is capped at 5%');

select tests.assert_true(
  (public.setting('dispatch_mode') #>> '{}') = 'auto_nearest',
  'default dispatch mode is auto_nearest');

select tests.assert_true(
  (public.setting('commission_max_percent') #>> '{}')::int = 5,
  'commission hard cap setting is 5');
