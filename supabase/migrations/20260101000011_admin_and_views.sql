-- =============================================================================
-- 0011: Administrator operations, maintenance, reporting views, grants
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Pricing administration (versioned: old rule is closed, new rule starts now)
-- ---------------------------------------------------------------------------
create or replace function public.admin_upsert_pricing_rule(
  p_service_id uuid,
  p_base_fare numeric,
  p_per_km_rate numeric default 0,
  p_per_minute_rate numeric default 0,
  p_minimum_fare numeric default 0,
  p_maximum_distance_km numeric default null,
  p_effective_from timestamptz default now(),
  p_notes text default null
)
returns public.pricing_rules
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_area public.service_areas;
  v_rule public.pricing_rules;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select sa.* into v_area
  from public.service_areas sa
  join public.services s on s.service_area_id = sa.id
  where s.id = p_service_id;
  if not found then raise exception 'SERVICE_NOT_FOUND' using errcode = 'no_data_found'; end if;

  if p_base_fare < 0 or p_per_km_rate < 0 or p_per_minute_rate < 0 or p_minimum_fare < 0 then
    raise exception 'NEGATIVE_FARE' using errcode = 'check_violation';
  end if;

  update public.pricing_rules
     set effective_to = least(coalesce(effective_to, p_effective_from), p_effective_from)
   where service_id = p_service_id
     and (effective_to is null or effective_to > p_effective_from);

  insert into public.pricing_rules (
    service_id, currency_code, base_fare, per_km_rate, per_minute_rate,
    minimum_fare, maximum_distance_km, effective_from, created_by, notes
  ) values (
    p_service_id, v_area.currency_code, p_base_fare, p_per_km_rate, p_per_minute_rate,
    p_minimum_fare, p_maximum_distance_km, p_effective_from, auth.uid(), p_notes
  )
  returning * into v_rule;

  perform public.write_audit_log(
    'pricing_rule.created', 'pricing_rules', v_rule.id::text, null, to_jsonb(v_rule));

  return v_rule;
end;
$$;

create or replace function public.admin_update_setting(p_key text, p_value jsonb)
returns public.platform_settings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_old public.platform_settings;
  v_new public.platform_settings;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_old from public.platform_settings where key = p_key;

  insert into public.platform_settings (key, value, updated_by, updated_at)
  values (p_key, p_value, auth.uid(), now())
  on conflict (key) do update
    set value = excluded.value, updated_by = excluded.updated_by, updated_at = now()
  returning * into v_new;

  perform public.write_audit_log(
    'setting.updated', 'platform_settings', p_key,
    case when v_old.key is null then null else to_jsonb(v_old) end,
    to_jsonb(v_new));

  return v_new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Driver administration
-- ---------------------------------------------------------------------------
create or replace function public.admin_review_document(
  p_document_id uuid,
  p_status text,
  p_reason text default null
)
returns public.driver_documents
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_doc public.driver_documents;
  v_status public.document_status := p_status::public.document_status;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if v_status not in ('approved', 'rejected') then
    raise exception 'INVALID_REVIEW_STATUS' using errcode = 'check_violation';
  end if;

  update public.driver_documents
     set status = v_status, reviewed_by = auth.uid(), reviewed_at = now(),
         rejection_reason = case when v_status = 'rejected' then p_reason else null end
   where id = p_document_id
   returning * into v_doc;

  if not found then raise exception 'DOCUMENT_NOT_FOUND' using errcode = 'no_data_found'; end if;

  perform public.write_audit_log(
    'driver_document.' || v_status::text, 'driver_documents', p_document_id::text,
    null, to_jsonb(v_doc));

  return v_doc;
end;
$$;

