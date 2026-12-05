-- =============================================================================
-- 0006: Payments, driver earnings, commission, ratings, notifications, audit
-- =============================================================================

create table if not exists public.payments (
  id                    uuid primary key default gen_random_uuid(),
  booking_id            uuid not null references public.bookings(id) on delete restrict,
  rider_id              uuid not null references public.profiles(id),
  driver_id             uuid references public.driver_profiles(id),
  method                public.payment_method not null,
  status                public.payment_status not null default 'pending',
  amount                numeric(14,2) not null check (amount >= 0),
  currency_code         char(3) not null references public.currencies(code),
  provider              text,
  provider_reference    text,
  idempotency_key       text not null,
  collected_by_driver   boolean not null default false,
  paid_at               timestamptz,
  verified_at           timestamptz,
  failure_reason        text,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  unique (idempotency_key)
);
create index if not exists idx_payments_booking on public.payments (booking_id);
create index if not exists idx_payments_status on public.payments (status, created_at desc);
create index if not exists idx_payments_driver on public.payments (driver_id, paid_at desc);

-- At most one settled payment per booking: duplicate settlement attempts are
-- rejected by the database, not only by application logic.
create unique index if not exists uq_payments_one_settled
  on public.payments (booking_id) where status = 'paid';

drop trigger if exists trg_payments_updated_at on public.payments;
create trigger trg_payments_updated_at
  before update on public.payments
  for each row execute function public.set_updated_at();

create table if not exists public.payment_transactions (
  id                 uuid primary key default gen_random_uuid(),
  payment_id         uuid not null references public.payments(id) on delete cascade,
  provider           text not null,
  transaction_type   public.payment_txn_type not null,
  status             text not null default 'received',
  external_reference text,
  request_payload    jsonb not null default '{}'::jsonb,
  response_payload   jsonb not null default '{}'::jsonb,
  created_at         timestamptz not null default now()
);
create index if not exists idx_payment_txn_payment
  on public.payment_transactions (payment_id, created_at desc);
create index if not exists idx_payment_txn_external
  on public.payment_transactions (provider, external_reference);

create table if not exists public.driver_earnings (
  id               uuid primary key default gen_random_uuid(),
  driver_id        uuid not null references public.driver_profiles(id),
  booking_id       uuid not null unique references public.bookings(id) on delete restrict,
  currency_code    char(3) not null references public.currencies(code),
  gross_amount     numeric(14,2) not null check (gross_amount >= 0),
  commission_rate  numeric(5,2) not null default 0 check (commission_rate between 0 and 5),
  commission_amount numeric(14,2) not null default 0 check (commission_amount >= 0),
  net_amount       numeric(14,2) not null check (net_amount >= 0),
  payout_status    public.payout_status not null default 'pending',
  earned_at        timestamptz not null default now(),
  notes            text,
  created_at       timestamptz not null default now(),
  check (commission_amount + net_amount = gross_amount)
);
create index if not exists idx_earnings_driver_time
  on public.driver_earnings (driver_id, earned_at desc);

create table if not exists public.commission_settings (
  id                    uuid primary key default gen_random_uuid(),
  service_area_id       uuid references public.service_areas(id) on delete cascade,
  percentage            numeric(5,2) not null default 0 check (percentage >= 0 and percentage <= 5),
  driver_full_share_until date,
  effective_from        timestamptz not null default now(),
  effective_to          timestamptz,
  created_by            uuid references public.profiles(id),
  notes                 text,
  created_at            timestamptz not null default now(),
  check (effective_to is null or effective_to > effective_from)
);
create index if not exists idx_commission_settings_lookup
  on public.commission_settings (service_area_id, effective_from desc);

create table if not exists public.ratings (
  id          uuid primary key default gen_random_uuid(),
  booking_id  uuid not null references public.bookings(id) on delete cascade,
  rater_id    uuid not null references public.profiles(id),
  ratee_id    uuid not null references public.profiles(id),
  rater_role  public.user_role not null,
  stars       smallint not null check (stars between 1 and 5),
  comment     text,
  created_at  timestamptz not null default now(),
  unique (booking_id, rater_id)
);
create index if not exists idx_ratings_ratee on public.ratings (ratee_id, created_at desc);

create table if not exists public.emergency_contacts (
  id           uuid primary key default gen_random_uuid(),
  rider_id     uuid not null references public.profiles(id) on delete cascade,
  name         text not null,
  phone        text not null,
  relationship text,
  is_primary   boolean not null default false,
  created_at   timestamptz not null default now()
);
create index if not exists idx_emergency_contacts_rider on public.emergency_contacts (rider_id);

create table if not exists public.notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  type       text not null,
  title      text not null,
  body       text,
  data       jsonb not null default '{}'::jsonb,
  read_at    timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists idx_notifications_user
  on public.notifications (user_id, created_at desc);

-- Tamper-evident administrator audit trail. Rows are append-only: no UPDATE or
-- DELETE policy is granted, and the hash chain makes silent edits detectable.
create table if not exists public.administrator_audit_logs (
  id          bigserial primary key,
  actor_id    uuid references public.profiles(id),
  actor_email text,
  action      text not null,
  entity_type text not null,
  entity_id   text,
  before_data jsonb,
  after_data  jsonb,
  ip_address  text,
  user_agent  text,
  prev_hash   text,
  row_hash    text not null,
  created_at  timestamptz not null default now()
);
create index if not exists idx_audit_actor on public.administrator_audit_logs (actor_id, created_at desc);
create index if not exists idx_audit_entity on public.administrator_audit_logs (entity_type, entity_id);
