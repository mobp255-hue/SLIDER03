\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 06 — Security: RLS, privilege boundaries, append-only audit, digital payments
-- =============================================================================

select tests.assert_true(
  (select count(*) from public.administrator_audit_logs) > 0,
  'administrator actions are audited');

select tests.assert_true(
  public.verify_audit_chain() is null,
  'audit hash chain verifies');

select tests.assert_raises(
  'update public.administrator_audit_logs set action = ''tampered'' where id = (select min(id) from public.administrator_audit_logs)',
  '42501',
  'audit rows cannot be modified');

select tests.assert_raises(
  'delete from public.administrator_audit_logs where id = (select min(id) from public.administrator_audit_logs)',
  '42501',
  'audit rows cannot be deleted');

select tests.assert_raises(
  'delete from public.booking_events where id = (select min(id) from public.booking_events)',
  '42501',
  'booking events cannot be deleted');

-- ---------------------------------------------------------------------------
-- Rider privilege boundaries
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

select tests.assert_raises(
  format('insert into public.payments (booking_id, rider_id, method, status, amount, currency_code, idempotency_key)
          values (%L, ''11111111-1111-1111-1111-111111111111'', ''cash'', ''paid'', 40, ''ZAR'', ''forged'')',
         (select id::text from public.bookings where rider_id = '11111111-1111-1111-1111-111111111111' limit 1)),
  '42501',
  'rider cannot insert a payment row');

do $$
declare
  v_rows int;
begin
  update public.payments set status = 'paid'
  where booking_id = (select id from public.bookings
                      where rider_id = '11111111-1111-1111-1111-111111111111' limit 1);
  get diagnostics v_rows = row_count;
  perform tests.assert_true(v_rows = 0, 'rider cannot mark a payment paid');
end $$;

select tests.assert_raises(
  'insert into public.user_roles (user_id, role) values (''11111111-1111-1111-1111-111111111111'', ''admin'')',
  '42501',
  'rider cannot grant themselves the admin role');

select tests.assert_raises(
  'update public.profiles set is_suspended = true where id = ''11111111-1111-1111-1111-111111111111''',
  '42501',
  'suspension is not client-editable');

select tests.assert_raises(
  'select public.admin_suspend_rider(''11111111-1111-1111-1111-111111111111'', true, ''test reason'')',
  '42501',
  'rider cannot call the administrator suspension RPC');

select tests.assert_raises(
  'select public.admin_verify_vehicle(''00000000-0000-0000-0000-000000000001'', true)',
  '42501',
  'rider cannot call the administrator vehicle verification RPC');

select tests.assert_raises(
  format('select public.confirm_digital_payment(%L, ''fake'', 40, true)',
         (select id::text from public.payments limit 1)),
  '42501',
  'digital payment confirmation requires the service role');

select tests.assert_true(
  (select count(*) from public.administrator_audit_logs) = 0,
  'rider cannot read audit logs');

reset role;

-- Anonymous callers see nothing.
set role anon;
select tests.assert_raises('select count(*) from public.bookings', '42501',
  'anonymous role has no table access to bookings');
select tests.assert_raises('select count(*) from public.driver_profiles', '42501',
  'anonymous role has no table access to drivers');
reset role;

-- ---------------------------------------------------------------------------
-- Driver privilege boundaries
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);

select tests.assert_true(
  (select count(*) from public.notifications
   where user_id = '11111111-1111-1111-1111-111111111111') = 0,
  'driver cannot read another user''s notifications');

do $$
declare
  v_rows int;
begin
  update public.bookings set status = 'cancelled'
  where status in ('assigned', 'in_progress');
  get diagnostics v_rows = row_count;
  perform tests.assert_true(v_rows = 0, 'driver cannot update booking state directly');
end $$;

reset role;

-- ---------------------------------------------------------------------------
-- Verified digital payment (service-role webhook path)
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

select id from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100) \gset q6_
select id as b6 from public.create_booking(:'q6_id'::uuid, 'ecocash') \gset
reset role;

