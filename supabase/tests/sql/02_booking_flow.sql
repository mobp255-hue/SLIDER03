\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 02 — End-to-end booking flow under RLS:
--      register -> onboard -> approve -> quote -> book -> dispatch -> accept
--      -> arrive -> start -> complete -> cash payment -> earnings -> rating
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Fixtures (superuser)
-- ---------------------------------------------------------------------------
insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'rider1@slide.test',  '{"full_name":"Rider One","phone":"+263771000001"}'),
  ('11111111-1111-1111-1111-111111111112', 'rider2@slide.test',  '{"full_name":"Rider Two","phone":"+263771000002"}'),
  ('22222222-2222-2222-2222-222222222221', 'driver1@slide.test', '{"full_name":"Driver One","phone":"+263771000003"}'),
  ('22222222-2222-2222-2222-222222222222', 'driver2@slide.test', '{"full_name":"Driver Two","phone":"+263771000004"}'),
  ('33333333-3333-3333-3333-333333333331', 'admin@slide.test',   '{"full_name":"Admin","phone":"+263771000005"}')
on conflict (id) do nothing;

insert into public.user_roles (user_id, role) values
  ('22222222-2222-2222-2222-222222222221', 'driver'),
  ('22222222-2222-2222-2222-222222222222', 'driver'),
  ('33333333-3333-3333-3333-333333333331', 'admin')
on conflict (user_id, role) do nothing;

select tests.assert_true(
  (select count(*) from public.profiles
   where id in ('11111111-1111-1111-1111-111111111111',
                '22222222-2222-2222-2222-222222222221',
                '33333333-3333-3333-3333-333333333331')) = 3,
  'auth trigger bootstraps profiles');

-- ---------------------------------------------------------------------------
-- Driver onboarding (as driver 1)
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);

insert into public.driver_profiles (user_id, service_area_id, full_name, phone, licence_number)
select '22222222-2222-2222-2222-222222222221', sa.id, 'Driver One', '+263771000003', 'DL-0001'
from public.service_areas sa where sa.code = 'beitbridge';

select id as d1 from public.driver_profiles
where user_id = '22222222-2222-2222-2222-222222222221' \gset

insert into public.vehicles (driver_id, make, model, year, colour, registration, seats)
values (:'d1', 'Toyota', 'Corolla', 2018, 'White', 'ABC 1234', 4);

insert into public.driver_documents (driver_id, doc_type, storage_path) values
  (:'d1', 'national_id', 'driver-documents/' || :'d1' || '/id.pdf'),
  (:'d1', 'drivers_licence', 'driver-documents/' || :'d1' || '/licence.pdf'),
  (:'d1', 'vehicle_registration', 'driver-documents/' || :'d1' || '/reg.pdf');

select tests.assert_true(
  (select status from public.driver_profiles where id = :'d1') = 'pending',
  'new driver starts pending');

-- A driver may edit contact details but never their own verification status:
-- the column guard rejects the write even though the row is theirs.
select tests.assert_raises(
  format('update public.driver_profiles set status = ''approved'' where id = %L', :'d1'),
  '42501',
  'driver cannot self-approve');
select tests.assert_true(
  (select status from public.driver_profiles where id = :'d1') = 'pending',
  'driver status is unchanged after a rejected self-approval');

-- Unverified drivers cannot go online.
select tests.assert_raises(
  'select public.set_driver_online(true)',
  '42501',
  'unverified driver cannot go online');

-- ---------------------------------------------------------------------------
-- Administrator verification (as admin)
-- ---------------------------------------------------------------------------
reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);

do $$
declare r record;
begin
  for r in select id from public.driver_documents
           where driver_id = (select id from public.driver_profiles
                              where user_id = '22222222-2222-2222-2222-222222222221')
  loop
    perform public.admin_review_document(r.id, 'approved', null);
  end loop;
end $$;

select tests.assert_raises(
  format('select public.admin_set_driver_status(%L, ''approved'')', :'d1'),
  '23514',
  'driver cannot be approved before the vehicle is verified');

