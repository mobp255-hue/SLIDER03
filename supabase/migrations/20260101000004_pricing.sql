-- =============================================================================
-- 0004: Services, pricing rules, fare quotes
-- =============================================================================

create table if not exists public.services (
  id               uuid primary key default gen_random_uuid(),
  service_area_id  uuid not null references public.service_areas(id) on delete cascade,
  code             text not null,
  name             text not null,
  description      text,
  category         public.service_category not null,
  max_passengers   smallint not null default 1 check (max_passengers between 1 and 20),
  is_shared        boolean not null default false,
  is_active        boolean not null default true,
  sort_order       smallint not null default 0,
  icon             text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (service_area_id, code)
);
create index if not exists idx_services_area_active
  on public.services (service_area_id, sort_order) where is_active;

drop trigger if exists trg_services_updated_at on public.services;
create trigger trg_services_updated_at
  before update on public.services
  for each row execute function public.set_updated_at();

-- Versioned pricing. A booking keeps the rule that produced its fare, so later
-- edits never rewrite historical money.
create table if not exists public.pricing_rules (
  id                    uuid primary key default gen_random_uuid(),
  service_id            uuid not null references public.services(id) on delete cascade,
  currency_code         char(3) not null references public.currencies(code),
  base_fare             numeric(14,2) not null default 0 check (base_fare >= 0),
  per_km_rate           numeric(14,2) not null default 0 check (per_km_rate >= 0),
  per_minute_rate       numeric(14,2) not null default 0 check (per_minute_rate >= 0),
  minimum_fare          numeric(14,2) not null default 0 check (minimum_fare >= 0),
  maximum_distance_km   numeric(8,2),
  effective_from        timestamptz not null default now(),
  effective_to          timestamptz,
  created_by            uuid references public.profiles(id),
  notes                 text,
  created_at            timestamptz not null default now(),
  check (effective_to is null or effective_to > effective_from)
);
create index if not exists idx_pricing_rules_service_effective
  on public.pricing_rules (service_id, effective_from desc);

-- ---------------------------------------------------------------------------
-- Fare quotes: server-calculated, expiring, single-use
-- ---------------------------------------------------------------------------
create table if not exists public.fare_quotes (
  id               uuid primary key default gen_random_uuid(),
  rider_id         uuid not null references public.profiles(id) on delete cascade,
  service_id       uuid not null references public.services(id),
  service_area_id  uuid not null references public.service_areas(id),
  pricing_rule_id  uuid not null references public.pricing_rules(id),
  pickup_lat       double precision not null check (pickup_lat between -90 and 90),
  pickup_lng       double precision not null check (pickup_lng between -180 and 180),
  pickup_address   text,
  dropoff_lat      double precision not null check (dropoff_lat between -90 and 90),
  dropoff_lng      double precision not null check (dropoff_lng between -180 and 180),
  dropoff_address  text,
  distance_km      numeric(8,2) not null check (distance_km >= 0),
  duration_min     numeric(8,2) not null default 0 check (duration_min >= 0),
  base_fare        numeric(14,2) not null check (base_fare >= 0),
  distance_fare    numeric(14,2) not null check (distance_fare >= 0),
  time_fare        numeric(14,2) not null check (time_fare >= 0),
  total_fare       numeric(14,2) not null check (total_fare >= 0),
  currency_code    char(3) not null references public.currencies(code),
  pricing_snapshot jsonb not null default '{}'::jsonb,
  expires_at       timestamptz not null,
  consumed_at      timestamptz,
  created_at       timestamptz not null default now()
);
create index if not exists idx_fare_quotes_rider on public.fare_quotes (rider_id, created_at desc);
create index if not exists idx_fare_quotes_open
  on public.fare_quotes (rider_id) where consumed_at is null;
