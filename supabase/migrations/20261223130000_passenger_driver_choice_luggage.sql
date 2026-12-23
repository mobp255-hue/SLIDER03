-- Passenger-selected driver offers, consent-based live-location matching and luggage details.
-- This migration is intentionally committed to the feature branch only; it is not
-- applied to the live Supabase project by this change.

alter table public.bookings
  add column if not exists luggage_required boolean not null default false,
  add column if not exists luggage_pieces smallint not null default 0,
  add column if not exists luggage_weight_kg numeric(7,2);

alter table public.bookings
  drop constraint if exists bookings_luggage_details_check;
alter table public.bookings
  add constraint bookings_luggage_details_check check (
    (not luggage_required and luggage_pieces = 0 and luggage_weight_kg is null)
    or
    (luggage_required and luggage_pieces between 1 and 20
      and luggage_weight_kg is not null and luggage_weight_kg > 0)
  );

-- Replace the original three-argument RPC with an extended signature. Keeping
-- one function avoids ambiguous PostgREST overload resolution.
drop function if exists public.create_booking(uuid, text, integer);

create or replace function public.create_booking(
  p_quote_id uuid,
  p_payment_method text default 'cash',
  p_passenger_count integer default 1,
  p_driver_choice boolean default false,
  p_luggage_required boolean default false,
  p_luggage_pieces integer default 0,
  p_luggage_weight_kg numeric default null
)
returns public.bookings
language plpgsql security definer set search_path = public, extensions, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_quote public.fare_quotes;
  v_service public.services;
  v_mode public.dispatch_mode;
  v_booking public.bookings;
  v_ref text;
  v_attempt integer := 0;
  v_method public.payment_method;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_quote from public.fare_quotes where id = p_quote_id for update;
  if not found then raise exception 'QUOTE_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_quote.rider_id <> v_uid then raise exception 'QUOTE_NOT_OWNED' using errcode = 'insufficient_privilege'; end if;
  if v_quote.consumed_at is not null then raise exception 'QUOTE_ALREADY_USED' using errcode = 'unique_violation'; end if;
  if v_quote.expires_at < now() then raise exception 'QUOTE_EXPIRED' using errcode = 'check_violation'; end if;

  select * into v_service from public.services where id = v_quote.service_id;
  if p_passenger_count < 1 or p_passenger_count > v_service.max_passengers then
    raise exception 'INVALID_PASSENGER_COUNT' using errcode = 'check_violation';
  end if;

  if p_luggage_required then
    if p_luggage_pieces < 1 or p_luggage_pieces > 20
       or p_luggage_weight_kg is null or p_luggage_weight_kg <= 0 then
      raise exception 'INVALID_LUGGAGE_DETAILS' using errcode = 'check_violation';
    end if;
  elsif p_luggage_pieces <> 0 or p_luggage_weight_kg is not null then
    raise exception 'LUGGAGE_DETAILS_WITHOUT_LUGGAGE' using errcode = 'check_violation';
  end if;

  v_method := p_payment_method::public.payment_method;
  v_mode := case when p_driver_choice then 'manual'::public.dispatch_mode
    else coalesce((public.setting('dispatch_mode', '"auto_nearest"'::jsonb) #>> '{}')::public.dispatch_mode, 'auto_nearest') end;

  loop
    v_attempt := v_attempt + 1;
    v_ref := 'SLD-' || upper(substr(encode(gen_random_bytes(5), 'hex'), 1, 8));
    begin
      insert into public.bookings (
        reference, rider_id, service_area_id, service_id, quote_id, pricing_rule_id,
        status, dispatch_mode, payment_method, currency_code, fare_total, distance_km,
        pickup_lat, pickup_lng, pickup_address, dropoff_lat, dropoff_lng, dropoff_address,
        passenger_count, is_shared, requested_at, luggage_required, luggage_pieces, luggage_weight_kg
      ) values (
        v_ref, v_uid, v_quote.service_area_id, v_quote.service_id, v_quote.id, v_quote.pricing_rule_id,
        case when p_driver_choice then 'searching'::public.booking_status else 'requested'::public.booking_status end,
        v_mode, v_method, v_quote.currency_code, v_quote.total_fare, v_quote.distance_km,
        v_quote.pickup_lat, v_quote.pickup_lng, v_quote.pickup_address,
        v_quote.dropoff_lat, v_quote.dropoff_lng, v_quote.dropoff_address,
        p_passenger_count, v_service.is_shared, now(),
        p_luggage_required, case when p_luggage_required then p_luggage_pieces else 0 end,
        case when p_luggage_required then p_luggage_weight_kg else null end
      ) returning * into v_booking;
      exit;
    exception when unique_violation then
      if v_attempt >= 5 then raise; end if;
    end;
  end loop;

  update public.fare_quotes set consumed_at = now() where id = p_quote_id;
  insert into public.booking_events (booking_id, event_type, actor_id, actor_role, payload)
  values (v_booking.id, 'booking_created', v_uid, 'rider',
    jsonb_build_object('fare_total', v_booking.fare_total, 'currency', v_booking.currency_code,
      'payment_method', v_method, 'driver_choice', p_driver_choice,
      'luggage_required', p_luggage_required, 'luggage_pieces', v_booking.luggage_pieces,
      'luggage_weight_kg', v_booking.luggage_weight_kg));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_uid, 'booking_created', 'Booking confirmed',
    format('Your %s ride is confirmed for %s %s.', v_service.name, v_booking.currency_code, v_booking.fare_total),
    jsonb_build_object('booking_id', v_booking.id, 'reference', v_booking.reference));

  if not p_driver_choice then
    v_booking := public.dispatch_booking(v_booking.id);
  end if;
  return v_booking;
end;
$$;

create or replace function public.available_drivers_for_booking(p_booking_id uuid)
returns table (
  driver_id uuid,
  driver_name text,
  rating_avg numeric,
  rating_count integer,
  completed_trips integer,
  vehicle_make text,
  vehicle_model text,
  vehicle_colour text,
  vehicle_registration text,
  vehicle_seats integer,
  distance_km numeric,
  eta_minutes integer
)
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_booking public.bookings;
  v_radius numeric;
begin
  select * into v_booking from public.bookings where id = p_booking_id;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_booking.rider_id <> auth.uid() then raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege'; end if;
  if v_booking.dispatch_mode <> 'manual' or v_booking.status not in ('searching','requested') then
    return;
  end if;

  update public.driver_assignments set status = 'timed_out', responded_at = now()
   where status = 'offered' and expires_at is not null and expires_at <= now();

  v_radius := coalesce((public.setting('dispatch_radius_km', '5'::jsonb) #>> '{}')::numeric, 5);

  return query
  select dp.id, coalesce(nullif(dp.full_name,''),'SLIDE driver'),
    dp.rating_avg, dp.rating_count, dp.completed_trips,
    v.make, v.model, v.colour, v.registration, v.seats::integer,
    round(public.road_distance_km(loc.lat,loc.lng,v_booking.pickup_lat,v_booking.pickup_lng)::numeric,2),
    greatest(1,ceil((public.road_distance_km(loc.lat,loc.lng,v_booking.pickup_lat,v_booking.pickup_lng) / 25.0) * 60)::integer)
  from public.driver_profiles dp
  join public.driver_latest_locations loc on loc.driver_id = dp.id
  join lateral (
    select vv.* from public.vehicles vv
    where vv.driver_id = dp.id and vv.is_active and vv.is_verified
      and vv.seats >= v_booking.passenger_count
    order by vv.created_at desc limit 1
  ) v on true
  where dp.status = 'approved' and dp.is_online and dp.is_available
    and dp.service_area_id = v_booking.service_area_id
    and loc.recorded_at > now() - interval '5 minutes'
    and public.road_distance_km(loc.lat,loc.lng,v_booking.pickup_lat,v_booking.pickup_lng) <= v_radius
    and not exists (select 1 from public.driver_assignments da
      where da.driver_id = dp.id and da.status in ('offered','accepted'))
    and not exists (select 1 from public.driver_assignments dx
      where dx.booking_id = p_booking_id and dx.driver_id = dp.id
        and dx.status in ('rejected','timed_out','cancelled'))
  order by public.road_distance_km(loc.lat,loc.lng,v_booking.pickup_lat,v_booking.pickup_lng), dp.rating_avg desc;
end;
$$;

create or replace function public.select_driver_for_booking(p_booking_id uuid, p_driver_id uuid)
returns public.driver_assignments
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_booking public.bookings;
  v_driver public.driver_profiles;
  v_assignment public.driver_assignments;
  v_distance numeric;
  v_radius numeric;
begin
  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_booking.rider_id <> auth.uid() then raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege'; end if;
  if v_booking.dispatch_mode <> 'manual' or v_booking.status not in ('requested','searching') then
    raise exception 'BOOKING_NOT_SELECTABLE' using errcode = 'check_violation';
  end if;

  update public.driver_assignments set status='timed_out', responded_at=now()
    where status='offered' and expires_at is not null and expires_at <= now();

  select * into v_driver from public.driver_profiles where id=p_driver_id for update;
  if not found or v_driver.status <> 'approved' or not v_driver.is_online or not v_driver.is_available
     or v_driver.service_area_id <> v_booking.service_area_id then
    raise exception 'DRIVER_NOT_AVAILABLE' using errcode = 'check_violation';
  end if;

  select public.road_distance_km(loc.lat,loc.lng,v_booking.pickup_lat,v_booking.pickup_lng)
    into v_distance
  from public.driver_latest_locations loc
  where loc.driver_id=p_driver_id and loc.recorded_at > now() - interval '5 minutes';

  v_radius := coalesce((public.setting('dispatch_radius_km', '5'::jsonb) #>> '{}')::numeric, 5);
  if v_distance is null or v_distance > v_radius then
    raise exception 'DRIVER_LOCATION_STALE_OR_TOO_FAR' using errcode = 'check_violation';
  end if;

  if not exists (select 1 from public.vehicles vv where vv.driver_id=p_driver_id
    and vv.is_active and vv.is_verified and vv.seats >= v_booking.passenger_count) then
    raise exception 'DRIVER_VEHICLE_CAPACITY_UNAVAILABLE' using errcode = 'check_violation';
  end if;

  if exists (select 1 from public.driver_assignments da where da.driver_id=p_driver_id and da.status in ('offered','accepted')) then
    raise exception 'DRIVER_ALREADY_RESERVED' using errcode = 'unique_violation';
  end if;
  if exists (select 1 from public.driver_assignments da where da.booking_id=p_booking_id and da.status='offered' and (da.expires_at is null or da.expires_at > now())) then
    raise exception 'DRIVER_RESPONSE_PENDING' using errcode = 'unique_violation';
  end if;
  if exists (select 1 from public.driver_assignments da where da.booking_id=p_booking_id and da.status='accepted') then
    raise exception 'BOOKING_ALREADY_ASSIGNED' using errcode = 'unique_violation';
  end if;

  insert into public.driver_assignments(booking_id,driver_id,status,distance_to_pickup_km,offered_at,expires_at)
  values(p_booking_id,p_driver_id,'offered',v_distance,now(),now()+interval '60 seconds')
  returning * into v_assignment;

  update public.bookings set status='searching' where id=p_booking_id;
  insert into public.booking_events(booking_id,event_type,actor_id,actor_role,payload)
  values(p_booking_id,'driver_selected',auth.uid(),'rider',
    jsonb_build_object('driver_id',p_driver_id,'distance_to_pickup_km',v_distance,'offer_expires_at',v_assignment.expires_at));


  return v_assignment;
exception when unique_violation then
  raise exception 'DRIVER_ALREADY_RESERVED_OR_BOOKING_ASSIGNED' using errcode = 'unique_violation';
end;
$$;


-- Extend the booking detail view at the end so existing consumers retain the
-- same column order while rider/driver history can display luggage.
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
  v.colour as vehicle_colour,
  b.luggage_required, b.luggage_pieces, b.luggage_weight_kg
from public.bookings b
left join public.profiles rp on rp.id = b.rider_id
left join lateral (
  select da.driver_id from public.driver_assignments da
  where da.booking_id = b.id and da.status in ('accepted', 'completed', 'cancelled')
  order by da.offered_at desc limit 1
) a on true
left join public.driver_profiles dp on dp.id = a.driver_id
left join public.profiles dpr on dpr.id = dp.user_id
left join lateral (
  select * from public.vehicles vv
  where vv.driver_id = dp.id and vv.is_active
  order by vv.is_verified desc, vv.created_at desc limit 1
) v on true;

-- A driver can only accept an unexpired offer while still online, available,
-- approved and reporting a recent GPS fix. The existing accept_booking RPC
-- remains the only code path that assigns a trip.
create or replace function public.guard_driver_offer_acceptance()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if old.status='offered' and new.status='accepted' then
    if old.expires_at is not null and old.expires_at <= now() then
      raise exception 'DRIVER_OFFER_EXPIRED' using errcode = 'check_violation';
    end if;
    if not exists (
      select 1 from public.driver_profiles dp
      join public.driver_latest_locations loc on loc.driver_id=dp.id
      where dp.id=new.driver_id and dp.status='approved'
        and dp.is_online and dp.is_available
        and loc.recorded_at > now() - interval '5 minutes'
    ) then
      raise exception 'DRIVER_NOT_ONLINE_OR_LOCATION_STALE' using errcode = 'check_violation';
    end if;
    if not exists (
      select 1
      from public.driver_assignments da
      join public.bookings b on b.id=da.booking_id
      join public.vehicles v on v.driver_id=new.driver_id
      where da.id=new.id
        and v.is_active and v.is_verified
        and v.seats >= b.passenger_count
    ) then
      raise exception 'DRIVER_VEHICLE_CAPACITY_UNAVAILABLE' using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_driver_offer_acceptance on public.driver_assignments;
create trigger trg_guard_driver_offer_acceptance
before update of status on public.driver_assignments
for each row execute function public.guard_driver_offer_acceptance();

-- Notify the rider when the chosen driver declines; the rider's selection
-- screen then refreshes and permits another eligible driver to be selected.
create or replace function public.notify_rider_driver_rejection()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_rider_id uuid; v_reference text;
begin
  if old.status='offered' and new.status='rejected' then
    select rider_id, reference into v_rider_id, v_reference
      from public.bookings where id=new.booking_id;
    if v_rider_id is not null then
      insert into public.notifications(user_id,type,title,body,data)
      values(v_rider_id,'driver_declined','Driver declined your request',
        'Please choose another available driver.',
        jsonb_build_object('booking_id',new.booking_id,'reference',v_reference));
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_notify_rider_driver_rejection on public.driver_assignments;
create trigger trg_notify_rider_driver_rejection
after update of status on public.driver_assignments
for each row execute function public.notify_rider_driver_rejection();


create or replace function public.pending_driver_offer_for_booking(p_booking_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $func$
declare v_booking public.bookings; v_result jsonb;
begin
  select * into v_booking from public.bookings where id=p_booking_id;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_booking.rider_id <> auth.uid() then raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege'; end if;

  select jsonb_build_object(
    'driver_name', coalesce(nullif(dp.full_name,''),'SLIDE driver'),
    'vehicle_label', trim(v.make || ' ' || v.model),
    'vehicle_colour', v.colour,
    'vehicle_registration', v.registration,
    'expires_at', da.expires_at
  ) into v_result
  from public.driver_assignments da
  join public.driver_profiles dp on dp.id=da.driver_id
  left join lateral (
    select vv.* from public.vehicles vv where vv.driver_id=dp.id and vv.is_active and vv.is_verified
    order by vv.created_at desc limit 1
  ) v on true
  where da.booking_id=p_booking_id and da.status='offered'
    and (da.expires_at is null or da.expires_at > now())
  order by da.offered_at desc limit 1;
  return v_result;
end;
$func$;

revoke all on function public.pending_driver_offer_for_booking(uuid) from public, anon;
grant execute on function public.pending_driver_offer_for_booking(uuid) to authenticated;


-- A passenger-selected driver rejection must not call dispatch_booking(): that
-- RPC intentionally authorizes only the rider/admin/service role. Manual mode
-- returns to the rider's selection screen and waits for their next choice.
create or replace function public.reject_booking(p_booking_id uuid, p_reason text default null)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $reject$
declare
  v_driver_id uuid := public.current_driver_id();
  v_booking public.bookings;
  v_changed integer;
begin
  if v_driver_id is null then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_booking from public.bookings where id=p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;

  update public.driver_assignments
     set status='rejected', responded_at=now()
   where booking_id=p_booking_id and driver_id=v_driver_id and status='offered';
  get diagnostics v_changed = row_count;
  if v_changed = 0 then
    raise exception 'NO_OFFER_FOR_DRIVER' using errcode = 'insufficient_privilege';
  end if;

  insert into public.booking_events(booking_id,event_type,actor_role,payload)
  values(p_booking_id,'driver_rejected','driver',
    jsonb_build_object('driver_id',v_driver_id,'reason',p_reason));

  if v_booking.dispatch_mode = 'manual' then
    return v_booking;
  end if;
  return public.dispatch_booking(p_booking_id);
end;
$reject$;

revoke all on function public.reject_booking(uuid,text) from public, anon;
grant execute on function public.reject_booking(uuid,text) to authenticated;

revoke all on function public.available_drivers_for_booking(uuid) from public, anon;
revoke all on function public.select_driver_for_booking(uuid,uuid) from public, anon;
revoke all on function public.create_booking(uuid,text,integer,boolean,boolean,integer,numeric) from public, anon;
grant execute on function public.available_drivers_for_booking(uuid) to authenticated;
grant execute on function public.select_driver_for_booking(uuid,uuid) to authenticated;
grant execute on function public.create_booking(uuid,text,integer,boolean,boolean,integer,numeric) to authenticated;
