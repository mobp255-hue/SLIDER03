-- =============================================================================
-- 0008: Row Level Security
-- =============================================================================
-- Every table is protected. Reads are scoped to the owning user, the
-- counterparty on an active booking, or an administrator. Writes that move
-- money or change booking state happen only through SECURITY DEFINER RPCs.

alter table public.currencies             enable row level security;
alter table public.exchange_rates         enable row level security;
alter table public.service_areas          enable row level security;
alter table public.service_zones          enable row level security;
alter table public.platform_settings      enable row level security;
alter table public.profiles               enable row level security;
alter table public.user_roles             enable row level security;
alter table public.driver_profiles        enable row level security;
alter table public.vehicles               enable row level security;
alter table public.driver_documents       enable row level security;
alter table public.driver_locations       enable row level security;
alter table public.services               enable row level security;
alter table public.pricing_rules          enable row level security;
alter table public.fare_quotes            enable row level security;
alter table public.bookings               enable row level security;
alter table public.booking_events         enable row level security;
alter table public.driver_assignments     enable row level security;
alter table public.trips                  enable row level security;
alter table public.shared_trip_passengers enable row level security;
alter table public.payments               enable row level security;
alter table public.payment_transactions   enable row level security;
alter table public.driver_earnings        enable row level security;
alter table public.commission_settings    enable row level security;
alter table public.ratings                enable row level security;
alter table public.emergency_contacts     enable row level security;
alter table public.notifications          enable row level security;
alter table public.administrator_audit_logs enable row level security;

-- ---------------------------------------------------------------------------
-- Reference data: readable by signed-in users, writable by administrators
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array[
    'currencies', 'exchange_rates', 'service_areas', 'service_zones',
    'services', 'pricing_rules', 'platform_settings', 'commission_settings'
  ] loop
    execute format('drop policy if exists %I_read on public.%I', t, t);
    execute format(
      'create policy %I_read on public.%I for select to authenticated using (true)', t, t);
    execute format('drop policy if exists %I_admin_write on public.%I', t, t);
    execute format(
      'create policy %I_admin_write on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())',
      t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    id = auth.uid()
    or public.is_admin()
    or public.driver_has_rider_booking(public.profiles.id)
  );

drop policy if exists profiles_insert_self on public.profiles;
create policy profiles_insert_self on public.profiles
  for insert to authenticated
  with check (id = auth.uid());

drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self on public.profiles
  for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());

-- ---------------------------------------------------------------------------
-- Roles: only a super administrator may change them
-- ---------------------------------------------------------------------------
drop policy if exists user_roles_select on public.user_roles;
create policy user_roles_select on public.user_roles
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

drop policy if exists user_roles_super_write on public.user_roles;
create policy user_roles_super_write on public.user_roles
  for all to authenticated
  using (public.is_super_admin())
  with check (public.is_super_admin());

-- ---------------------------------------------------------------------------
-- Driver data
-- ---------------------------------------------------------------------------
drop policy if exists driver_profiles_select on public.driver_profiles;
create policy driver_profiles_select on public.driver_profiles
  for select to authenticated
  using (
    user_id = auth.uid()
    or public.is_admin()
    or (status = 'approved' and public.rider_has_active_booking_with_driver(id))
  );

drop policy if exists driver_profiles_insert_self on public.driver_profiles;
create policy driver_profiles_insert_self on public.driver_profiles
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'pending');

drop policy if exists driver_profiles_update_self on public.driver_profiles;
create policy driver_profiles_update_self on public.driver_profiles
  for update to authenticated
  using (user_id = auth.uid() and status in ('pending', 'rejected'))
  with check (user_id = auth.uid());

drop policy if exists driver_profiles_admin_write on public.driver_profiles;
create policy driver_profiles_admin_write on public.driver_profiles
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists vehicles_select on public.vehicles;
create policy vehicles_select on public.vehicles
  for select to authenticated
  using (
    driver_id = public.current_driver_id()
    or public.is_admin()
    or public.rider_has_active_booking_with_driver(driver_id)
  );

drop policy if exists vehicles_driver_write on public.vehicles;
create policy vehicles_driver_write on public.vehicles
  for all to authenticated
  using (driver_id = public.current_driver_id() or public.is_admin())
  with check (driver_id = public.current_driver_id() or public.is_admin());

drop policy if exists driver_documents_select on public.driver_documents;
create policy driver_documents_select on public.driver_documents
  for select to authenticated
  using (driver_id = public.current_driver_id() or public.is_admin());

drop policy if exists driver_documents_driver_write on public.driver_documents;
create policy driver_documents_driver_write on public.driver_documents
  for insert to authenticated
  with check (driver_id = public.current_driver_id());

drop policy if exists driver_documents_driver_delete on public.driver_documents;
create policy driver_documents_driver_delete on public.driver_documents
  for delete to authenticated
  using (driver_id = public.current_driver_id() and status <> 'approved');

drop policy if exists driver_documents_admin_update on public.driver_documents;
create policy driver_documents_admin_update on public.driver_documents
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists driver_locations_select on public.driver_locations;
create policy driver_locations_select on public.driver_locations
  for select to authenticated
  using (
    driver_id = public.current_driver_id()
    or public.is_admin()
    or public.rider_has_active_booking_with_driver(driver_id)
  );

