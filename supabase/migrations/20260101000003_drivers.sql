-- =============================================================================
-- 0003: Drivers, vehicles, documents, live locations
-- =============================================================================

create table if not exists public.driver_profiles (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null unique references public.profiles(id) on delete cascade,
  service_area_id     uuid not null references public.service_areas(id),
  status              public.driver_status not null default 'pending',
  full_name           text not null default '',
  phone               text,
  date_of_birth       date,
  licence_number      text,
  licence_expiry      date,
  is_online           boolean not null default false,
  is_available        boolean not null default true,
  rating_avg          numeric(3,2) not null default 5.00 check (rating_avg between 0 and 5),
  rating_count        integer not null default 0 check (rating_count >= 0),
  completed_trips     integer not null default 0 check (completed_trips >= 0),
  approved_at         timestamptz,
  approved_by         uuid references public.profiles(id),
  rejected_reason     text,
  suspended_reason    text,
  last_online_at      timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create index if not exists idx_driver_profiles_status on public.driver_profiles (status);
create index if not exists idx_driver_profiles_area_online
  on public.driver_profiles (service_area_id, is_online) where status = 'approved';

drop trigger if exists trg_driver_profiles_updated_at on public.driver_profiles;
create trigger trg_driver_profiles_updated_at
  before update on public.driver_profiles
  for each row execute function public.set_updated_at();

create table if not exists public.vehicles (
  id                uuid primary key default gen_random_uuid(),
  driver_id         uuid not null references public.driver_profiles(id) on delete cascade,
  make              text not null,
  model             text not null,
  year              smallint check (year between 1980 and 2100),
  colour            text not null default '',
  registration      text not null,
  seats             smallint not null default 4 check (seats between 1 and 20),
  vehicle_type      text not null default 'sedan',
  is_active         boolean not null default true,
  is_verified       boolean not null default false,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (registration)
);
create index if not exists idx_vehicles_driver on public.vehicles (driver_id);

drop trigger if exists trg_vehicles_updated_at on public.vehicles;
create trigger trg_vehicles_updated_at
  before update on public.vehicles
  for each row execute function public.set_updated_at();

create table if not exists public.driver_documents (
  id               uuid primary key default gen_random_uuid(),
  driver_id        uuid not null references public.driver_profiles(id) on delete cascade,
  doc_type         public.document_type not null,
  storage_path     text not null,
  status           public.document_status not null default 'pending',
  reviewed_by      uuid references public.profiles(id),
  reviewed_at      timestamptz,
  rejection_reason text,
  expires_at       date,
  created_at       timestamptz not null default now(),
  unique (driver_id, doc_type)
);
create index if not exists idx_driver_documents_status on public.driver_documents (status);

-- Latest GPS fixes. Old fixes are pruned by public.prune_driver_locations().
create table if not exists public.driver_locations (
  id           bigserial primary key,
  driver_id    uuid not null references public.driver_profiles(id) on delete cascade,
  lat          double precision not null check (lat between -90 and 90),
  lng          double precision not null check (lng between -180 and 180),
  heading      double precision check (heading between 0 and 360),
  speed_kph    double precision check (speed_kph >= 0),
  accuracy_m   double precision check (accuracy_m >= 0),
  recorded_at  timestamptz not null default now()
);
create index if not exists idx_driver_locations_driver_time
  on public.driver_locations (driver_id, recorded_at desc);

-- Convenience view: most recent fix per driver.
create or replace view public.driver_latest_locations as
select distinct on (driver_id) driver_id, lat, lng, heading, speed_kph, accuracy_m, recorded_at
from public.driver_locations
order by driver_id, recorded_at desc;
