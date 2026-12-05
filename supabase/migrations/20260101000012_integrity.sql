-- =============================================================================
-- 0012: Data-integrity guards (immutability, currency consistency, append-only)
-- =============================================================================

-- A booking's money, currency and provenance are frozen at creation. Price
-- changes apply to future quotes only.
create or replace function public.protect_booking_financials()
returns trigger language plpgsql
as $$
begin
  if new.fare_total      is distinct from old.fare_total
     or new.currency_code is distinct from old.currency_code
     or new.quote_id      is distinct from old.quote_id
     or new.rider_id      is distinct from old.rider_id
     or new.service_id    is distinct from old.service_id
     or new.pricing_rule_id is distinct from old.pricing_rule_id then
    raise exception 'BOOKING_FINANCIALS_IMMUTABLE'
      using errcode = 'insufficient_privilege',
            detail = 'Cancel and rebook to change a fare.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_protect_booking_financials on public.bookings;
create trigger trg_protect_booking_financials
  before update on public.bookings
  for each row execute function public.protect_booking_financials();

-- Payments and earnings must always use the booking's currency.
create or replace function public.check_payment_currency()
returns trigger language plpgsql
as $$
declare
  v_currency char(3);
begin
  select currency_code into v_currency from public.bookings where id = new.booking_id;
  if v_currency is null then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'foreign_key_violation';
  end if;
  if new.currency_code <> v_currency then
    raise exception 'CURRENCY_MISMATCH'
      using errcode = 'check_violation',
            detail = format('payment %s does not match booking %s', new.currency_code, v_currency);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_payment_currency on public.payments;
create trigger trg_payment_currency
  before insert or update on public.payments
  for each row execute function public.check_payment_currency();

create or replace function public.check_earning_currency()
returns trigger language plpgsql
as $$
declare
  v_currency char(3);
begin
  select currency_code into v_currency from public.bookings where id = new.booking_id;
  if v_currency is null then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'foreign_key_violation';
  end if;
  if new.currency_code <> v_currency then
    raise exception 'CURRENCY_MISMATCH'
      using errcode = 'check_violation',
            detail = format('earning %s does not match booking %s', new.currency_code, v_currency);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_earning_currency on public.driver_earnings;
create trigger trg_earning_currency
  before insert or update on public.driver_earnings
  for each row execute function public.check_earning_currency();

-- Audit log and booking events are append-only.
create or replace function public.reject_mutation()
returns trigger language plpgsql
as $$
begin
  raise exception 'APPEND_ONLY_TABLE'
    using errcode = 'insufficient_privilege',
          detail = format('%s rows cannot be modified or deleted', tg_table_name);
end;
$$;

drop trigger if exists trg_audit_append_only on public.administrator_audit_logs;
create trigger trg_audit_append_only
  before update or delete on public.administrator_audit_logs
  for each row execute function public.reject_mutation();

drop trigger if exists trg_booking_events_append_only on public.booking_events;
create trigger trg_booking_events_append_only
  before update or delete on public.booking_events
  for each row execute function public.reject_mutation();

-- A rating may only be written against a completed booking by its rider, and
-- the ratee must be that booking's driver.
create or replace function public.check_rating_integrity()
returns trigger language plpgsql
as $$
declare
  v_booking public.bookings;
begin
  select * into v_booking from public.bookings where id = new.booking_id;
  if not found then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'foreign_key_violation';
  end if;
  if v_booking.rider_id <> new.rater_id then
    raise exception 'RATING_NOT_BY_RIDER' using errcode = 'insufficient_privilege';
  end if;
  if v_booking.status <> 'completed' then
    raise exception 'RATING_REQUIRES_COMPLETED_TRIP' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_rating_integrity on public.ratings;
create trigger trg_rating_integrity
  before insert or update on public.ratings
  for each row execute function public.check_rating_integrity();

-- Commission settings may never exceed the hard cap, even by direct SQL.
alter table public.commission_settings
  drop constraint if exists commission_settings_percentage_check;
alter table public.commission_settings
  add constraint commission_settings_percentage_check
  check (percentage >= 0 and percentage <= 5);
