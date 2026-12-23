\set ON_ERROR_STOP on
set client_min_messages to notice;

-- Exercise the manual passenger-choice path against the existing approved
-- Beitbridge driver fixture from 02_booking_flow.sql.
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select public.set_driver_online(true);
select tests.assert_true(
  (select is_online and is_available
   from public.driver_profiles
   where user_id = '22222222-2222-2222-2222-222222222221'),
  'going online restores availability when there is no accepted trip');
select public.update_driver_location(-22.2160, 29.9990, 0, 0, 5);
reset role;

-- First request: driver declines and the rider receives a push-queued notice.
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);
select id as reject_quote_id
from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2085, 30.0169
) \gset
select id as reject_booking_id
from public.create_booking(:'reject_quote_id'::uuid, 'cash', 1, true, false, 0, null) \gset

select tests.assert_true(
  (select status = 'searching' and dispatch_mode = 'manual'
   from public.bookings where id = :'reject_booking_id'),
  'passenger choice booking waits in manual searching state');

select driver_id as reject_driver_id
from public.available_drivers_for_booking(:'reject_booking_id'::uuid)
limit 1 \gset

select tests.assert_true(
  :'reject_driver_id' is not null,
  'nearby driver with a fresh GPS fix is discoverable');

select public.select_driver_for_booking(
  :'reject_booking_id'::uuid, :'reject_driver_id'::uuid
);

-- The driver must be able to read the booking row behind the pending offer.
reset role;
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select tests.assert_true(
  exists (select 1 from public.v_booking_detail where id = :'reject_booking_id'),
  'offered driver can read only the booking attached to their offer');
reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);

select tests.assert_true(
  public.pending_driver_offer_for_booking(:'reject_booking_id'::uuid)->>'driver_name' = 'Driver One',
  'rider can see the selected driver pending response');

select tests.assert_raises(
  format('select public.select_driver_for_booking(%L, %L)',
    :'reject_booking_id', :'reject_driver_id'),
  '23505',
  'a booking cannot send a second offer while the first driver is responding');

reset role;
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select public.reject_booking(:'reject_booking_id'::uuid, 'Not available');

reset role;
select tests.assert_true(
  exists (select 1 from public.notifications
    where user_id = '11111111-1111-1111-1111-111111111112'
      and type = 'driver_declined'
      and (data->>'booking_id') = :'reject_booking_id'),
  'driver rejection creates a rider notification');

reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);
select public.cancel_booking(:'reject_booking_id'::uuid, 'Passenger will choose another driver');

-- Second request: same driver is eligible for a different booking and accepts.
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);
select id as accept_quote_id
from public.quote_fare_v2(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2085, 30.0169,
  null, null, 2, 'ZAR'
) \gset
select id as accept_booking_id
from public.create_booking(:'accept_quote_id'::uuid, 'cash', 2, true, true, 1, 10.0) \gset

select tests.assert_true(
  (select luggage_required and luggage_pieces = 1 and luggage_weight_kg = 10.0
   from public.bookings where id = :'accept_booking_id'),
  'luggage pieces and total kg persist on the booking');

select driver_id as accept_driver_id
from public.available_drivers_for_booking(:'accept_booking_id'::uuid)
limit 1 \gset

select public.select_driver_for_booking(
  :'accept_booking_id'::uuid, :'accept_driver_id'::uuid
);

reset role;
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select (public.accept_booking(:'accept_booking_id'::uuid)).status as accepted_status \gset

select tests.assert_true(
  :'accepted_status' = 'assigned',
  'driver approval atomically assigns the passenger-selected ride');

reset role;
select tests.assert_true(
  (select driver_name = 'Driver One'
      and luggage_required
      and luggage_pieces = 1
      and luggage_weight_kg = 10.0
   from public.v_booking_detail where id = :'accept_booking_id'),
  'rider history view exposes assigned driver and luggage details');

select tests.assert_true(
  exists (select 1 from public.notifications
    where user_id = '11111111-1111-1111-1111-111111111112'
      and type = 'driver_assigned'
      and (data->>'booking_id') = :'accept_booking_id'),
  'driver approval queues rider assignment notification');

reset role;
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select public.driver_arrived(:'accept_booking_id'::uuid);
select public.start_trip(:'accept_booking_id'::uuid, -22.2160, 29.9990);
select public.complete_trip(:'accept_booking_id'::uuid, (select fare_total from public.bookings where id = :'accept_booking_id'::uuid));

reset role;
