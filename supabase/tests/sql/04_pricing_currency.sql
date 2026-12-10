\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 04 — Pricing versioning, currency integrity, commission policy, expiry
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Commission becomes 5% once the full-share window has ended
-- ---------------------------------------------------------------------------
update public.commission_settings
   set percentage = 5.00,
       driver_full_share_until = current_date - 1
 where service_area_id = (select id from public.service_areas where code = 'beitbridge');

select tests.assert_true(
  public.calculate_commission((select id from public.service_areas where code = 'beitbridge'), now()) = 5.00,
  'commission applies after the full-share window');

select tests.assert_raises(
  format('update public.commission_settings set percentage = 9 where id = %L',
         (select id::text from public.commission_settings limit 1)),
  '23514',
  'commission above 5% is rejected by the database');

-- ---------------------------------------------------------------------------
-- New booking under 5% commission
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select id from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100) \gset q4_
select id, fare_total from public.create_booking(:'q4_id'::uuid) \gset b4_
reset role;

select tests.assert_true(:'b4_fare_total'::numeric = 40, 'fare is still R40 before the price change');

-- Deterministic assignment through the administrator path.
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_assign_driver(:'b4_id'::uuid,
  (select id from public.driver_profiles where user_id = '22222222-2222-2222-2222-222222222221'));
reset role;

set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select public.start_trip(:'b4_id'::uuid);
select public.complete_trip(:'b4_id'::uuid, 40);
reset role;

select tests.assert_true(
  (select commission_amount from public.driver_earnings where booking_id = :'b4_id') = 2.00,
  '5% commission is deducted after the full-share window');

select tests.assert_true(
  (select net_amount from public.driver_earnings where booking_id = :'b4_id') = 38.00,
  'driver net is 95% of gross');

select tests.assert_true(
  (select count(*) from public.driver_earnings where commission_amount = 0) >= 1,
  'historical earnings keep their original zero commission');

-- ---------------------------------------------------------------------------
-- Administrator changes the price; old bookings keep their fare
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_upsert_pricing_rule(
  (select id from public.services where code = 'solo_local'),
  p_base_fare => 50,
  p_notes => 'Price review');
reset role;

set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select total_fare from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100) \gset q4b_
reset role;

select tests.assert_true(:'q4b_total_fare'::numeric = 50, 'new quotes use the new price');
select tests.assert_true(
  (select fare_total from public.bookings where id = :'b4_id') = 40,
  'existing booking keeps its confirmed fare');

select tests.assert_raises(
  format('update public.bookings set fare_total = 1 where id = %L', :'b4_id'),
  '42501',
  'booking fare is immutable even for privileged SQL');

-- ---------------------------------------------------------------------------
-- Fare quote expiry
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select id from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100) \gset q4c_
reset role;

update public.fare_quotes set expires_at = now() - interval '1 minute' where id = :'q4c_id';

set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select tests.assert_raises(
  format('select public.create_booking(%L)', :'q4c_id'),
  '23514',
  'an expired quote cannot be booked');

-- A quote cannot be used by another rider.
select id from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100) \gset q4d_
reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);
select tests.assert_raises(
  format('select public.create_booking(%L)', :'q4d_id'),
  '42501',
  'a quote cannot be used by another rider');
reset role;

-- ---------------------------------------------------------------------------
-- FAR metered fare is computed from the server-side distance
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select id, total_fare, distance_km
from public.quote_fare(
  (select id from public.services where code = 'far'),
  -22.2167, 30.0000, -22.1960, 29.9380) \gset q4e_
reset role;

select tests.assert_true(
  :'q4e_total_fare'::numeric =
    greatest(15 + round((:'q4e_distance_km'::numeric * 10), 2), 15),
  'FAR fare equals R15 base + R10/km');

-- ---------------------------------------------------------------------------
-- Currency integrity
-- ---------------------------------------------------------------------------
select tests.assert_raises(
  format('insert into public.payments (booking_id, rider_id, method, status, amount, currency_code, idempotency_key)
          values (%L, ''11111111-1111-1111-1111-111111111111'', ''cash'', ''pending'', 40, ''USD'', ''currency-test'')',
         :'b4_id'),
  '23514',
  'a payment cannot use a different currency than its booking');

select tests.assert_true(
  (select count(*) from public.bookings where currency_code <> 'ZAR'
   and service_area_id = (select id from public.service_areas where code = 'beitbridge')) = 0,
  'no Beitbridge booking has been recorded in a foreign currency');

-- ---------------------------------------------------------------------------
-- Restore the baseline fare for later SQL test files.
-- This test changes the active solo_local price to R50 above; subsequent
-- currency tests rely on the original R40 Beitbridge fare.
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_upsert_pricing_rule(
  (select id from public.services where code = 'solo_local'),
  p_base_fare => 40,
  p_notes => 'Restore baseline after pricing test');
reset role;
