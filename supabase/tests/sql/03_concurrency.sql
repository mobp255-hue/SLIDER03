\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 03 — Broadcast dispatch and concurrent acceptance (atomic assignment)
-- =============================================================================

-- Second approved driver fixture (bypasses onboarding; onboarding is covered
-- end-to-end in 02).
insert into public.driver_profiles
  (user_id, service_area_id, status, full_name, phone, is_online, is_available, approved_at)
select '22222222-2222-2222-2222-222222222222', sa.id, 'approved', 'Driver Two',
       '+263771000004', true, true, now()
from public.service_areas sa where sa.code = 'beitbridge'
on conflict (user_id) do nothing;

insert into public.vehicles (driver_id, make, model, registration, is_verified, is_active)
select dp.id, 'Honda', 'Fit', 'XYZ 9876', true, true
from public.driver_profiles dp
where dp.user_id = '22222222-2222-2222-2222-222222222222'
  and not exists (select 1 from public.vehicles v where v.registration = 'XYZ 9876');

insert into public.driver_locations (driver_id, lat, lng, recorded_at)
select dp.id, -22.2155, 29.9995, now()
from public.driver_profiles dp
where dp.user_id = '22222222-2222-2222-2222-222222222222';

-- Broadcast mode is an administrator setting.
reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_update_setting('dispatch_mode', '"broadcast"'::jsonb);
reset role;

-- Rider books; both eligible drivers receive an offer.
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select id from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100) \gset q3_
select id as b3 from public.create_booking(:'q3_id'::uuid) \gset
reset role;

select tests.assert_true(
  (select count(*) from public.driver_assignments
   where booking_id = :'b3' and status = 'offered') = 2,
  'broadcast dispatch offers the booking to every eligible driver');

select dblink_connect('c1', 'dbname=slide_test');
select dblink_connect('c2', 'dbname=slide_test');
select dblink_exec('c1', 'set test.uid = ''22222222-2222-2222-2222-222222222221''');
select dblink_exec('c2', 'set test.uid = ''22222222-2222-2222-2222-222222222222''');

-- Connection 1 takes the booking row lock and accepts.
select dblink_exec('c1', 'begin');
select * from dblink('c1',
  format('select 1 from public.accept_booking(%L)', :'b3')) as t(x int);

-- Connection 2 attempts the same booking while the lock is held.
select dblink_send_query('c2',
  format('select 1 from public.accept_booking(%L)', :'b3'));
select pg_sleep(0.8);
select dblink_exec('c1', 'commit');
select pg_sleep(0.3);

do $$
begin
  begin
    perform * from dblink_get_result('c2') as t(x int);
    raise exception 'ASSERTION FAILED: two drivers accepted the same booking';
  exception
    when others then
      if sqlerrm like '%ASSERTION FAILED%' then
        raise;
      end if;
      raise notice 'PASS: concurrent second acceptance rejected (%)', sqlerrm;
  end;
end $$;

select tests.assert_true(
  (select count(*) from public.driver_assignments
   where booking_id = :'b3' and status = 'accepted') = 1,
  'exactly one accepted assignment exists after the race');

select tests.assert_true(
  (select status from public.bookings where id = :'b3') = 'assigned',
  'booking is assigned exactly once');

select dblink_disconnect('c1');
select dblink_disconnect('c2');

-- The database itself rejects a second live assignment.
select tests.assert_raises(
  format('insert into public.driver_assignments (booking_id, driver_id, status) values (%L, %L, ''accepted'')',
         :'b3',
         (select id::text from public.driver_profiles
          where user_id = '22222222-2222-2222-2222-222222222222')),
  '23505',
  'unique index forbids a second live assignment');

-- Close the trip so the driver is available for the next test file.
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select public.start_trip(:'b3'::uuid);
select public.complete_trip(:'b3'::uuid, 40);
reset role;

-- Restore the default dispatch mode.
reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_update_setting('dispatch_mode', '"auto_nearest"'::jsonb);
reset role;