select (public.admin_verify_vehicle(
  (select id from public.vehicles where driver_id = :'d1' limit 1), true
)).is_verified as vehicle_verified \gset
select tests.assert_true(:'vehicle_verified'::boolean, 'admin verifies vehicle through audited RPC');

select (public.admin_set_driver_status(:'d1', 'approved')).status as approved_status \gset
select tests.assert_true(:'approved_status' = 'approved', 'admin approves driver');

-- ---------------------------------------------------------------------------
-- Driver goes online and publishes a location
-- ---------------------------------------------------------------------------
reset role;
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);

select (public.set_driver_online(true)).is_online as online_flag \gset
select tests.assert_true(:'online_flag'::boolean, 'approved driver can go online');

select public.update_driver_location(-22.2160, 29.9990, 0, 0, 5);

select tests.assert_true(
  (select count(*) from public.driver_latest_locations where driver_id = :'d1') = 1,
  'driver location is recorded');

-- A client may not write a location directly or keep publishing after going
-- offline. Re-enable presence before continuing the original ride flow.
select tests.assert_raises(
  format('insert into public.driver_locations (driver_id, lat, lng) values (%L, -22.2160, 29.9990)', :'d1'),
  '42501',
  'driver location writes cannot bypass the presence RPC');

select public.set_driver_online(false);
select tests.assert_raises(
  'select public.update_driver_location(-22.2160, 29.9990, 0, 0, 5)',
  '42501',
  'an offline driver cannot publish a GPS fix');
select public.set_driver_online(true);
select public.update_driver_location(-22.2160, 29.9990, 0, 0, 5);
select tests.assert_true(
  (select count(*) from public.driver_latest_locations where driver_id = :'d1') = 1,
  'approved driver can resume GPS after returning online');

-- ---------------------------------------------------------------------------
-- Rider quotes a fare
-- ---------------------------------------------------------------------------
reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

select id, total_fare, currency_code, distance_km
from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2085, 30.0169) \gset q_

select tests.assert_true(:'q_total_fare'::numeric = 40, 'SOLO local quote is R40');
select tests.assert_true(:'q_currency_code' = 'ZAR', 'quote carries ZAR');

-- ---------------------------------------------------------------------------
-- Rider creates the booking (server-side fare only)
-- ---------------------------------------------------------------------------
select id, status, fare_total, currency_code, reference
from public.create_booking(:'q_id'::uuid) \gset b_

select tests.assert_true(:'b_status' = 'searching', 'booking enters searching after dispatch');
select tests.assert_true(:'b_fare_total'::numeric = 40, 'booking keeps the quoted fare');
select tests.assert_true(:'b_currency_code' = 'ZAR', 'booking stores the currency');

-- Quote is single-use.
select tests.assert_raises(
  format('select public.create_booking(%L)', :'q_id'),
  '23505',
  'a consumed quote cannot be reused');

-- Push queue receives booking and driver-offer notifications without changing dispatch.
reset role;
select tests.assert_true(
  (select count(*) from public.notifications n
   join public.push_notification_jobs j on j.notification_id = n.id
   where n.user_id = '11111111-1111-1111-1111-111111111111'
     and n.type = 'booking_created') = 1,
  'booking confirmation is queued for push delivery');
select tests.assert_true(
  (select count(*) from public.notifications n
   join public.push_notification_jobs j on j.notification_id = n.id
   where n.user_id = '22222222-2222-2222-2222-222222222221'
     and n.type = 'driver_offer') = 1,
  'driver offer is notified and queued for push delivery');

-- ---------------------------------------------------------------------------
-- Driver accepts; assignment is atomic
-- ---------------------------------------------------------------------------
reset role;
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);

select tests.assert_true(
  (select count(*) from public.driver_assignments where booking_id = :'b_id' and status = 'offered') = 1,
  'driver receives exactly one offer');

select (public.accept_booking(:'b_id'::uuid)).status as assigned_status \gset
select tests.assert_true(:'assigned_status' = 'assigned', 'driver assignment moves booking to assigned');

-- A second accept must fail.
select tests.assert_raises(
  format('select public.accept_booking(%L)', :'b_id'),
  '23505',
  'a booking cannot be accepted twice');

-- ---------------------------------------------------------------------------
-- Rider sees driver and vehicle details, other riders do not
-- ---------------------------------------------------------------------------
reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

