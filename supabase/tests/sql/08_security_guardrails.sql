\set ON_ERROR_STOP on

-- The live driver-location view must obey the querying user's RLS policies.
select tests.assert_true(
  coalesce(
    (select reloptions @> array['security_invoker=true']
       from pg_class
      where oid = 'public.driver_latest_locations'::regclass),
    false
  ),
  'driver latest locations view uses invoker permissions'
);

-- SECURITY DEFINER functions are never exposed to anonymous API callers.
select tests.assert_true(
  not has_function_privilege(
    'anon',
    'public.create_booking(uuid,text,integer,boolean,boolean,integer,numeric)',
    'EXECUTE'
  ),
  'anonymous callers cannot execute the booking RPC'
);
select tests.assert_true(
  has_function_privilege(
    'authenticated',
    'public.create_booking(uuid,text,integer,boolean,boolean,integer,numeric)',
    'EXECUTE'
  ),
  'signed-in riders retain permission to execute the booking RPC'
);

-- Every public function must pin its search_path.
select tests.assert_true(
  not exists (
    select 1
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and not exists (
         select 1
           from unnest(coalesce(p.proconfig, array[]::text[])) as setting
          where setting like 'search_path=%'
       )
  ),
  'public functions pin their search_path'
);

-- Internal dispatch, cleanup and trigger helpers are not client RPCs.
select tests.assert_true(
  not has_function_privilege(
    'authenticated',
    'public.dispatch_sweep()',
    'EXECUTE'
  ),
  'signed-in users cannot trigger global dispatch sweeps'
);
select tests.assert_true(
  has_function_privilege(
    'service_role',
    'public.dispatch_sweep()',
    'EXECUTE'
  ),
  'trusted service role retains scheduled dispatch permission'
);
select tests.assert_true(
  not has_function_privilege(
    'authenticated',
    'public._eligible_drivers(public.bookings,numeric,integer)',
    'EXECUTE'
  ),
  'signed-in users cannot query the internal eligible-driver selector'
);
select tests.assert_true(
  not has_function_privilege(
    'authenticated',
    'public.setting(text,jsonb)',
    'EXECUTE'
  ),
  'signed-in users cannot read internal platform settings through the helper RPC'
);

-- A client must not be able to forge administrator audit records.
select tests.assert_true(
  not has_function_privilege(
    'anon',
    'public.write_audit_log(text,text,text,jsonb,jsonb,uuid)',
    'EXECUTE'
  ),
  'anonymous callers cannot invoke the audit writer'
);
select tests.assert_true(
  not has_function_privilege(
    'authenticated',
    'public.write_audit_log(text,text,text,jsonb,jsonb,uuid)',
    'EXECUTE'
  ),
  'authenticated callers cannot invoke the audit writer'
);

-- Role changes must go through admin_grant_role(), which writes an audit row.
select tests.assert_true(
  not exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'user_roles'
       and cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL')
  ),
  'API roles have no direct user_roles mutation policy'
);

-- Administrator mutations must use audited RPCs, not direct table policies.
select tests.assert_true(
  not exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename in (
         'currencies', 'exchange_rates', 'service_areas', 'service_zones',
         'services', 'pricing_rules', 'platform_settings', 'commission_settings'
       )
       and cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL')
       and roles @> array['authenticated']::name[]
  ),
  'admins cannot bypass audited RPCs with direct configuration or document writes'
);

select tests.assert_true(
  not exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'driver_documents'
       and cmd = 'UPDATE'
  ),
  'driver document reviews cannot be changed outside the audited review RPC'
);

select tests.assert_true(
  not exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'emergency_contacts'
       and qual ilike '%is_admin%'
  ),
  'administrator policies do not expose riders emergency contacts'
);

-- Rate-limit counters are private to the database trigger functions.
select tests.assert_true(
  not has_table_privilege('anon', 'public.api_rate_limit_events', 'SELECT')
  and not has_table_privilege('authenticated', 'public.api_rate_limit_events', 'SELECT'),
  'API roles cannot read rate-limit counters'
);

-- Prove that verification detects tampering with the before-state payload
-- and with the stored hash itself. Restore every value before leaving the test.
do $$
declare
  v_id bigint;
  v_original_hash text;
  v_original_before jsonb;
begin
  select id, row_hash, before_data
    into v_id, v_original_hash, v_original_before
    from public.administrator_audit_logs
   order by id
   limit 1;

  if v_id is null then
    raise exception 'AUDIT_TEST_REQUIRES_AUDIT_ROW';
  end if;

  alter table public.administrator_audit_logs
    disable trigger trg_audit_append_only;

  update public.administrator_audit_logs
     set before_data = coalesce(v_original_before, '{}'::jsonb)
                       || jsonb_build_object('security_test_tamper', true)
   where id = v_id;

  alter table public.administrator_audit_logs
    enable trigger trg_audit_append_only;

  perform tests.assert_true(
    public.verify_audit_chain() = v_id,
    'audit verifier detects tampering with before-state data'
  );

  alter table public.administrator_audit_logs
    disable trigger trg_audit_append_only;

  update public.administrator_audit_logs
     set before_data = v_original_before,
         row_hash = repeat('0', 64)
   where id = v_id;

  alter table public.administrator_audit_logs
    enable trigger trg_audit_append_only;

  perform tests.assert_true(
    public.verify_audit_chain() = v_id,
    'audit verifier detects a tampered stored row hash'
  );

  alter table public.administrator_audit_logs
    disable trigger trg_audit_append_only;

  update public.administrator_audit_logs
     set row_hash = v_original_hash
   where id = v_id;

  alter table public.administrator_audit_logs
    enable trigger trg_audit_append_only;

  perform tests.assert_true(
    public.verify_audit_chain() is null,
    'audit chain verifies after test data is restored'
  );
exception when others then
  alter table public.administrator_audit_logs
    enable trigger trg_audit_append_only;
  raise;
end;
$$;