create or replace function public.admin_set_driver_status(
  p_driver_id uuid,
  p_status text,
  p_reason text default null
)
returns public.driver_profiles
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_old public.driver_profiles;
  v_new public.driver_profiles;
  v_status public.driver_status := p_status::public.driver_status;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_old from public.driver_profiles where id = p_driver_id;
  if not found then raise exception 'DRIVER_NOT_FOUND' using errcode = 'no_data_found'; end if;

  if v_status = 'approved' and (
    select count(distinct d.doc_type)
    from public.driver_documents d
    where d.driver_id = p_driver_id
      and d.status = 'approved'
      and d.doc_type in ('national_id', 'drivers_licence', 'vehicle_registration')
  ) < 3 then
    raise exception 'DOCUMENTS_NOT_VERIFIED'
      using errcode = 'check_violation',
            detail = 'Approved national ID, drivers licence and vehicle registration are required.';
  end if;

  if v_status = 'approved' and not exists (
    select 1 from public.vehicles v where v.driver_id = p_driver_id and v.is_verified
  ) then
    raise exception 'VEHICLE_NOT_VERIFIED'
      using errcode = 'check_violation',
            detail = 'A verified vehicle is required before approval.';
  end if;

  update public.driver_profiles
     set status = v_status,
         approved_at = case when v_status = 'approved' then coalesce(approved_at, now()) else approved_at end,
         approved_by = case when v_status = 'approved' then auth.uid() else approved_by end,
         rejected_reason = case when v_status = 'rejected' then p_reason else rejected_reason end,
         suspended_reason = case when v_status = 'suspended' then p_reason else suspended_reason end,
         is_online = case when v_status = 'approved' then is_online else false end,
         is_available = case when v_status = 'approved' then is_available else false end
   where id = p_driver_id
   returning * into v_new;

  perform public.write_audit_log(
    'driver.status.' || v_status::text, 'driver_profiles', p_driver_id::text,
    to_jsonb(v_old), to_jsonb(v_new));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_new.user_id, 'driver_status', 'Driver account ' || v_status::text,
          coalesce(p_reason, 'Your driver account status changed.'),
          jsonb_build_object('status', v_status));

  return v_new;
end;
$$;

create or replace function public.admin_assign_driver(p_booking_id uuid, p_driver_id uuid)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_booking public.bookings;
  v_driver public.driver_profiles;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_booking.status in ('completed', 'cancelled', 'expired') then
    raise exception 'INVALID_BOOKING_STATE' using errcode = 'check_violation';
  end if;

  select * into v_driver from public.driver_profiles where id = p_driver_id;
  if not found then raise exception 'DRIVER_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_driver.status <> 'approved' then
    raise exception 'DRIVER_NOT_APPROVED' using errcode = 'check_violation';
  end if;
  if v_driver.service_area_id <> v_booking.service_area_id then
    raise exception 'DRIVER_OUTSIDE_SERVICE_AREA' using errcode = 'check_violation';
  end if;

  if exists (
    select 1 from public.driver_assignments da
    where da.driver_id = p_driver_id
      and da.booking_id <> p_booking_id
      and da.status in ('offered', 'accepted')
  ) then
    raise exception 'DRIVER_BUSY' using errcode = 'check_violation';
  end if;

  update public.driver_assignments
     set status = 'cancelled', responded_at = now()
   where booking_id = p_booking_id and status in ('offered', 'accepted');

  insert into public.driver_assignments
    (booking_id, driver_id, status, offered_at, responded_at)
  values (p_booking_id, p_driver_id, 'accepted', now(), now());

  update public.bookings
     set status = 'assigned', assigned_at = now(), dispatch_mode = 'manual'
   where id = p_booking_id
   returning * into v_booking;

  insert into public.trips (booking_id, driver_id, status, fare_total, currency_code)
  values (p_booking_id, p_driver_id, 'pending', v_booking.fare_total, v_booking.currency_code)
  on conflict (booking_id) do nothing;

  update public.driver_profiles set is_available = false where id = p_driver_id;

  insert into public.booking_events (booking_id, event_type, actor_id, actor_role, payload)
  values (p_booking_id, 'driver_assigned_manually', auth.uid(), 'admin',
          jsonb_build_object('driver_id', p_driver_id));

  perform public.write_audit_log(
    'booking.manual_assignment', 'bookings', p_booking_id::text, null,
    jsonb_build_object('driver_id', p_driver_id));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'driver_assigned', 'Driver on the way',
          'A driver has been assigned to your ride.',
          jsonb_build_object('booking_id', p_booking_id));

  return v_booking;
end;
$$;

create or replace function public.admin_grant_role(p_user_id uuid, p_role text)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_role public.user_role := p_role::public.user_role;
begin
  if not public.is_super_admin() then
    raise exception 'SUPER_ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if v_role = 'super_admin' then
    raise exception 'SUPER_ADMIN_NOT_GRANTABLE_VIA_API' using errcode = 'insufficient_privilege';
  end if;

  insert into public.user_roles (user_id, role, granted_by)
  values (p_user_id, v_role, auth.uid())
  on conflict (user_id, role) do nothing;

  perform public.write_audit_log('role.granted', 'user_roles', p_user_id::text, null,
    jsonb_build_object('role', v_role));
