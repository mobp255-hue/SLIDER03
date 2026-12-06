-- =============================================================================
-- 0010: Trip lifecycle, cancellation, payments, earnings, ratings, presence
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Driver presence
-- ---------------------------------------------------------------------------
create or replace function public.set_driver_online(p_online boolean)
returns public.driver_profiles
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver public.driver_profiles;
begin
  select * into v_driver from public.driver_profiles
  where user_id = auth.uid() for update;
  if not found then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'no_data_found';
  end if;
  if p_online and v_driver.status <> 'approved' then
    raise exception 'DRIVER_NOT_APPROVED' using errcode = 'insufficient_privilege';
  end if;

  update public.driver_profiles
     set is_online = p_online,
         is_available = case when p_online then is_available else false end,
         last_online_at = case when p_online then now() else last_online_at end
   where id = v_driver.id
   returning * into v_driver;

  return v_driver;
end;
$$;

create or replace function public.update_driver_location(
  p_lat double precision,
  p_lng double precision,
  p_heading double precision default null,
  p_speed_kph double precision default null,
  p_accuracy_m double precision default null
)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid := public.current_driver_id();
begin
  if v_driver_id is null then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if p_lat is null or p_lng is null
     or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'INVALID_COORDINATES' using errcode = 'check_violation';
  end if;

  insert into public.driver_locations (driver_id, lat, lng, heading, speed_kph, accuracy_m, recorded_at)
  values (v_driver_id, p_lat, p_lng, p_heading, p_speed_kph, p_accuracy_m, now());
end;
$$;

-- ---------------------------------------------------------------------------
-- Trip lifecycle
-- ---------------------------------------------------------------------------
create or replace function public.driver_arrived(p_booking_id uuid)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid := public.current_driver_id();
  v_booking public.bookings;
begin
  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if not exists (
    select 1 from public.driver_assignments
    where booking_id = p_booking_id and driver_id = v_driver_id and status = 'accepted'
  ) then
    raise exception 'NOT_ASSIGNED_DRIVER' using errcode = 'insufficient_privilege';
  end if;
  if v_booking.status not in ('assigned', 'driver_arriving') then
    raise exception 'INVALID_BOOKING_STATE' using errcode = 'check_violation';
  end if;

  update public.bookings set status = 'driver_arrived' where id = p_booking_id
    returning * into v_booking;

  update public.trips set arrived_at = coalesce(arrived_at, now()) where booking_id = p_booking_id;

  insert into public.booking_events (booking_id, event_type, actor_role)
  values (p_booking_id, 'driver_arrived', 'driver');

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'driver_arrived', 'Driver has arrived',
          'Your driver is at the pickup point.', jsonb_build_object('booking_id', p_booking_id));

  return v_booking;
end;
$$;

create or replace function public.start_trip(
  p_booking_id uuid,
  p_lat double precision default null,
  p_lng double precision default null
)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid := public.current_driver_id();
  v_booking public.bookings;
begin
  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if not exists (
    select 1 from public.driver_assignments
    where booking_id = p_booking_id and driver_id = v_driver_id and status = 'accepted'
  ) then
    raise exception 'NOT_ASSIGNED_DRIVER' using errcode = 'insufficient_privilege';
  end if;
  if v_booking.status not in ('assigned', 'driver_arriving', 'driver_arrived') then
    raise exception 'INVALID_BOOKING_STATE' using errcode = 'check_violation';
  end if;

  update public.bookings
     set status = 'in_progress', started_at = coalesce(started_at, now())
   where id = p_booking_id
   returning * into v_booking;

  update public.trips
     set status = 'in_progress',
         started_at = coalesce(started_at, now()),
         start_lat = coalesce(p_lat, start_lat),
         start_lng = coalesce(p_lng, start_lng)
   where booking_id = p_booking_id;

  insert into public.booking_events (booking_id, event_type, actor_role)
  values (p_booking_id, 'trip_started', 'driver');

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'trip_started', 'Trip started',
          'You are on your way.', jsonb_build_object('booking_id', p_booking_id));

  return v_booking;
