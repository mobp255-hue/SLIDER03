-- =============================================================================
-- 0014: Enforce account suspension at booking creation
-- =============================================================================
-- A suspension flag must have an effect at the database boundary, including
-- quotes already issued before the account was suspended.

create or replace function public.reject_suspended_booking_actor()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_suspended boolean;
  v_deleted_at timestamptz;
begin
  select is_suspended, deleted_at
    into v_suspended, v_deleted_at
    from public.profiles
   where id = new.rider_id;

  if not found then
    raise exception 'PROFILE_NOT_FOUND' using errcode = 'foreign_key_violation';
  end if;

  if coalesce(v_suspended, false) or v_deleted_at is not null then
    raise exception 'ACCOUNT_SUSPENDED' using errcode = 'insufficient_privilege',
      detail = 'This account cannot create or request rides.';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_reject_suspended_fare_quote on public.fare_quotes;
create trigger trg_reject_suspended_fare_quote
  before insert on public.fare_quotes
  for each row execute function public.reject_suspended_booking_actor();

drop trigger if exists trg_reject_suspended_booking on public.bookings;
create trigger trg_reject_suspended_booking
  before insert on public.bookings
  for each row execute function public.reject_suspended_booking_actor();

revoke all on function public.reject_suspended_booking_actor() from public;
