-- Cash-only pilot enforcement. The client is not trusted to choose a payment method.
-- This trigger also blocks direct RPC/API attempts to create digital bookings.
create or replace function public.enforce_cash_only_pilot()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.payment_method <> 'cash' then
    raise exception 'CASH_ONLY_PILOT'
      using errcode = 'check_violation',
            hint = 'SLIDER is currently accepting cash bookings only.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_bookings_cash_only_pilot on public.bookings;
create trigger trg_bookings_cash_only_pilot
  before insert or update of payment_method on public.bookings
  for each row execute function public.enforce_cash_only_pilot();

comment on function public.enforce_cash_only_pilot() is
  'Enforces cash-only payment method during the Beitbridge pilot.';
