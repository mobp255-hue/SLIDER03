-- =============================================================================
-- SLIDE platform security hardening
-- Fix audit-chain verification, serialize audit writes, and force role changes
-- through the audited SECURITY DEFINER RPC.
-- =============================================================================

-- Version audit hashes so legacy rows remain verifiable while new rows cover
-- the complete actor and before/after payload.
alter table public.administrator_audit_logs
  add column if not exists hash_version smallint not null default 1;

-- Direct writes to user_roles bypass admin_grant_role() and its audit event.
-- SECURITY DEFINER role-management RPCs continue to work as the table owner.
drop policy if exists user_roles_super_write on public.user_roles;

-- Administrators must mutate operational configuration through audited RPCs,
-- not direct table writes. Unmanaged reference tables remain SQL/service-only.
do $policies$
declare
  t text;
begin
  foreach t in array array[
    'currencies', 'exchange_rates', 'service_areas', 'service_zones',
    'services', 'pricing_rules', 'platform_settings', 'commission_settings'
  ] loop
    execute format('drop policy if exists %I_admin_write on public.%I', t, t);
  end loop;
end;
$policies$;

-- Document reviews are audited by admin_review_document(); block direct edits.
drop policy if exists driver_documents_admin_update on public.driver_documents;

-- Emergency contacts are private to the rider; administrators do not need
-- blanket access to this personal contact information.
drop policy if exists emergency_contacts_rider on public.emergency_contacts;
create policy emergency_contacts_rider on public.emergency_contacts
  for all to authenticated
  using (rider_id = auth.uid())
  with check (rider_id = auth.uid());

-- Restrict private driver-document uploads at the Storage boundary, not only
-- in the Flutter picker. The app writes to <driver_id>/<document_type>.jpg.

do $storage$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage')
     and to_regclass('storage.buckets') is not null
     and to_regclass('storage.objects') is not null then
    execute $sql$
      update storage.buckets
         set file_size_limit = 10485760,
             allowed_mime_types = array['image/jpeg']::text[]
       where id = 'driver-documents'
    $sql$;

    execute 'drop policy if exists driver_docs_owner_write on storage.objects';
    execute $policy$
      create policy driver_docs_owner_write
      on storage.objects
      for insert to authenticated
      with check (
        bucket_id = 'driver-documents'
        and owner = auth.uid()
        and (storage.foldername(name))[1] = public.current_driver_id()::text
      )
    $policy$;
  end if;
end;
$storage$;

-- Supabase installs pgcrypto in the `extensions` schema. create_booking()
-- uses gen_random_bytes() for its booking reference, so include that trusted
-- schema in its pinned SECURITY DEFINER search_path.
alter function public.create_booking(uuid, text, integer)
  set search_path = public, extensions, pg_temp;

-- Serialize writers so concurrent administrator actions cannot fork the chain.
-- Keep legacy v1 rows verifiable while writing complete v2 audit hashes.
create or replace function public.write_audit_log(
  p_action text,
  p_entity_type text,
  p_entity_id text,
  p_before jsonb default null,
  p_after jsonb default null,
  p_actor_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_prev text;
  v_email text;
  v_hash text;
  v_actor uuid := coalesce(p_actor_id, auth.uid());
  v_ts timestamptz := clock_timestamp();
begin
  perform pg_advisory_xact_lock(615, 2026);

  select row_hash into v_prev
    from public.administrator_audit_logs
   order by id desc
   limit 1;

  select email into v_email
    from public.profiles
   where id = v_actor;

  -- Version 2 covers every material audit field, including the actor and
  -- before-state, using canonical JSONB serialization and a UTC timestamp.
  v_hash := encode(extensions.digest(
    jsonb_build_array(
      coalesce(v_prev, 'genesis'), v_actor, v_email, p_action, p_entity_type,
      p_entity_id, p_before, p_after,
      to_char(v_ts at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
    )::text,
    'sha256'
  ), 'hex');

  insert into public.administrator_audit_logs
    (actor_id, actor_email, action, entity_type, entity_id, before_data, after_data,
     prev_hash, row_hash, created_at, hash_version)
  values
    (v_actor, v_email, p_action, p_entity_type, p_entity_id,
     p_before, p_after, coalesce(v_prev, 'genesis'), v_hash, v_ts, 2);
end;
$$;

-- Verify both links and the stored hash itself. Previously only prev_hash was
-- checked, so edits to row_hash or hashed payload fields could go undetected.
create or replace function public.verify_audit_chain()
returns bigint
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  r record;
  v_prev text := 'genesis';
  v_hash text;
begin
  -- A stable snapshot relative to the serialized audit writer.
  perform pg_advisory_xact_lock(615, 2026);

  -- Authenticated callers must be administrators. SQL-editor/service contexts
  -- without an end-user JWT remain usable for operational verification.
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  for r in
    select id, actor_id, actor_email, action, entity_type, entity_id,
           before_data, after_data, created_at, hash_version, prev_hash, row_hash
      from public.administrator_audit_logs
     order by id
  loop
    if r.hash_version = 1 then
      -- Legacy algorithm used before complete-row hashing was introduced.
      v_hash := encode(extensions.digest(
        v_prev || '|' || r.action || '|' || r.entity_type || '|' ||
        coalesce(r.entity_id, '') || '|' || coalesce(r.after_data, '{}'::jsonb)::text || '|' ||
        r.created_at::text,
        'sha256'
      ), 'hex');
    elsif r.hash_version = 2 then
      v_hash := encode(extensions.digest(
        jsonb_build_array(
          v_prev, r.actor_id, r.actor_email, r.action, r.entity_type,
          r.entity_id, r.before_data, r.after_data,
          to_char(r.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
        )::text,
        'sha256'
      ), 'hex');
    else
      return r.id;
    end if;

    if r.prev_hash is distinct from v_prev
       or r.row_hash is distinct from v_hash then
      return r.id;
    end if;

    v_prev := r.row_hash;
  end loop;

  return null;
end;
$$;

-- Never expose the SECURITY DEFINER audit writer as a callable API function.
revoke all on function public.write_audit_log(text, text, text, jsonb, jsonb, uuid)
  from public, anon, authenticated, service_role;

-- Audit verification is read-only and available to signed-in admins/service ops.
revoke all on function public.verify_audit_chain() from public, anon;
grant execute on function public.verify_audit_chain() to authenticated, service_role;

-- The initializer is admin-checked internally and must be callable by the admin UI.
grant execute on function public.admin_initialize_beitbridge_launch() to authenticated, service_role;

comment on function public.verify_audit_chain() is
  'Returns the first audit row with a broken previous-hash link or invalid row hash; null means valid.';
