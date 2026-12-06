-- Per-user server-side throttles for fare quote and booking creation.
-- The table is intentionally inaccessible to API roles; trigger functions own writes.
create table if not exists public.api_rate_limit_events (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  action text not null check (action in ('fare_quote', 'booking_create')),
  created_at timestamptz not null default now()
);
create index if not exists idx_api_rate_limit_events_window
  on public.api_rate_limit_events (user_id, action, created_at desc);

alter table public.api_rate_limit_events enable row level security;
revoke all on public.api_rate_limit_events from public, anon, authenticated;

create or replace function public.enforce_api_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_action text := tg_argv[0];
  v_limit integer := tg_argv[1]::integer;
  v_window interval := tg_argv[2]::interval;
  v_count integer;
begin
  if new.rider_id is null then
    raise exception 'AUTH_REQUIRED' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(new.rider_id::text), hashtext(v_action));

  select count(*) into v_count
  from public.api_rate_limit_events
  where user_id = new.rider_id
    and action = v_action
    and created_at > now() - v_window;

  if v_count >= v_limit then
    raise exception 'RATE_LIMITED'
      using errcode = 'P0001',
            detail = format('Maximum %s %s requests per %s', v_limit, v_action, v_window);
  end if;

  insert into public.api_rate_limit_events (user_id, action)
  values (new.rider_id, v_action);

  -- Opportunistic cleanup keeps this small without requiring pg_cron.
  delete from public.api_rate_limit_events
  where created_at < now() - interval '24 hours';

  return new;
end;
$$;

drop trigger if exists trg_rate_limit_fare_quotes on public.fare_quotes;
create trigger trg_rate_limit_fare_quotes
  before insert on public.fare_quotes
  for each row execute function public.enforce_api_rate_limit('fare_quote', '40', '10 minutes');

drop trigger if exists trg_rate_limit_booking_create on public.bookings;
create trigger trg_rate_limit_booking_create
  before insert on public.bookings
  for each row execute function public.enforce_api_rate_limit('booking_create', '8', '10 minutes');

comment on function public.enforce_api_rate_limit() is
  'Server-side per-user throttling for quote and booking inserts.';
