\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 05 — CHIPI shared rides: capacity is enforced by the database
-- =============================================================================

-- Use manual dispatch so bookings do not consume driver offers while we set up.
reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_update_setting('dispatch_mode', '"manual"'::jsonb);
reset role;

set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

create temp table shared_bookings (n int primary key, booking_id uuid);

do $$
declare
  i int;
  v_quote uuid;
  v_booking uuid;
begin
  for i in 1..5 loop
    select id into v_quote from public.quote_fare(
      (select id from public.services where code = 'chipi_shared'),
      -22.2167, 30.0000, -22.2100, 30.0100);
    select id into v_booking from public.create_booking(v_quote, 'cash', 1);
    insert into shared_bookings values (i, v_booking);
  end loop;
end $$;

select tests.assert_true((select count(*) from shared_bookings) = 5, 'five shared bookings created');
select tests.assert_true(
  (select min(fare_total) from public.bookings where id in (select booking_id from shared_bookings)) = 13.08,
  'each CHIPI passenger meets the converted R13.08 minimum fare');

reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_assign_driver(
  (select booking_id from shared_bookings where n = 1),
  (select id from public.driver_profiles where user_id = '22222222-2222-2222-2222-222222222221'));
reset role;

set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select public.start_trip((select booking_id from shared_bookings where n = 1));
reset role;

select t.id as trip_id from public.trips t
where t.booking_id = (select booking_id from shared_bookings where n = 1) \gset

-- Four seats fit; the fifth is rejected.
insert into public.shared_trip_passengers (trip_id, booking_id, seat_number)
select :'trip_id', booking_id, n from shared_bookings where n <= 4;

select tests.assert_true(
  (select count(*) from public.shared_trip_passengers where trip_id = :'trip_id') = 4,
  'four passengers share the CHIPI trip');

select tests.assert_raises(
  format('insert into public.shared_trip_passengers (trip_id, booking_id, seat_number)
          values (%L, %L, 5)',
         :'trip_id', (select booking_id from shared_bookings where n = 5)),
  '23514',
  'a fifth passenger exceeds the vehicle capacity');

-- The driver sees every passenger on the shared trip.
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select tests.assert_true(
  (select count(*) from public.shared_trip_passengers where trip_id = :'trip_id') = 4,
  'driver can read all shared passengers');
select tests.assert_true(
  (select count(*) from public.bookings
   where id in (select booking_id from shared_bookings where n <= 4)) = 4,
  'driver can read every passenger booking');
select public.complete_trip(
  (select booking_id from shared_bookings where n = 1),
  (select fare_total from public.bookings
   where id = (select booking_id from shared_bookings where n = 1))
);
reset role;

-- Restore dispatch mode.
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_update_setting('dispatch_mode', '"auto_nearest"'::jsonb);
reset role;
