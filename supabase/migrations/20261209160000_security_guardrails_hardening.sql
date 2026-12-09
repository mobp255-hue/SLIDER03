-- =============================================================================
-- SLIDE platform security hardening
-- Fix audit-chain verification, serialize audit writes, and force role changes
-- through the audited SECURITY DEFINER RPC.
-- =============================================================================

-- Direct writes to user_roles bypass admin_grant_role() and its audit event.
-- SECURITY DEFINER role-management RPCs continue to work as the table owner.
drop policy if exists user_roles_super_write on public.user_roles;

-- Supabase installs pgcrypto in the `extensions` schema. create_booking()
-- uses gen_random_bytes() for its booking reference, so include that trusted
-- schema in its pinned SECURITY DEFINER search_path.
alter function public.create_booking(uuid, text, integer)
  set search_path = public, extensions, pg_temp;

-- Serialize writers so concurrent administrator actions cannot fork the chain.
-- Preserve the existing hash format so all historical rows remain verifiable.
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
  v_ts timestamptz := clock_timestamp();
begin
  perform pg_advisory_xact_lock(615, 2026);

  select row_hash into v_prev
    from public.administrator_audit_logs
   order by id desc
   limit 1;

  select email into v_email
    from public.profiles
   where id = coalesce(p_actor_id, auth.uid());

  v_hash := encode(extensions.digest(
    coalesce(v_prev, 'genesis') || '|' || p_action || '|' || p_entity_type || '|' ||
    coalesce(p_entity_id, '') || '|' || coalesce(p_after, '{}'::jsonb)::text || '|' ||
    v_ts::text,
    'sha256'
  ), 'hex');

  insert into public.administrator_audit_logs
    (actor_id, actor_email, action, entity_type, entity_id, before_data, after_data,
     prev_hash, row_hash, created_at)
  values
    (coalesce(p_actor_id, auth.uid()), v_email, p_action, p_entity_type, p_entity_id,
     p_before, p_after, coalesce(v_prev, 'genesis'), v_hash, v_ts);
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
    select id, action, entity_type, entity_id, after_data, created_at,
           prev_hash, row_hash
      from public.administrator_audit_logs
     order by id
  loop
    v_hash := encode(extensions.digest(
      v_prev || '|' || r.action || '|' || r.entity_type || '|' ||
      coalesce(r.entity_id, '') || '|' || coalesce(r.after_data, '{}'::jsonb)::text || '|' ||
      r.created_at::text,
      'sha256'
    ), 'hex');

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