end;
$$;

-- Complete a trip, settle cash if applicable, and write the earnings ledger.
create or replace function public.complete_trip(
  p_booking_id uuid,
  p_cash_amount numeric default null,
  p_lat double precision default null,
  p_lng double precision default null
)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid := public.current_driver_id();
  v_driver public.driver_profiles;
  v_booking public.bookings;
  v_rate numeric(5,2);
  v_commission numeric(14,2);
  v_net numeric(14,2);
  v_payment public.payments;
begin
  if v_driver_id is null then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_driver from public.driver_profiles where id = v_driver_id;

  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;

  if not exists (
    select 1 from public.driver_assignments
    where booking_id = p_booking_id and driver_id = v_driver_id and status = 'accepted'
  ) then
    raise exception 'NOT_ASSIGNED_DRIVER' using errcode = 'insufficient_privilege';
  end if;

  if v_booking.status = 'completed' then
    return v_booking;
  end if;
  if v_booking.status <> 'in_progress' then
    raise exception 'INVALID_BOOKING_STATE' using errcode = 'check_violation';
  end if;

  update public.bookings
     set status = 'completed', completed_at = now()
   where id = p_booking_id
   returning * into v_booking;

  update public.trips
     set status = 'completed', completed_at = now(),
         end_lat = coalesce(p_lat, end_lat), end_lng = coalesce(p_lng, end_lng),
         distance_km = v_booking.distance_km
   where booking_id = p_booking_id;

  update public.driver_assignments
     set status = 'completed', responded_at = coalesce(responded_at, now())
   where booking_id = p_booking_id and driver_id = v_driver_id and status = 'accepted';

  update public.driver_profiles
     set is_available = true,
         completed_trips = completed_trips + 1
   where id = v_driver_id;

  -- Cash is settled at completion. Digital payments settle through the
  -- verified provider callback, so they are only recorded as pending here.
  if v_booking.payment_method = 'cash' then
    if p_cash_amount is not null and public.round_money(p_cash_amount) <> v_booking.fare_total then
      raise exception 'CASH_AMOUNT_MISMATCH'
        using errcode = 'check_violation',
              detail = format('expected %s, received %s', v_booking.fare_total, p_cash_amount);
    end if;

    insert into public.payments (
      booking_id, rider_id, driver_id, method, status, amount, currency_code,
      collected_by_driver, paid_at, verified_at, idempotency_key
    ) values (
      p_booking_id, v_booking.rider_id, v_driver_id, 'cash', 'paid',
      v_booking.fare_total, v_booking.currency_code, true, now(), now(),
      'cash:' || p_booking_id::text
    )
    on conflict (idempotency_key) do nothing;
  else
    insert into public.payments (
      booking_id, rider_id, driver_id, method, status, amount, currency_code,
      provider, idempotency_key
    ) values (
      p_booking_id, v_booking.rider_id, v_driver_id, v_booking.payment_method, 'pending',
      v_booking.fare_total, v_booking.currency_code, v_booking.payment_method::text,
      'settle:' || p_booking_id::text || ':' || v_booking.payment_method::text
    )
    on conflict (idempotency_key) do nothing;
  end if;

  -- Earnings are booked when money is actually settled. For digital payments
  -- confirm_digital_payment() writes the ledger entry instead.
  if v_booking.payment_method = 'cash' then
    v_rate := public.calculate_commission(v_booking.service_area_id, now());
    v_commission := public.round_money(v_booking.fare_total * v_rate / 100.0);
    v_net := v_booking.fare_total - v_commission;

    insert into public.driver_earnings (
      driver_id, booking_id, currency_code, gross_amount,
      commission_rate, commission_amount, net_amount, earned_at
    ) values (
      v_driver_id, p_booking_id, v_booking.currency_code, v_booking.fare_total,
      v_rate, v_commission, v_net, now()
    )
    on conflict (booking_id) do nothing;
  end if;

  insert into public.booking_events (booking_id, event_type, actor_role, payload)
  values (p_booking_id, 'trip_completed', 'driver',
          jsonb_build_object('fare_total', v_booking.fare_total,
                             'currency', v_booking.currency_code,
                             'payment_method', v_booking.payment_method));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'trip_completed', 'Trip complete',
          format('Thanks for sliding with SLIDE. Total: %s %s.', v_booking.currency_code, v_booking.fare_total),
          jsonb_build_object('booking_id', p_booking_id));

  return v_booking;