end;
$$;

-- ---------------------------------------------------------------------------
-- Account deletion (privacy): scrub personal data, keep financial records
-- ---------------------------------------------------------------------------
create or replace function public.request_account_deletion()
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  update public.bookings
     set status = 'cancelled', cancelled_at = now(), cancelled_by = v_uid,
         cancellation_reason = 'account_deleted'
   where rider_id = v_uid and status in ('requested', 'searching', 'assigned', 'driver_arriving', 'driver_arrived');

  delete from public.emergency_contacts where rider_id = v_uid;

  update public.profiles
     set full_name = 'Deleted user',
         phone = null,
         email = null,
         avatar_url = null,
         is_suspended = true,
         suspended_at = now(),
         suspension_reason = 'account_deleted',
         deleted_at = now()
   where id = v_uid;

  update public.driver_profiles
     set status = 'suspended', is_online = false, is_available = false,
         suspended_reason = 'account_deleted',
         phone = null, full_name = 'Deleted driver', licence_number = null
   where user_id = v_uid;

  perform public.write_audit_log('account.deleted', 'profiles', v_uid::text, null, null, v_uid);
end;
$$;

-- ---------------------------------------------------------------------------
-- Maintenance jobs (called by pg_cron or the scheduler Edge Function)
-- ---------------------------------------------------------------------------
create or replace function public.expire_stale_quotes()
returns integer
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_count integer;
begin
  with d as (
    delete from public.fare_quotes
    where consumed_at is null and expires_at < now() - interval '1 day'
    returning 1
  )
  select count(*) into v_count from d;
  return v_count;
end;
$$;

create or replace function public.prune_driver_locations(p_keep_days integer default 7)
returns integer
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_count integer;
begin
  with d as (
    delete from public.driver_locations
    where recorded_at < now() - make_interval(days => p_keep_days)
    returning 1
  )
  select count(*) into v_count from d;
  return v_count;
end;
$$;

-- Expire search timeouts and broadcast offers. Called by the dispatch cron.
create or replace function public.dispatch_sweep()
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_expired integer := 0;
  v_retried integer := 0;
  r record;
begin
  with d as (
    update public.driver_assignments
       set status = 'timed_out', responded_at = now()
     where status = 'offered' and expires_at is not null and expires_at < now()
     returning 1
  )
  select count(*) into v_expired from d;

  for r in
    select id from public.bookings
    where status in ('requested', 'searching')
      and requested_at < now() - interval '5 seconds'
      and not exists (
        select 1 from public.driver_assignments da
        where da.booking_id = bookings.id and da.status = 'offered'
      )
      and not exists (
        select 1 from public.driver_assignments da
        where da.booking_id = bookings.id and da.status = 'accepted'
      )
    limit 50
  loop
    perform public.dispatch_booking(r.id);
    v_retried := v_retried + 1;
  end loop;

  return jsonb_build_object('offers_expired', v_expired, 'bookings_redispatched', v_retried);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reporting views (security_invoker keeps RLS in force)
-- ---------------------------------------------------------------------------
create or replace view public.v_booking_detail
with (security_invoker = true) as
select
  b.id, b.reference, b.status, b.payment_method, b.currency_code, b.fare_total,
  b.distance_km, b.pickup_address, b.dropoff_address,
  b.pickup_lat, b.pickup_lng, b.dropoff_lat, b.dropoff_lng,
  b.service_id, b.service_area_id, b.assigned_at, b.started_at,
  b.requested_at, b.completed_at,
  b.cancelled_at, b.dispatch_mode, b.is_shared, b.passenger_count,
  b.rider_id, rp.full_name as rider_name, rp.phone as rider_phone,
  dp.id as driver_id, dp.full_name as driver_name, dp.rating_avg as driver_rating,
  dp.phone as driver_phone, dpr.avatar_url as driver_avatar_url,
  v.make as vehicle_make, v.model as vehicle_model, v.registration as vehicle_registration,
  v.colour as vehicle_colour