set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_assign_driver(:'b6'::uuid,
  (select id from public.driver_profiles where user_id = '22222222-2222-2222-2222-222222222221'));
reset role;

set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222221', false);
select public.start_trip(:'b6'::uuid);
select public.complete_trip(:'b6'::uuid);
reset role;

select tests.assert_true(
  (select status from public.payments where booking_id = :'b6') = 'pending',
  'digital payment stays pending until the provider confirms');

select tests.assert_true(
  (select count(*) from public.driver_earnings where booking_id = :'b6') = 0,
  'no earnings before digital settlement');

select id as p6, amount as p6_amount from public.payments where booking_id = :'b6' \gset

set role service_role;
select set_config('request.jwt.claim.role', 'service_role', false);
select (public.confirm_digital_payment(
  :'p6'::uuid, 'EC-TEST-1', :'p6_amount'::numeric, true,
  '{"reason":"verified in test"}'::jsonb)).status as digital_status \gset
reset role;

select tests.assert_true(:'digital_status' = 'paid', 'service role can confirm a verified digital payment');

select tests.assert_true(
  (select count(*) from public.driver_earnings where booking_id = :'b6') = 1,
  'digital settlement writes exactly one earnings row');

-- Replaying the same webhook is idempotent.
set role service_role;
select set_config('request.jwt.claim.role', 'service_role', false);
select (public.confirm_digital_payment(
  :'p6'::uuid, 'EC-TEST-1', :'p6_amount'::numeric, true,
  '{"reason":"replay"}'::jsonb)).status as replay_status \gset
reset role;

select tests.assert_true(:'replay_status' = 'paid', 'payment webhook replay is idempotent');
select tests.assert_true(
  (select count(*) from public.driver_earnings where booking_id = :'b6') = 1,
  'replay does not duplicate earnings');

select tests.assert_true(
  (select count(*) from public.payments where booking_id = :'b6' and status = 'paid') = 1,
  'exactly one settled payment exists for the booking');


-- ---------------------------------------------------------------------------
-- Audited administrator mutation paths
-- ---------------------------------------------------------------------------
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);

select public.admin_suspend_rider(
  '11111111-1111-1111-1111-111111111112',
  true,
  'Security test suspension'
);
select tests.assert_true(
  (select is_suspended from public.profiles
   where id = '11111111-1111-1111-1111-111111111112'),
  'administrator can suspend a rider through the RPC'
);

select public.admin_suspend_rider(
  '11111111-1111-1111-1111-111111111112',
  false,
  null
);
select tests.assert_true(
  not (select is_suspended from public.profiles
       where id = '11111111-1111-1111-1111-111111111112'),
  'administrator can reactivate a suspended rider through the RPC'
);
reset role;

select tests.assert_true(
  (select count(*) from public.administrator_audit_logs
   where entity_type = 'profiles'
     and entity_id = '11111111-1111-1111-1111-111111111112'
     and action in ('rider.suspended', 'rider.reactivated')) = 2,
  'rider suspension and reactivation are both audited'
);
select tests.assert_true(
  public.verify_audit_chain() is null,
  'audit chain remains valid after administrator mutations'
);


-- A quote issued before suspension cannot be converted into a booking, and
-- suspended accounts cannot obtain new quotes.
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);
select id as suspended_quote_id
from public.quote_fare(
  (select id from public.services where code = 'solo_local'),
  -22.2167, 30.0000, -22.2100, 30.0100
) \gset

reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_suspend_rider(
  '11111111-1111-1111-1111-111111111112', true, 'Suspension enforcement test'
);
reset role;

set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111112', false);
select tests.assert_raises(
  format('select public.create_booking(%L)', :'suspended_quote_id'),
  '42501',
  'suspended rider cannot convert an existing quote into a booking'
);
select tests.assert_raises(
  'select public.quote_fare((select id from public.services where code = ''solo_local''), -22.2167, 30.0000, -22.2100, 30.0100)',
  '42501',
  'suspended rider cannot request a new fare quote'
);
reset role;

set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_suspend_rider(
  '11111111-1111-1111-1111-111111111112', false, null
);
reset role;
