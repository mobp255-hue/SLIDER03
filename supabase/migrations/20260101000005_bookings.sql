-- =============================================================================
-- 0005: Bookings, events, dispatch assignments, trips, shared passengers
-- =============================================================================

create table if not exists public.bookings (
  id                uuid primary key default gen_random_uuid(),
  reference         text not null unique,
  rider_id          uuid not null references public.profiles(id),
  service_area_id   uuid not null references public.service_areas(id),
  service_id        uuid not null references public.services(id),
  quote_id          uuid not null unique references public.fare_quotes(id),
  pricing_rule_id   uuid not null references public.pricing_rules(id),
  status            public.booking_status not null default 'requested',
  dispatch_mode     public.dispatch_mode not null default 'auto_nearest',
  payment_method    public.payment_method not null default 'cash',
  currency_code     char(3) not null references public.currencies(code),
  fare_total        numeric(14,2) not null check (fare_total >= 0),
  distance_km       numeric(8,2) not null default 0 check (distance_km >= 0),
  pickup_lat        double precision not null,
  pickup_lng        double precision not null,
  pickup_address    text,
  dropoff_lat       double precision not null,
  dropoff_lng       double precision not null,
  dropoff_address   text,
  passenger_count   smallint not null default 1 check (passenger_count between 1 and 20),
  is_shared         boolean not null default false,
  shared_trip_id    uuid,
  requested_at      timestamptz not null default now(),
  assigned_at       timestamptz,
  started_at        timestamptz,
  completed_at      timestamptz,
  cancelled_at      timestamptz,
  cancelled_by      uuid references public.profiles(id),
  cancellation_reason text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index if not exists idx_bookings_rider on public.bookings (rider_id, created_at desc);
create index if not exists idx_bookings_status on public.bookings (status);
create index if not exists idx_bookings_area_status on public.bookings (service_area_id, status);
create index if not exists idx_bookings_open
  on public.bookings (service_area_id, requested_at)
  where status in ('requested', 'searching');

drop trigger if exists trg_bookings_updated_at on public.bookings;
create trigger trg_bookings_updated_at
  before update on public.bookings
  for each row execute function public.set_updated_at();

-- Append-only event trail for a booking (audit + realtime feed).
create table if not exists public.booking_events (
  id          bigserial primary key,
  booking_id  uuid not null references public.bookings(id) on delete cascade,
  event_type  text not null,
  actor_id    uuid,
  actor_role  text,
  payload     jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now()
);
create index if not exists idx_booking_events_booking
  on public.booking_events (booking_id, created_at);

-- Dispatch offers. The partial unique index is the database-level guarantee
-- that a booking can never hold two live assignments at the same time.
create table if not exists public.driver_assignments (
  id                    uuid primary key default gen_random_uuid(),
  booking_id            uuid not null references public.bookings(id) on delete cascade,
  driver_id             uuid not null references public.driver_profiles(id),
  status                public.assignment_status not null default 'offered',
  distance_to_pickup_km numeric(8,2),
  offered_at            timestamptz not null default now(),
  responded_at          timestamptz,
  expires_at            timestamptz,
  created_at            timestamptz not null default now()
);
-- At most one accepted driver per booking. Multiple simultaneous *offers* are
-- allowed so that broadcast dispatch can ring several drivers.
create unique index if not exists uq_booking_active_assignment
  on public.driver_assignments (booking_id)
  where status = 'accepted';

-- A driver may hold only one live offer or assignment at a time.
create unique index if not exists uq_driver_active_assignment
  on public.driver_assignments (driver_id)
  where status in ('offered', 'accepted');
create index if not exists idx_assignments_driver_active
  on public.driver_assignments (driver_id, status);
create index if not exists idx_assignments_offered_expiry
  on public.driver_assignments (expires_at) where status = 'offered';

create table if not exists public.trips (
  id            uuid primary key default gen_random_uuid(),
  booking_id    uuid not null unique references public.bookings(id) on delete cascade,
  driver_id     uuid not null references public.driver_profiles(id),
  status        public.trip_status not null default 'pending',
  arrived_at    timestamptz,
  started_at    timestamptz,
  completed_at  timestamptz,
  start_lat     double precision,
  start_lng     double precision,
  end_lat       double precision,
  end_lng       double precision,
  distance_km   numeric(8,2) not null default 0,
  fare_total    numeric(14,2) not null default 0,
  currency_code char(3) not null references public.currencies(code),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_trips_driver on public.trips (driver_id, created_at desc);

drop trigger if exists trg_trips_updated_at on public.trips;
create trigger trg_trips_updated_at
  before update on public.trips
  for each row execute function public.set_updated_at();

-- Shared (CHIPI) trips: one trip carries several paid passenger bookings.
create table if not exists public.shared_trip_passengers (
  id             uuid primary key default gen_random_uuid(),
  trip_id        uuid not null references public.trips(id) on delete cascade,
  booking_id     uuid not null unique references public.bookings(id) on delete cascade,
  seat_number    smallint not null check (seat_number > 0),
  status         public.shared_passenger_status not null default 'pending',
  boarded_at     timestamptz,
  dropped_at     timestamptz,
  created_at     timestamptz not null default now(),
  unique (trip_id, seat_number)
);
create index if not exists idx_shared_passengers_trip on public.shared_trip_passengers (trip_id);

-- Enforce vehicle capacity for shared trips at the database level.
create or replace function public.check_shared_capacity()
returns trigger
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_capacity integer;
  v_count integer;
begin
  select s.max_passengers into v_capacity
  from public.bookings b
  join public.services s on s.id = b.service_id
  where b.id = new.booking_id;

  select count(*) into v_count
  from public.shared_trip_passengers
  where trip_id = new.trip_id and status <> 'cancelled';

  if v_capacity is not null and v_count >= v_capacity then
    raise exception 'SHARED_CAPACITY_EXCEEDED'
      using errcode = 'check_violation',
            detail = format('trip %s already holds %s passengers', new.trip_id, v_count);
  end if;

  return new;
end;
$$;

drop trigger if exists trg_shared_capacity on public.shared_trip_passengers;
create trigger trg_shared_capacity
  before insert on public.shared_trip_passengers
  for each row execute function public.check_shared_capacity();

-- Deferred FK: a booking can join an existing shared trip.
alter table public.bookings
  drop constraint if exists fk_bookings_shared_trip;
alter table public.bookings
  add constraint fk_bookings_shared_trip
  foreign key (shared_trip_id) references public.trips(id) on delete set null;