end;
$$;

-- ---------------------------------------------------------------------------
-- Cancellation
-- ---------------------------------------------------------------------------
create or replace function public.cancel_booking(p_booking_id uuid, p_reason text default null)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_driver_id uuid := public.current_driver_id();
  v_booking public.bookings;
  v_is_rider boolean;
  v_is_driver boolean;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;

  v_is_rider := v_booking.rider_id = v_uid;
  v_is_driver := v_driver_id is not null and exists (
    select 1 from public.driver_assignments
    where booking_id = p_booking_id and driver_id = v_driver_id and status = 'accepted'
  );

  if not (v_is_rider or v_is_driver or public.is_admin()) then
    raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege';
  end if;

  if v_booking.status in ('completed', 'cancelled') then
    raise exception 'INVALID_BOOKING_STATE' using errcode = 'check_violation';
  end if;

  -- Riders cannot abandon a trip once it has started.
  if v_is_rider and not public.is_admin() and v_booking.status = 'in_progress' then
    raise exception 'CANNOT_CANCEL_IN_PROGRESS' using errcode = 'check_violation';
  end if;

  update public.bookings
     set status = 'cancelled', cancelled_at = now(), cancelled_by = v_uid,
         cancellation_reason = p_reason
   where id = p_booking_id
   returning * into v_booking;

  update public.driver_assignments
     set status = 'cancelled', responded_at = coalesce(responded_at, now())
   where booking_id = p_booking_id and status in ('offered', 'accepted');

  update public.trips set status = 'cancelled' where booking_id = p_booking_id;

  update public.driver_profiles
     set is_available = true
   where id = v_driver_id;

  insert into public.booking_events (booking_id, event_type, actor_id, actor_role, payload)
  values (p_booking_id, 'booking_cancelled', v_uid,
          case when v_is_rider then 'rider' when v_is_driver then 'driver' else 'admin' end,
          jsonb_build_object('reason', p_reason));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'booking_cancelled', 'Booking cancelled',
          coalesce(p_reason, 'Your booking was cancelled.'),
          jsonb_build_object('booking_id', p_booking_id));

  return v_booking;
end;
$$;

-- ---------------------------------------------------------------------------
-- Payments
-- ---------------------------------------------------------------------------
create or replace function public.record_cash_payment(p_booking_id uuid, p_amount numeric)
returns public.payments
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid := public.current_driver_id();
  v_booking public.bookings;
  v_payment public.payments;
  v_rate numeric(5,2);
  v_commission numeric(14,2);
  v_paid_driver_id uuid;