from public.bookings b
left join public.profiles rp on rp.id = b.rider_id
left join lateral (
  select da.driver_id from public.driver_assignments da
  where da.booking_id = b.id and da.status in ('accepted', 'completed')
  order by da.offered_at desc limit 1
) a on true
left join public.driver_profiles dp on dp.id = a.driver_id
left join public.profiles dpr on dpr.id = dp.user_id
left join lateral (
  select * from public.vehicles vv
  where vv.driver_id = dp.id and vv.is_active
  order by vv.is_verified desc, vv.created_at desc limit 1
) v on true;

create or replace view public.v_driver_daily_earnings
with (security_invoker = true) as
select
  e.driver_id,
  e.currency_code,
  (e.earned_at at time zone 'Africa/Harare')::date as earning_date,
  count(*) as trips,
  sum(e.gross_amount) as gross_amount,
  sum(e.commission_amount) as commission_amount,
  sum(e.net_amount) as net_amount
from public.driver_earnings e
group by e.driver_id, e.currency_code, (e.earned_at at time zone 'Africa/Harare')::date;

create or replace view public.v_live_drivers
with (security_invoker = true) as
select
  dp.id, dp.user_id, dp.full_name, dp.phone, dp.status, dp.is_online, dp.is_available,
  dp.service_area_id, dp.rating_avg, dp.completed_trips,
  l.lat, l.lng, l.heading, l.speed_kph, l.recorded_at as location_at,
  v.make, v.model, v.registration
from public.driver_profiles dp
left join public.driver_latest_locations l on l.driver_id = dp.id
left join lateral (
  select * from public.vehicles vv where vv.driver_id = dp.id and vv.is_active
  order by vv.is_verified desc, vv.created_at desc limit 1
) v on true;

create or replace view public.v_admin_overview
with (security_invoker = true) as
select
  (select count(*) from public.profiles where deleted_at is null) as total_users,
  (select count(distinct rider_id) from public.bookings) as total_riders,
  (select count(*) from public.driver_profiles) as registered_drivers,
  (select count(*) from public.driver_profiles where status = 'approved') as approved_drivers,
  (select count(*) from public.driver_profiles where status = 'pending') as pending_drivers,
  (select count(*) from public.driver_profiles where is_online and status = 'approved') as online_drivers,
  (select count(*) from public.bookings where status in ('requested','searching','assigned','driver_arriving','driver_arrived','in_progress')) as active_bookings,
  (select count(*) from public.bookings where status = 'completed') as completed_bookings,
  (select count(*) from public.bookings where status = 'cancelled') as cancelled_bookings,
  (select count(*) from public.bookings where status = 'no_drivers') as failed_dispatches,
  (select coalesce(sum(fare_total), 0) from public.bookings where status = 'completed' and currency_code = 'ZAR') as completed_revenue_zar,
  (select coalesce(sum(net_amount), 0) from public.driver_earnings where currency_code = 'ZAR') as driver_net_zar;

-- ---------------------------------------------------------------------------
-- Grants: signed-in users may call the RPC surface; anon may not.
-- ---------------------------------------------------------------------------
do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as sig
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'quote_fare','create_booking','dispatch_booking','accept_booking','reject_booking',
        'driver_arrived','start_trip','complete_trip','cancel_booking','record_cash_payment',
        'create_payment_intent','confirm_digital_payment','submit_rating','set_driver_online',
        'update_driver_location','admin_upsert_pricing_rule','admin_update_setting',
        'admin_review_document','admin_set_driver_status','admin_assign_driver',
        'admin_grant_role','request_account_deletion','expire_stale_quotes',
        'prune_driver_locations','dispatch_sweep'
      )
  loop
    execute format('revoke all on function %s from public', f.sig);
    execute format('grant execute on function %s to authenticated, service_role', f.sig);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Realtime publication
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin
      alter publication supabase_realtime add table public.bookings;
    exception when duplicate_object then null; end;
    begin
      alter publication supabase_realtime add table public.booking_events;
    exception when duplicate_object then null; end;
    begin
      alter publication supabase_realtime add table public.driver_assignments;
    exception when duplicate_object then null; end;
    begin
      alter publication supabase_realtime add table public.driver_locations;
    exception when duplicate_object then null; end;
    begin
      alter publication supabase_realtime add table public.payments;
    exception when duplicate_object then null; end;
    begin
      alter publication supabase_realtime add table public.notifications;
    exception when duplicate_object then null; end;
    begin
      alter publication supabase_realtime add table public.trips;
    exception when duplicate_object then null; end;
  end if;
end $$;