select tests.assert_true(
  (select count(*) from public.bookings where id = :'b_id') = 1,
  'rider can read own booking');

select tests.assert_true(
  (select driver_name from public.v_booking_detail where id = :'b_id') = 'Driver One',
  'rider sees the assigned driver name');

select tests.assert_true(
  (select vehicle_registration from public.v_booking_detail where id = :'b_id') = 'ABC 1234',
  'rider sees the vehicle registration');

select tests.assert_true(
  (select count(*) from public.driver_profiles where id = :'d1') = 1,
  'rider can read assigned driver profile');

reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);

select tests.assert_true(
  (select count(*) from public.bookings where id = :'b_id') = 0,
  'another rider cannot read the booking');

select tests.assert_true(
  (select count(*) from public.driver_profiles where id = :'d1') = 0,
  'another rider cannot read the driver profile');

select tests.assert_true(
  (select count(*) from public.payments where booking_id = :'b_id') = 0,
  'another rider cannot read the payment');

-- ---------------------------------------------------------------------------
-- Trip lifecycle
-- ---------------------------------------------------------------------------
reset role;
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);

select (public.driver_arrived(:'b_id'::uuid)).status as arrived_status \gset
select tests.assert_true(:'arrived_status' = 'driver_arrived', 'driver marks arrival');

select (public.start_trip(:'b_id'::uuid, -22.2160, 29.9990)).status as started_status \gset
select tests.assert_true(:'started_status' = 'in_progress', 'trip starts');

-- Driver cannot invent a different cash amount.
select tests.assert_raises(
  format('select public.complete_trip(%L, 10)', :'b_id'),
  '23514',
  'cash amount must match the confirmed fare');

select (public.complete_trip(:'b_id'::uuid, 40)).status as completed_status \gset
select tests.assert_true(:'completed_status' = 'completed', 'trip completes');

-- Trip lifecycle notifications are also queued for the rider.
reset role;
select tests.assert_true(
  (select count(*) from public.notifications n
   join public.push_notification_jobs j on j.notification_id = n.id
   where n.user_id = '11111111-1111-1111-1111-111111111111'
     and n.type in ('driver_arrived','trip_started','trip_completed')) = 3,
  'arrival, trip-start and trip-complete events are queued for push delivery');
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);

-- ---------------------------------------------------------------------------
-- Money: cash payment and earnings ledger
-- ---------------------------------------------------------------------------
select tests.assert_true(
  (select status from public.payments where booking_id = :'b_id') = 'paid',
  'cash payment recorded as paid');

select tests.assert_true(
  (select amount from public.payments where booking_id = :'b_id') = 40,
  'cash payment amount equals fare');

select tests.assert_true(
  (select currency_code from public.payments where booking_id = :'b_id') = 'ZAR',
  'payment keeps the booking currency');

select tests.assert_true(
  (select gross_amount from public.driver_earnings where booking_id = :'b_id') = 40,
  'earnings gross equals fare');

select tests.assert_true(
  (select commission_amount from public.driver_earnings where booking_id = :'b_id') = 0,
  'no commission during the full-share window');

select tests.assert_true(
  (select net_amount from public.driver_earnings where booking_id = :'b_id') = 40,
  'driver keeps 100% during the full-share window');

-- Duplicate cash settlement is rejected by the database.
select tests.assert_raises(
  format('select public.record_cash_payment(%L, 40)', :'b_id'),
  '23505',
  'duplicate cash payment is rejected');

-- ---------------------------------------------------------------------------
-- Rating
-- ---------------------------------------------------------------------------
reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

select public.submit_rating(:'b_id'::uuid, 5, 'Smooth ride');

select tests.assert_true(
  (select rating_avg from public.driver_profiles where id = :'d1') = 5.00,
  'driver rating aggregate updates');

select tests.assert_true(
  (select count(*) from public.booking_events where booking_id = :'b_id') >= 6,
  'booking event trail is complete');

select tests.assert_true(
  (select count(*) from public.notifications
   where user_id = '11111111-1111-1111-1111-111111111111') >= 3,
  'rider receives notifications');

reset role;