begin
  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;

  v_paid_driver_id := coalesce(
    v_driver_id,
    (select driver_id from public.driver_assignments
      where booking_id = p_booking_id and status in ('accepted', 'completed')
      order by offered_at desc limit 1)
  );

  if v_paid_driver_id is null then
    raise exception 'NO_DRIVER_FOR_BOOKING' using errcode = 'check_violation';
  end if;

  if not (public.is_admin() or exists (
    select 1 from public.driver_assignments
    where booking_id = p_booking_id and driver_id = v_driver_id
      and status in ('accepted', 'completed')
  )) then
    raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege';
  end if;

  if v_booking.payment_method <> 'cash' then
    raise exception 'WRONG_PAYMENT_METHOD' using errcode = 'check_violation';
  end if;
  if public.round_money(p_amount) <> v_booking.fare_total then
    raise exception 'CASH_AMOUNT_MISMATCH' using errcode = 'check_violation';
  end if;

  select * into v_payment from public.payments where booking_id = p_booking_id and status = 'paid';
  if found then
    raise exception 'PAYMENT_ALREADY_SETTLED' using errcode = 'unique_violation';
  end if;

  insert into public.payments (
    booking_id, rider_id, driver_id, method, status, amount, currency_code,
    collected_by_driver, paid_at, verified_at, idempotency_key
  ) values (
    p_booking_id, v_booking.rider_id, v_paid_driver_id, 'cash', 'paid',
    v_booking.fare_total, v_booking.currency_code, true, now(), now(),
    'cash:' || p_booking_id::text
  )
  returning * into v_payment;

  v_rate := public.calculate_commission(v_booking.service_area_id, now());
  v_commission := public.round_money(v_booking.fare_total * v_rate / 100.0);

  insert into public.driver_earnings (
    driver_id, booking_id, currency_code, gross_amount,
    commission_rate, commission_amount, net_amount, earned_at
  ) values (
    v_paid_driver_id, p_booking_id, v_booking.currency_code, v_booking.fare_total,
    v_rate, v_commission, v_booking.fare_total - v_commission, now()
  )
  on conflict (booking_id) do nothing;

  insert into public.booking_events (booking_id, event_type, actor_role, payload)
  values (p_booking_id, 'cash_payment_recorded', 'driver',
          jsonb_build_object('amount', v_payment.amount, 'currency', v_payment.currency_code));

  return v_payment;
end;
$$;

-- Rider opens a digital payment intent. Provider interaction happens in an
-- Edge Function; nothing is marked paid here.
create or replace function public.create_payment_intent(
  p_booking_id uuid,
  p_method text
)
returns public.payments
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_booking public.bookings;
  v_payment public.payments;
  v_method public.payment_method := p_method::public.payment_method;
begin
  if v_method = 'cash' then
    raise exception 'USE_CASH_FLOW' using errcode = 'check_violation';
  end if;

  select * into v_booking from public.bookings where id = p_booking_id;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_booking.rider_id <> auth.uid() then
    raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege';
  end if;
  if v_booking.status in ('cancelled', 'expired') then
    raise exception 'INVALID_BOOKING_STATE' using errcode = 'check_violation';
  end if;

  insert into public.payments (
    booking_id, rider_id, driver_id, method, status, amount, currency_code,
    provider, idempotency_key
  ) values (
    p_booking_id, v_booking.rider_id,
    (select driver_id from public.driver_assignments
      where booking_id = p_booking_id and status in ('accepted','completed') limit 1),
    v_method, 'pending', v_booking.fare_total, v_booking.currency_code,
    v_method::text, 'intent:' || p_booking_id::text || ':' || v_method::text
  )
  on conflict (idempotency_key) do update
    set updated_at = now()
  returning * into v_payment;

  insert into public.payment_transactions (payment_id, provider, transaction_type, status, request_payload)
  values (v_payment.id, v_method::text, 'initiate', 'requested',
          jsonb_build_object('booking_id', p_booking_id, 'amount', v_payment.amount,
                             'currency', v_payment.currency_code));

  return v_payment;
end;
$$;

-- Verified provider callback (service role only). Never call from a client.
create or replace function public.confirm_digital_payment(
  p_payment_id uuid,
  p_provider_reference text,
  p_amount numeric,
  p_success boolean,
  p_payload jsonb default '{}'::jsonb
)
returns public.payments
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_payment public.payments;
  v_booking public.bookings;
  v_rate numeric(5,2);
  v_commission numeric(14,2);
