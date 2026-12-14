
\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 07 — USD/ZAR fare selection and passenger-aware CHIPI pricing
-- =============================================================================

set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

select total_fare, currency_code, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'chipi_shared'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 1, 'USD'
) \gset usd1_

select total_fare, currency_code, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'chipi_shared'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 1, 'ZAR'
) \gset zar1_

select tests.assert_true(:'usd1_currency_code' = 'USD', 'rider can request a USD fare');
select tests.assert_true(:'zar1_currency_code' = 'ZAR', 'rider can request a ZAR fare');
select tests.assert_true(
  (:'usd1_pricing_snapshot'::jsonb->>'per_km_rate')::numeric = 0.20,
  'one CHIPI passenger uses USD 0.20 per passenger/km');
select tests.assert_true(
  (:'zar1_pricing_snapshot'::jsonb->>'per_km_rate')::numeric = 3.49,
  'one CHIPI passenger uses the converted R3.49 per passenger/km');

select total_fare, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'chipi_shared'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 2, 'USD'
) \gset usd2_

select tests.assert_true(
  (:'usd2_pricing_snapshot'::jsonb->>'per_km_rate')::numeric = 0.18,
  'two CHIPI passengers use USD 0.18 per passenger/km');
select tests.assert_true(
  :'usd2_total_fare'::numeric >= 1.50,
  'two CHIPI passengers receive the USD 0.75 minimum per passenger');

select tests.assert_true(
  (select is_shared and max_passengers = 4
   from public.services where code = 'chipi_shared'),
  'CHIPI remains configured as a four-seat shared service');

select total_fare, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'chipi_shared'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 3, 'USD'
) \gset usd3_

select tests.assert_true(
  (:'usd3_pricing_snapshot'::jsonb->>'per_km_rate')::numeric = 0.16,
  'three CHIPI passengers use USD 0.16 per passenger/km');
select tests.assert_true(
  :'usd3_total_fare'::numeric >= 2.25,
  'three CHIPI passengers receive the USD 0.75 minimum per passenger');

select total_fare, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'chipi_shared'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 4, 'USD'
) \gset usd4_

select tests.assert_true(
  (:'usd4_pricing_snapshot'::jsonb->>'per_km_rate')::numeric = 0.15,
  'four CHIPI passengers use USD 0.15 per passenger/km');
select tests.assert_true(
  :'usd4_total_fare'::numeric >= 3.00,
  'four CHIPI passengers receive the USD 0.75 minimum per passenger');

-- A passenger count cannot be changed after the quote is calculated.
select id as mismatch_quote_id
from public.quote_fare_v2(
  (select id from public.services where code = 'chipi_shared'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 2, 'USD'
) \gset

select tests.assert_raises(
  format('select public.create_booking(%L, ''cash'', 1)', :'mismatch_quote_id'),
  '23514',
  'booking passenger count must match the quoted passenger count');

-- The selected currency is stored on the booking, not just shown in the UI.
-- Use the second active fixture rider to avoid exhausting the first rider's
-- booking rate limit in earlier SQL tests.
select set_config(
  'test.uid',
  '11111111-1111-1111-1111-111111111112',
  false
);

select id as usd_booking_quote_id, total_fare as usd_solo_total
from public.quote_fare_v2(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 1, 'USD'
) \gset

select tests.assert_true(
  :'usd_solo_total'::numeric = 2.29,
  'solo local fare converts to USD 2.29');
-- The same tier discounts apply to private services: the existing one-seat
-- service fare is the baseline, with 1.8x / 2.4x / 3.0x totals for 2 / 3 / 4.
select total_fare, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 2, 'USD'
) \\gset usd_solo2_

select total_fare, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 3, 'USD'
) \\gset usd_solo3_

select total_fare, pricing_snapshot
from public.quote_fare_v2(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 4, 'USD'
) \\gset usd_solo4_

select tests.assert_true(
  :'usd_solo2_total_fare'::numeric > :'usd_solo_total'::numeric
  and (:'usd_solo2_pricing_snapshot'::jsonb->>'passenger_factor')::numeric = 1.8,
  'two private-ride passengers receive the 1.8x group fare');
select tests.assert_true(
  :'usd_solo3_total_fare'::numeric > :'usd_solo2_total_fare'::numeric
  and (:'usd_solo3_pricing_snapshot'::jsonb->>'passenger_factor')::numeric = 2.4,
  'three private-ride passengers receive the 2.4x group fare');
select tests.assert_true(
  :'usd_solo4_total_fare'::numeric > :'usd_solo3_total_fare'::numeric
  and (:'usd_solo4_pricing_snapshot'::jsonb->>'passenger_factor')::numeric = 3.0,
  'four private-ride passengers receive the 3.0x group fare');

select id as usd_two_booking_quote_id, total_fare as usd_two_booking_fare
from public.quote_fare_v2(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100,
  null, null, 2, 'USD'
) \\gset

select id as usd_two_booking_id
from public.create_booking(:'usd_two_booking_quote_id'::uuid, 'cash', 2) \\gset

select tests.assert_true(
  (select passenger_count = 2 and fare_total = :'usd_two_booking_fare'::numeric
   from public.bookings where id = :'usd_two_booking_id'),
  'two-passenger fare and passenger count persist together on booking');


select id as usd_booking_id
from public.create_booking(:'usd_booking_quote_id'::uuid, 'cash', 1) \gset

select tests.assert_true(
  (select currency_code = 'USD'
   from public.bookings
   where id = :'usd_booking_id'),
  'booking persists the rider-selected USD currency');

select tests.assert_true(
  (select fare_total = 2.29
   from public.bookings
   where id = :'usd_booking_id'),
  'non-shared fares are converted from ZAR into USD using the stored FX rate');

reset role;
