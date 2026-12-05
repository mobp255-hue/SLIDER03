-- =============================================================================
-- 0002: Currencies, service areas, profiles, roles, platform settings
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Currencies and exchange rates
-- ---------------------------------------------------------------------------
create table if not exists public.currencies (
  code            char(3) primary key,
  name            text not null,
  symbol          text not null,
  decimal_places  smallint not null default 2 check (decimal_places between 0 and 4),
  is_active       boolean not null default true,
  created_at      timestamptz not null default now()
);

-- Rates are informational and only used when an administrator explicitly
-- enables conversion. Historical records always keep their original currency.
create table if not exists public.exchange_rates (
  id             uuid primary key default gen_random_uuid(),
  base_code      char(3) not null references public.currencies(code),
  quote_code     char(3) not null references public.currencies(code),
  rate           numeric(18,8) not null check (rate > 0),
  source         text not null default 'manual',
  effective_from timestamptz not null default now(),
  created_by     uuid,
  created_at     timestamptz not null default now(),
  check (base_code <> quote_code)
);
create index if not exists idx_exchange_rates_pair
  on public.exchange_rates (base_code, quote_code, effective_from desc);

-- ---------------------------------------------------------------------------
-- Service areas (one operating currency each)
-- ---------------------------------------------------------------------------
create table if not exists public.service_areas (
  id             uuid primary key default gen_random_uuid(),
  code           text not null unique,
  name           text not null,
  city           text not null,
  country_code   char(2) not null,
  currency_code  char(3) not null references public.currencies(code),
  timezone       text not null default 'Africa/Harare',
  centre_lat     double precision not null,
  centre_lng     double precision not null,
  is_active      boolean not null default true,
  launch_date    date,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  check (centre_lat between -90 and 90),
  check (centre_lng between -180 and 180)
);
create index if not exists idx_service_areas_currency on public.service_areas (currency_code);

create table if not exists public.service_zones (
  id               uuid primary key default gen_random_uuid(),
  service_area_id  uuid not null references public.service_areas(id) on delete cascade,
  code             text not null,
  name             text not null,
  centre_lat       double precision not null,
  centre_lng       double precision not null,
  radius_km        numeric(8,2) not null check (radius_km > 0),
  is_active        boolean not null default true,
  created_at       timestamptz not null default now(),
  unique (service_area_id, code)
);

-- ---------------------------------------------------------------------------
-- Platform settings (typed JSON values, administrator controlled)
-- ---------------------------------------------------------------------------
create table if not exists public.platform_settings (
  key         text primary key,
  value       jsonb not null,
  description text,
  updated_by  uuid,
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Profiles and roles
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
  id            uuid primary key references auth.users(id) on delete cascade,
  full_name     text not null default '',
  phone         text,
  email         text,
  avatar_url    text,
  locale        text not null default 'en',
  is_suspended  boolean not null default false,
  suspended_at  timestamptz,
  suspension_reason text,
  deleted_at    timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check (phone is null or phone ~ '^\+?[0-9 \-()]{6,20}$')
);
create unique index if not exists uq_profiles_phone on public.profiles (phone) where phone is not null;

create table if not exists public.user_roles (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  role       public.user_role not null,
  granted_by uuid references public.profiles(id),
  granted_at timestamptz not null default now(),
  unique (user_id, role)
);
create index if not exists idx_user_roles_user on public.user_roles (user_id);

-- Keep profiles.updated_at fresh.
drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- New-auth-user bootstrap: profile + default rider role
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_name text;
begin
  v_name := coalesce(
    new.raw_user_meta_data ->> 'full_name',
    new.raw_user_meta_data ->> 'name',
    ''
  );

  insert into public.profiles (id, full_name, phone, email, avatar_url)
  values (
    new.id,
    v_name,
    nullif(new.raw_user_meta_data ->> 'phone', ''),
    new.email,
    nullif(new.raw_user_meta_data ->> 'avatar_url', '')
  )
  on conflict (id) do nothing;

  insert into public.user_roles (user_id, role)
  values (new.id, 'rider')
  on conflict (user_id, role) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();