begin
  if not (public.is_service_role() or public.is_admin()) then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_payment from public.payments where id = p_payment_id for update;
  if not found then raise exception 'PAYMENT_NOT_FOUND' using errcode = 'no_data_found'; end if;

  insert into public.payment_transactions
    (payment_id, provider, transaction_type, status, external_reference, response_payload)
  values (p_payment_id, coalesce(v_payment.provider, v_payment.method::text), 'webhook',
          case when p_success then 'verified' else 'failed' end,
          p_provider_reference, p_payload);

  if v_payment.status = 'paid' then
    return v_payment;
  end if;

  if not p_success then
    update public.payments
       set status = 'failed', failure_reason = p_payload ->> 'reason'
     where id = p_payment_id
     returning * into v_payment;
    return v_payment;
  end if;

  if public.round_money(p_amount) <> v_payment.amount then
    raise exception 'PAYMENT_AMOUNT_MISMATCH'
      using errcode = 'check_violation',
            detail = format('expected %s, received %s', v_payment.amount, p_amount);
  end if;

  update public.payments
     set status = 'paid', paid_at = now(), verified_at = now(),
         provider_reference = p_provider_reference
   where id = p_payment_id
   returning * into v_payment;

  select * into v_booking from public.bookings where id = v_payment.booking_id;

  v_rate := public.calculate_commission(v_booking.service_area_id, now());
  v_commission := public.round_money(v_payment.amount * v_rate / 100.0);

  insert into public.driver_earnings (
    driver_id, booking_id, currency_code, gross_amount,
    commission_rate, commission_amount, net_amount, earned_at
  ) values (
    v_payment.driver_id, v_payment.booking_id, v_payment.currency_code, v_payment.amount,
    v_rate, v_commission, v_payment.amount - v_commission, now()
  )
  on conflict (booking_id) do nothing;

  insert into public.booking_events (booking_id, event_type, actor_role, payload)
  values (v_payment.booking_id, 'digital_payment_confirmed', 'system',
          jsonb_build_object('amount', v_payment.amount, 'currency', v_payment.currency_code,
                             'provider', v_payment.provider, 'reference', p_provider_reference));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'payment_confirmed', 'Payment received',
          format('Payment of %s %s confirmed.', v_payment.currency_code, v_payment.amount),
          jsonb_build_object('booking_id', v_payment.booking_id));

  return v_payment;
end;
$$;

-- ---------------------------------------------------------------------------
-- Ratings
-- ---------------------------------------------------------------------------
create or replace function public.submit_rating(
  p_booking_id uuid,
  p_stars integer,
  p_comment text default null
)
returns public.ratings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_booking public.bookings;
  v_driver public.driver_profiles;
  v_rating public.ratings;
  v_avg numeric(3,2);
  v_count integer;
begin
  if p_stars < 1 or p_stars > 5 then
    raise exception 'INVALID_RATING' using errcode = 'check_violation';
  end if;

  select * into v_booking from public.bookings where id = p_booking_id;
  if not found then raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found'; end if;
  if v_booking.rider_id <> auth.uid() then
    raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege';
  end if;
  if v_booking.status <> 'completed' then
    raise exception 'TRIP_NOT_COMPLETED' using errcode = 'check_violation';
  end if;

  select * into v_driver from public.driver_profiles
  where id = (select driver_id from public.driver_assignments
              where booking_id = p_booking_id and status = 'completed' limit 1);

  if not found then
    raise exception 'DRIVER_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  insert into public.ratings (booking_id, rater_id, ratee_id, rater_role, stars, comment)
  values (p_booking_id, auth.uid(), v_driver.user_id, 'rider', p_stars, p_comment)
  on conflict (booking_id, rater_id) do update
    set stars = excluded.stars, comment = excluded.comment
  returning * into v_rating;

  select round(avg(stars)::numeric, 2), count(*) into v_avg, v_count
  from public.ratings where ratee_id = v_driver.user_id and rater_role = 'rider';

  update public.driver_profiles
     set rating_avg = coalesce(v_avg, 5.00), rating_count = v_count
   where id = v_driver.id;

  return v_rating;
end;
$$;