-- Location writes go through update_driver_location() so that the caller's
-- driver identity is verified server-side.
drop policy if exists driver_locations_insert_self on public.driver_locations;
create policy driver_locations_insert_self on public.driver_locations
  for insert to authenticated
  with check (driver_id = public.current_driver_id());

-- ---------------------------------------------------------------------------
-- Fare quotes and bookings
-- ---------------------------------------------------------------------------
drop policy if exists fare_quotes_select on public.fare_quotes;
create policy fare_quotes_select on public.fare_quotes
  for select to authenticated
  using (rider_id = auth.uid() or public.is_admin());

drop policy if exists bookings_select on public.bookings;
create policy bookings_select on public.bookings
  for select to authenticated
  using (
    rider_id = auth.uid()
    or public.is_admin()
    or public.is_assigned_driver(bookings.id)
    or public.is_passenger_on_drivers_trip(bookings.id)
  );

drop policy if exists booking_events_select on public.booking_events;
create policy booking_events_select on public.booking_events
  for select to authenticated
  using (public.can_access_booking(booking_id));

drop policy if exists driver_assignments_select on public.driver_assignments;
create policy driver_assignments_select on public.driver_assignments
  for select to authenticated
  using (
    driver_id = public.current_driver_id()
    or public.is_admin()
    or public.is_booking_rider(driver_assignments.booking_id)
  );

drop policy if exists trips_select on public.trips;
create policy trips_select on public.trips
  for select to authenticated
  using (public.can_access_booking(booking_id));

drop policy if exists shared_passengers_select on public.shared_trip_passengers;
create policy shared_passengers_select on public.shared_trip_passengers
  for select to authenticated
  using (public.can_access_booking(booking_id) or public.is_trip_driver(trip_id));

-- ---------------------------------------------------------------------------
-- Money
-- ---------------------------------------------------------------------------
drop policy if exists payments_select on public.payments;
create policy payments_select on public.payments
  for select to authenticated
  using (
    rider_id = auth.uid()
    or driver_id = public.current_driver_id()
    or public.is_admin()
  );

drop policy if exists payment_transactions_select on public.payment_transactions;
create policy payment_transactions_select on public.payment_transactions
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.payments p
      where p.id = payment_transactions.payment_id
        and (p.rider_id = auth.uid() or p.driver_id = public.current_driver_id())
    )
  );

drop policy if exists driver_earnings_select on public.driver_earnings;
create policy driver_earnings_select on public.driver_earnings
  for select to authenticated
  using (driver_id = public.current_driver_id() or public.is_admin());

-- ---------------------------------------------------------------------------
-- Ratings, emergency contacts, notifications
-- ---------------------------------------------------------------------------
drop policy if exists ratings_select on public.ratings;
create policy ratings_select on public.ratings
  for select to authenticated
  using (rater_id = auth.uid() or ratee_id = auth.uid() or public.is_admin());

drop policy if exists emergency_contacts_rider on public.emergency_contacts;
create policy emergency_contacts_rider on public.emergency_contacts
  for all to authenticated
  using (rider_id = auth.uid() or public.is_admin())
  with check (rider_id = auth.uid() or public.is_admin());

drop policy if exists notifications_own on public.notifications;
create policy notifications_own on public.notifications
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

drop policy if exists notifications_mark_read on public.notifications;
create policy notifications_mark_read on public.notifications
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- Audit trail: administrators read, nobody writes through the API
-- ---------------------------------------------------------------------------
drop policy if exists audit_admin_read on public.administrator_audit_logs;
create policy audit_admin_read on public.administrator_audit_logs
  for select to authenticated
  using (public.is_admin());

-- ---------------------------------------------------------------------------
-- Storage buckets and object policies (only when Storage is present)
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    insert into storage.buckets (id, name, public)
    values ('avatars', 'avatars', true)
    on conflict (id) do nothing;
    insert into storage.buckets (id, name, public)
    values ('driver-documents', 'driver-documents', false)
    on conflict (id) do nothing;

    execute 'drop policy if exists avatars_public_read on storage.objects';
    execute 'create policy avatars_public_read on storage.objects for select using (bucket_id = ''avatars'')';
    execute 'drop policy if exists avatars_owner_write on storage.objects';
    execute 'create policy avatars_owner_write on storage.objects for insert to authenticated with check (bucket_id = ''avatars'' and owner = auth.uid())';

    execute 'drop policy if exists driver_docs_owner_read on storage.objects';
    execute 'create policy driver_docs_owner_read on storage.objects for select to authenticated using (bucket_id = ''driver-documents'' and (owner = auth.uid() or public.is_admin()))';
    execute 'drop policy if exists driver_docs_owner_write on storage.objects';
    execute 'create policy driver_docs_owner_write on storage.objects for insert to authenticated with check (bucket_id = ''driver-documents'' and owner = auth.uid())';
  end if;
end $$;

drop policy if exists platform_settings_read on public.platform_settings;
create policy platform_settings_read on public.platform_settings
  for select to authenticated
  using (true);
