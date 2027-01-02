-- Private dispatch implementation for the rider, rejection handler and scheduler.
-- Callers must already be authorized. Keep the booking lock through assignment.
CREATE OR REPLACE FUNCTION public._eligible_drivers(p_booking bookings, p_radius_km numeric, p_limit integer)
 RETURNS TABLE(driver_id uuid, distance_km numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select dp.id,
         public.road_distance_km(l.lat, l.lng, p_booking.pickup_lat, p_booking.pickup_lng) as distance_km
  from public.driver_profiles dp
  join public.driver_latest_locations l on l.driver_id = dp.id
  where dp.status = 'approved'
    and dp.user_id <> p_booking.rider_id
    and exists (select 1 from public.profiles p where p.id=dp.user_id and not p.is_suspended and p.deleted_at is null)
    and dp.is_online
    and dp.is_available
    and dp.service_area_id = p_booking.service_area_id
    and l.recorded_at > now() - interval '5 minutes'
    and public.road_distance_km(l.lat, l.lng, p_booking.pickup_lat, p_booking.pickup_lng) <= p_radius_km
    and exists (
      select 1 from public.vehicles v
      where v.driver_id = dp.id and v.is_active and v.is_verified and v.seats >= p_booking.passenger_count
    )
    and not exists (
      select 1 from public.driver_assignments da
      where da.driver_id = dp.id and da.status in ('offered', 'accepted')
    )
    and not exists (
      select 1 from public.driver_assignments dx
      where dx.booking_id = p_booking.id
        and dx.driver_id = dp.id
        and dx.status in ('rejected', 'timed_out', 'cancelled')
    )
  order by distance_km asc
  limit p_limit;
$function$;
CREATE OR REPLACE FUNCTION public._dispatch_locked(p_booking_id uuid)
 RETURNS bookings
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_booking public.bookings;
  v_mode public.dispatch_mode;
  v_radius numeric;
  v_timeout integer;
  v_offer_count integer;
  v_driver record;
  v_offered integer := 0;
begin
  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found';
  end if;


  if v_booking.status not in ('requested', 'searching') then
    return v_booking;
  end if;

  update public.driver_assignments
     set status = 'timed_out', responded_at = now()
   where booking_id = p_booking_id
     and status = 'offered'
     and expires_at is not null
     and expires_at < now();

  v_mode := v_booking.dispatch_mode;
  if v_mode = 'manual' or exists (
    select 1 from public.driver_assignments where booking_id=p_booking_id
    and status in ('offered','accepted')
  ) then
    return v_booking;
  end if;

  v_radius := coalesce((public.setting('dispatch_radius_km', '10'::jsonb) #>> '{}')::numeric, 10);

  -- FAR / distance-category rides may require a driver farther away. Local rides
  -- retain their original radius and all eligibility checks stay unchanged.
  if exists (select 1 from public.services s
             where s.id = v_booking.service_id and s.category = 'distance') then
    v_radius := greatest(v_radius,
      coalesce((public.setting('dispatch_far_radius_km', '60'::jsonb) #>> '{}')::numeric, 60));
  end if;
  v_timeout := coalesce((public.setting('dispatch_accept_timeout_seconds', '30'::jsonb) #>> '{}')::integer, 30);
  v_offer_count := case when v_mode = 'broadcast' then
    least(25,greatest(1,(public.setting('dispatch_max_offers','5'::jsonb) #>> '{}')::integer)) else 1 end;

  for v_driver in
    select * from public._eligible_drivers(v_booking, v_radius, v_offer_count)
  loop
    insert into public.driver_assignments
      (booking_id, driver_id, status, distance_to_pickup_km, offered_at, expires_at)
    values
      (p_booking_id, v_driver.driver_id, 'offered', v_driver.distance_km, now(),
       now() + make_interval(secs => v_timeout))
    on conflict do nothing;
    if not found then continue; end if;
    v_offered := v_offered + 1;
  end loop;

  if v_offered = 0 then
    update public.bookings
       set status = 'no_drivers'
     where id = p_booking_id
     returning * into v_booking;

    insert into public.booking_events (booking_id, event_type, actor_role, payload)
    values (p_booking_id, 'no_drivers_available', 'system',
            jsonb_build_object('mode', v_mode, 'radius_km', v_radius));
  else
    update public.bookings set status = 'searching' where id = p_booking_id
      returning * into v_booking;

    insert into public.booking_events (booking_id, event_type, actor_role, payload)
    values (p_booking_id, 'driver_offers_sent', 'system',
            jsonb_build_object('mode', v_mode, 'offers', v_offered, 'timeout_seconds', v_timeout));
  end if;

  return v_booking;
end;
$function$;
revoke all on function public._dispatch_locked(uuid) from public,anon,authenticated,service_role;

create or replace function public.dispatch_booking(p_booking_id uuid)
returns public.bookings language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if not (public.is_admin() or public.is_service_role() or exists (
    select 1 from public.bookings where id=p_booking_id and rider_id=auth.uid()
  )) then raise exception 'NOT_AUTHORISED' using errcode='42501'; end if;
  return public._dispatch_locked(p_booking_id);
end;
$$;

CREATE OR REPLACE FUNCTION public.accept_booking(p_booking_id uuid)
 RETURNS bookings
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_driver_id uuid := public.current_driver_id();
  v_driver public.driver_profiles;
  v_booking public.bookings;
  v_assignment public.driver_assignments;

begin
  if v_driver_id is null then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_driver from public.driver_profiles where id = v_driver_id;
  if v_driver.status <> 'approved' then
    raise exception 'DRIVER_NOT_APPROVED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  if v_booking.status not in ('requested', 'searching') then
    raise exception 'BOOKING_ALREADY_ASSIGNED' using errcode = 'unique_violation';
  end if;

  if v_booking.service_area_id <> v_driver.service_area_id then
    raise exception 'DRIVER_OUTSIDE_SERVICE_AREA' using errcode = 'check_violation';
  end if;

  select * into v_assignment
  from public.driver_assignments
  where booking_id = p_booking_id and driver_id = v_driver_id
    and status = 'offered'
  order by offered_at desc
  limit 1;

  if not found then
    raise exception 'NO_OFFER_FOR_DRIVER' using errcode = 'insufficient_privilege';
  end if;

  update public.driver_assignments
       set status = 'accepted', responded_at = now()
     where id = v_assignment.id and status='offered'
     and expires_at > clock_timestamp()
     returning * into v_assignment;
  if not found then
    raise exception 'DRIVER_OFFER_EXPIRED' using errcode='23514';
  end if;


  update public.driver_assignments
     set status = 'cancelled', responded_at = now()
   where booking_id = p_booking_id
     and id <> v_assignment.id
     and status = 'offered';

  update public.bookings
     set status = 'assigned', assigned_at = now()
   where id = p_booking_id
   returning * into v_booking;

  insert into public.trips (booking_id, driver_id, status, fare_total, currency_code)
  values (p_booking_id, v_driver_id, 'pending', v_booking.fare_total, v_booking.currency_code)
  on conflict (booking_id) do nothing;

  update public.driver_profiles set is_available = false where id = v_driver_id;

  insert into public.booking_events (booking_id, event_type, actor_id, actor_role, payload)
  values (p_booking_id, 'driver_assigned', v_driver.user_id, 'driver',
          jsonb_build_object('driver_id', v_driver_id,
                             'distance_to_pickup_km', v_assignment.distance_to_pickup_km));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'driver_assigned', 'Driver on the way',
          format('%s has accepted your ride.', v_driver.full_name),
          jsonb_build_object('booking_id', v_booking.id, 'driver_id', v_driver_id));

  return v_booking;
exception
  when unique_violation then
    raise exception 'BOOKING_ALREADY_ASSIGNED' using errcode = 'unique_violation';
end;
$function$;
CREATE OR REPLACE FUNCTION public.reject_booking(p_booking_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS bookings
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  return public._dispatch_locked(p_booking_id);
end;
$function$;
CREATE OR REPLACE FUNCTION public.claim_slide_push_jobs(p_limit integer DEFAULT 25)
 RETURNS TABLE(id uuid, notification_id uuid, user_id uuid, notification_type text, title text, body text, data jsonb, attempt_count integer, device_tokens text[])
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    UPDATE public.push_notification_jobs AS j
       SET status = 'failed',
           locked_at = NULL,
           last_error = 'Worker lease expired after final attempt',
           updated_at = now()
     WHERE j.status = 'processing'
       AND j.locked_at < now() - interval '2 minutes'
       AND j.attempt_count >= 8;

    RETURN QUERY
    WITH picked AS (
        SELECT j.id
        FROM public.push_notification_jobs AS j
        JOIN public.notifications entry ON entry.id=j.notification_id
        WHERE (
            (j.status IN ('pending','failed')
             AND j.attempt_count < 8
             AND j.next_attempt_at <= now())
            OR
            (j.status = 'processing'
             AND j.attempt_count < 8
             AND j.locked_at < now() - interval '2 minutes')
        )
        ORDER BY (entry.type='driver_offer') DESC, j.created_at
        FOR UPDATE OF j SKIP LOCKED
        LIMIT LEAST(GREATEST(COALESCE(p_limit,25),1),25)
    ),
    claimed AS (
        UPDATE public.push_notification_jobs AS j
           SET status = 'processing',
               locked_at = now(),
               attempt_count = j.attempt_count + 1,
               updated_at = now()
          FROM picked AS p
         WHERE j.id = p.id
        RETURNING j.id, j.notification_id, j.user_id, j.attempt_count
    )
    SELECT
        c.id,
        n.id,
        n.user_id,
        n.type,
        n.title,
        n.body,
        n.data,
        c.attempt_count,
        COALESCE(
            array_agg(t.token) FILTER (WHERE t.token IS NOT NULL),
            ARRAY[]::text[]
        )
    FROM claimed AS c
    JOIN public.notifications AS n
      ON n.id = c.notification_id
    LEFT JOIN public.user_device_tokens AS t
      ON t.user_id = c.user_id
    GROUP BY
        c.id, n.id, n.user_id, n.type,
        n.title, n.body, n.data, c.attempt_count
    ORDER BY (n.type='driver_offer') DESC, n.created_at;
END;
$function$;

-- Only manual selection calls for asking the rider to choose again.
create or replace function public.notify_rider_driver_rejection()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if old.status='offered' and new.status='rejected' then
    insert into public.notifications(user_id,type,title,body,data)
    select rider_id,'driver_declined','Driver declined your request',
      'Please choose another available driver.',
      jsonb_build_object('booking_id',id,'reference',reference)
    from public.bookings where id=new.booking_id and dispatch_mode='manual';
  end if;
  return new;
end;
$$;

-- Called just before each FCM send, including retries. Job must still be leased.
create or replace function public.slide_offer_deadline(p_job_id uuid)
returns timestamptz language sql security definer set search_path=public,pg_temp as $$
  select a.expires_at
  from public.push_notification_jobs j
  join public.notifications n on n.id=j.notification_id and n.user_id=j.user_id
  join public.driver_assignments a on a.id=(n.data->>'assignment_id')::uuid
  join public.bookings b on b.id=a.booking_id
  join public.driver_profiles d on d.id=a.driver_id and d.user_id=j.user_id
  join public.driver_latest_locations l on l.driver_id=d.id
  where j.id=p_job_id and j.status='processing' and n.type='driver_offer'
    and b.id::text=n.data->>'booking_id' and b.status in ('requested','searching')
    and a.status='offered' and a.expires_at>clock_timestamp()
    and d.is_online and d.is_available and d.status='approved'
    and l.recorded_at>clock_timestamp()-interval '5 minutes'
    and exists(select 1 from public.profiles p where p.id=d.user_id and not p.is_suspended and p.deleted_at is null)
    and exists(select 1 from public.vehicles v where v.driver_id=d.id and v.is_verified and v.is_active and v.seats>=b.passenger_count)
$$;
revoke all on function public.slide_offer_deadline(uuid) from public,anon,authenticated;
grant execute on function public.slide_offer_deadline(uuid) to service_role;

-- One asynchronous wake-up per transaction, after commit. No driver data leaves
-- the database. Keep the existing minute job as fallback if pg_net is unavailable.
create or replace function public.wake_slide_offer_worker()
returns trigger language plpgsql security definer set search_path=pg_catalog,pg_temp as $$
declare token text;
begin
  if current_setting('slide.offer_wakeup',true)='queued'
     or to_regnamespace('net') is null or to_regnamespace('vault') is null then
    return new;
  end if;
  select decrypted_secret into token from vault.decrypted_secrets
    where name='slide_github_actions_token';
  if nullif(token,'') is null then return new; end if;
  perform net.http_post(
    url:='https://api.github.com/repos/mobp255-hue/SLIDER03/actions/workflows/slide-push-worker.yml/dispatches',
    headers:=jsonb_build_object('Authorization','Bearer '||token,
      'Accept','application/vnd.github+json','Content-Type','application/json',
      'X-GitHub-Api-Version','2022-11-28'),
    body:='{"ref":"build/slide-platform"}'::jsonb, timeout_milliseconds:=10000);
  perform set_config('slide.offer_wakeup','queued',true);
  return new;
exception when others then
  raise warning 'SLIDE wake-up unavailable (%), retaining scheduled fallback', SQLSTATE;
  return new;
end;
$$;
revoke all on function public.wake_slide_offer_worker() from public,anon,authenticated,service_role;
create trigger trg_wake_slide_worker after insert on public.notifications
for each row when (new.type='driver_offer') execute function public.wake_slide_offer_worker();

-- Do not send an old booking back to drivers after a scheduler outage.
create or replace function public.dispatch_sweep()
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare b record; expired int:=0; closed int:=0; retried int:=0; n int;
begin
  update public.driver_profiles d set is_online=false,is_available=false
    where d.is_online and coalesce(d.last_online_at,d.created_at) <= now()-interval '5 minutes'
    and not exists(select 1 from public.driver_latest_locations l
      where l.driver_id=d.id and l.recorded_at>now()-interval '5 minutes')
    and not exists(select 1 from public.driver_assignments a where a.driver_id=d.id and a.status='accepted');
  for b in select id,requested_at,dispatch_mode from public.bookings x
    where status in ('requested','searching') and requested_at<now()-interval '5 seconds'
    and (dispatch_mode<>'manual' or requested_at<=now()-interval '5 minutes'
      or exists(select 1 from public.driver_assignments a where a.booking_id=x.id
        and a.status='offered' and a.expires_at<=now()))
    order by requested_at for update skip locked limit 100
  loop
    update public.driver_assignments set status='timed_out',responded_at=now()
      where booking_id=b.id and status='offered' and expires_at<=now();
    get diagnostics n=row_count;
    expired:=expired+n;
    if exists(select 1 from public.driver_assignments where booking_id=b.id and status in ('accepted','offered')) then
      continue;
    end if;
    if b.requested_at<=now()-interval '5 minutes' then
      update public.bookings set status='no_drivers' where id=b.id;
      insert into public.booking_events(booking_id,event_type,actor_role,payload)
        values(b.id,'no_drivers_available','system','{"reason":"search_timeout"}');
      closed:=closed+1;
    elsif b.dispatch_mode<>'manual' then
      perform public._dispatch_locked(b.id);
      retried:=retried+1;
    end if;
  end loop;
  return jsonb_build_object('offers_expired',expired,'bookings_redispatched',retried,'closed',closed);
end;
$$;
revoke all on function public.dispatch_sweep() from public,anon,authenticated;
grant execute on function public.dispatch_sweep() to service_role;
do $$
begin
  if to_regnamespace('cron') is not null then
    perform cron.schedule('slide-dispatch-sweep','15 seconds','select public.dispatch_sweep()');
  end if;
end;
$$;

-- Losing offers are cancelled at the same instant as the win. Never display a
-- losing driver's vehicle or contact details on the rider's trip.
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
  order by (da.status in ('accepted','completed')) desc, da.offered_at desc limit 1
) a on true
left join public.driver_profiles dp on dp.id = a.driver_id
left join public.profiles dpr on dpr.id = dp.user_id
left join lateral (
  select * from public.vehicles vv
  where vv.driver_id = dp.id and vv.is_active
  order by vv.is_verified desc, vv.created_at desc limit 1
) v on true;
