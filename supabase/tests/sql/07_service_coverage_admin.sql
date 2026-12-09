\set ON_ERROR_STOP on
set client_min_messages to notice;

-- =============================================================================
-- 07 — Audited service configuration and live coverage enforcement
-- =============================================================================

-- Administrators configure the initial Beitbridge market through audited RPCs.
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);

select public.admin_initialize_beitbridge_launch();
select tests.assert_true(
  (select count(*) from public.services s join public.service_areas a on a.id = s.service_area_id where a.code = 'beitbridge' and s.is_active) >= 5,
  'initializer ensures the five passenger launch services exist');

select tests.assert_true(
  (select is_active from public.service_areas where code = 'beitbridge'),
  'Beitbridge is initially active');

select tests.assert_true(
  (select count(*) from public.service_zones z
   join public.service_areas a on a.id = z.service_area_id
   where a.code = 'beitbridge' and z.is_active) >= 1,
  'Beitbridge has active coverage zones');

-- New services are created with a fare rule before being activated.
select (public.admin_create_passenger_service(
  (select id from public.service_areas where code = 'beitbridge'),
  'admin_test_ride', 'Admin Test Ride', 'solo', 22, 0, 22, null
)).id as new_service_id \gset

select tests.assert_true(
  (select is_active from public.services where id = :'new_service_id'),
  'new passenger service is activated only after pricing is created');

select tests.assert_true(
  exists (select 1 from public.pricing_rules
          where service_id = :'new_service_id'::uuid
            and effective_to is null),
  'new passenger service has an active fare rule');

select tests.assert_raises(
  format('select public.admin_create_passenger_service(%L, %L, %L, %L, 10, 0, 10, null)',
    (select id::text from public.service_areas where code = 'beitbridge'),
    'admin_test_delivery', 'Not a passenger ride', 'delivery'),
  '23514',
  'admin service creation rejects non-passenger categories');

reset role;

-- Direct administrator table writes are removed; the audited RPC is required.
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select tests.assert_raises(
  format('insert into public.service_zones(service_area_id,code,name,centre_lat,centre_lng,radius_km)
          values (%L, ''unaudited_zone'', ''Unaudited Zone'', -22.2167, 30.0000, 1)',
    (select id::text from public.service_areas where code = 'beitbridge')),
  '42501',
  'administrator cannot create a service zone without the audited RPC');

select public.admin_set_service_area_active(
  (select id from public.service_areas where code = 'beitbridge'), false
);
reset role;

-- A quote cannot be created for a disabled market.
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select tests.assert_raises(
  'select public.quote_fare((select id from public.services where code = ''solo_local''), -22.2167, 30.0000, -22.2085, 30.0169)',
  'P0002',
  'deactivated Beitbridge market rejects new fare quotes');

reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
select public.admin_set_service_area_active(
  (select id from public.service_areas where code = 'beitbridge'), true
);

-- Pickup and drop-off must each fall within an active named service zone.
reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select tests.assert_raises(
  'select public.quote_fare((select id from public.services where code = ''solo_local''), -22.2167, 30.0000, -22.3000, 30.1000)',
  '23514',
  'drop-off outside all active zones is rejected');

-- Disabling all zones closes booking coverage even while the market is active.
reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
do $$
declare
  v_area uuid := (select id from public.service_areas where code = 'beitbridge');
  z record;
begin
  for z in select * from public.service_zones where service_area_id = v_area loop
    perform public.admin_upsert_service_zone(
      z.id, z.service_area_id, z.code, z.name,
      z.centre_lat, z.centre_lng, z.radius_km, false
    );
  end loop;
end $$;

reset role;
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select tests.assert_raises(
  'select public.quote_fare((select id from public.services where code = ''solo_local''), -22.2167, 30.0000, -22.2085, 30.0169)',
  '23514',
  'market with no active zones rejects new quotes');

-- Restore zones for the remaining local test database checks.
reset role;
set role authenticated;
select set_config('test.uid', '33333333-3333-3333-3333-333333333331', false);
do $$
declare
  v_area uuid := (select id from public.service_areas where code = 'beitbridge');
  z record;
begin
  for z in select * from public.service_zones where service_area_id = v_area loop
    perform public.admin_upsert_service_zone(
      z.id, z.service_area_id, z.code, z.name,
      z.centre_lat, z.centre_lng, z.radius_km, true
    );
  end loop;
end $$;

select tests.assert_true(
  public.verify_audit_chain() is null,
  'service area and zone changes preserve the administrator audit chain');
reset role;
