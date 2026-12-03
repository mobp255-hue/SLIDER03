-- =============================================================================
-- SLIDE — Slide Anywhere
-- 0001: Extensions, enumerated types, table-independent helpers
-- =============================================================================
-- Currency-safe money is stored as NUMERIC(14,2) together with an explicit
-- ISO-4217 currency code. Monetary values are never mixed across currencies.
-- Table-dependent helpers live in 0006 so that SQL function bodies resolve.

create extension if not exists pgcrypto;

do $$ begin
  create type public.user_role as enum ('rider', 'driver', 'admin', 'super_admin');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.driver_status as enum ('pending', 'approved', 'rejected', 'suspended');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.document_type as enum (
    'national_id', 'drivers_licence', 'vehicle_registration',
    'vehicle_photo', 'profile_photo', 'insurance', 'police_clearance'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.document_status as enum ('pending', 'approved', 'rejected');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.service_category as enum ('shared', 'solo', 'distance');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.booking_status as enum (
    'requested', 'searching', 'assigned', 'driver_arriving', 'driver_arrived',
    'in_progress', 'completed', 'cancelled', 'expired', 'no_drivers'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.trip_status as enum ('pending', 'in_progress', 'completed', 'cancelled');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.assignment_status as enum (
    'offered', 'accepted', 'rejected', 'timed_out', 'cancelled', 'completed'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.dispatch_mode as enum ('auto_nearest', 'broadcast', 'manual');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.payment_method as enum ('cash', 'ecocash', 'innbucks', 'card');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.payment_status as enum (
    'pending', 'authorised', 'paid', 'failed', 'refunded', 'cancelled'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.payment_txn_type as enum (
    'initiate', 'verify', 'webhook', 'refund', 'reconcile'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.payout_status as enum ('pending', 'paid', 'withheld');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.shared_passenger_status as enum (
    'pending', 'boarded', 'dropped_off', 'cancelled', 'no_show'
  );
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- Table-independent helpers
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- Great-circle distance in kilometres.
create or replace function public.haversine_km(
  p_lat1 double precision, p_lng1 double precision,
  p_lat2 double precision, p_lng2 double precision
)
returns double precision
language sql immutable
as $$
  select 6371.0088 * 2 * asin(sqrt(
    power(sin(radians(p_lat2 - p_lat1) / 2), 2) +
    cos(radians(p_lat1)) * cos(radians(p_lat2)) *
    power(sin(radians(p_lng2 - p_lng1) / 2), 2)
  ));
$$;

-- Road distance approximation. A Directions provider can replace this later
-- without changing the pricing contract; the multiplier is a documented
-- constant rather than a hidden client-side value.
create or replace function public.road_distance_km(
  p_lat1 double precision, p_lng1 double precision,
  p_lat2 double precision, p_lng2 double precision
)
returns double precision
language sql immutable
as $$
  select round((public.haversine_km(p_lat1, p_lng1, p_lat2, p_lng2) * 1.25)::numeric, 2)::double precision;
$$;

create or replace function public.round_money(p_value numeric)
returns numeric
language sql immutable
as $$
  select round(p_value, 2);
$$;
