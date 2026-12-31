\set ON_ERROR_STOP on
begin;
-- Local-only stand-ins for the asynchronous webhook. No network or real secrets.
create schema vault;
create schema net;
create view vault.decrypted_secrets as select 'slide_github_actions_token' as name,'fake' as decrypted_secret;
create table net.calls (payload jsonb);
create function net.http_post(url text,headers jsonb,body jsonb,timeout_milliseconds int)
returns bigint language plpgsql as $$
begin
 insert into net.calls values(body);
 return 1;
end;
$$;
select tests.assert_true(not has_function_privilege('anon','public.admin_create_service_area(text,text,text,double precision,double precision,numeric)','execute'),'no anonymous market creation');
select tests.assert_true(not has_function_privilege('authenticated','public._dispatch_locked(uuid)','execute'),'internal dispatch cannot be called by riders');
select tests.assert_true(not has_function_privilege('authenticated','public.slide_offer_deadline(uuid)','execute'),'only worker can check queue lease');
set role authenticated;
select set_config('test.uid','11111111-1111-1111-1111-111111111111',true);
select tests.assert_raises($q$select public.admin_create_service_area('test','Test','USD',-20,30,5)$q$,'42501','ordinary rider cannot create market');
select set_config('test.uid','33333333-3333-3333-3333-333333333331',true);
select tests.assert_raises($q$select public.admin_create_service_area('test','Test','USD',-91,30,5)$q$,'23514','invalid coverage rejected');
select id as market_id from public.admin_create_service_area('test','Test','USD',-20,30,5) \gset
select tests.assert_true(exists(select 1 from public.service_zones where service_area_id=:'market_id' and is_active and radius_km=5),'new market has active first zone');
select id as service from public.admin_create_passenger_service(:'market_id','market_solo','City Solo','solo',1,0.4,1) \gset
select tests.assert_true((select service_area_id=:'market_id' and is_active from public.services where id=:'service'),'new service uses chosen area');
select tests.assert_true(public.verify_audit_chain() is null,'market creation preserves audit chain');
select tests.assert_raises($q$select public.admin_create_service_area('test','Test','USD',-20,30,5)$q$,'23505','duplicate market prevented');
select public.admin_update_setting('dispatch_mode','"broadcast"');
reset role;
-- Release outstanding offers from the earlier security fixtures inside this rollback.
update public.driver_assignments set status='timed_out' where status='offered';
update public.driver_profiles set is_online=true,is_available=true,last_online_at=now() where status='approved';
insert into public.driver_locations(driver_id,lat,lng,recorded_at)
 select id,-22.2160,29.9990,now() from public.driver_profiles where status='approved';
update public.push_notification_jobs set status='skipped';
set role authenticated;
select set_config('test.uid','11111111-1111-1111-1111-111111111112',true);
select id from public.quote_fare((select id from public.services where code='solo_local'),-22.2167,30,-22.2085,30.0169) \gset q_
select id as bid from public.create_booking(:'q_id','cash',1,false,false,0,null) \gset
reset role;
select tests.assert_true((select count(*)=2 from public.driver_assignments where booking_id=:'bid' and status='offered'),'confirmation broadcasts two offers');
select tests.assert_true((select count(*)=1 and bool_and(payload='{"ref":"build/slide-platform"}') from net.calls),'one wake-up for both offers');
select tests.assert_true((select count(*)=2 from public.claim_slide_push_jobs(2) where notification_type='driver_offer'),'offers claimed ahead of rider confirmations');
select id as job from public.push_notification_jobs where user_id='22222222-2222-2222-2222-222222222221' and status='processing' \gset
select tests.assert_true(public.slide_offer_deadline(:'job')>now(),'active offer can be delivered');
set role authenticated;
select set_config('test.uid','22222222-2222-2222-2222-222222222221',true);
select public.reject_booking(:'bid','test');
select tests.assert_raises(format('select public.accept_booking(%L)',:'bid'),'42501','rejected driver cannot win broadcast');
reset role;
select tests.assert_true(public.slide_offer_deadline(:'job') is null,'rejected offers are suppressed');
select tests.assert_true((select status='searching' from public.bookings where id=:'bid'),'one rejection leaves remaining offer open');
select tests.assert_true(not exists(select 1 from public.notifications where data->>'booking_id'=:'bid' and type='driver_declined'),'no manual selection prompt in broadcast');
savepoint win_test;
set role authenticated;
select set_config('test.uid','22222222-2222-2222-2222-222222222222',true);
select public.accept_booking(:'bid');
reset role;
select tests.assert_true((select d.driver_id=a.driver_id from public.v_booking_detail d join public.driver_assignments a on a.booking_id=d.id and a.status='accepted' where d.id=:'bid'),'rider sees the winning driver');
rollback to win_test;
update public.driver_assignments set expires_at=now()-interval '1 second' where booking_id=:'bid' and status='offered';
update public.bookings set requested_at=now()-interval '6 minutes' where id=:'bid';
update public.driver_profiles set last_online_at=now()-interval '6 minutes';
update public.driver_locations set recorded_at=recorded_at-interval '10 minutes';
select public.dispatch_sweep();
select tests.assert_true((select status='no_drivers' from public.bookings where id=:'bid'),'old request ends without a fresh broadcast');
select tests.assert_true(not exists(select 1 from public.driver_profiles where status='approved' and (is_available or is_online)),'idle stale GPS sessions expire');
rollback;
