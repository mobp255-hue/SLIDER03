\set ON_ERROR_STOP on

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

-- Rate-limit counters are private to the database trigger functions.
select tests.assert_true(
  not has_table_privilege('anon', 'public.api_rate_limit_events', 'SELECT')
  and not has_table_privilege('authenticated', 'public.api_rate_limit_events', 'SELECT'),
  'API roles cannot read rate-limit counters'
);

-- Prove that verify_audit_chain() detects a modified stored hash, not merely
-- a broken prev_hash link. Restore the row before leaving the test.
do $$
declare
  v_id bigint;
  v_original_hash text;
begin
  select id, row_hash
    into v_id, v_original_hash
    from public.administrator_audit_logs
   order by id
   limit 1;

  if v_id is null then
    raise exception 'AUDIT_TEST_REQUIRES_AUDIT_ROW';
  end if;

  alter table public.administrator_audit_logs
    disable trigger trg_audit_append_only;

  update public.administrator_audit_logs
     set row_hash = repeat('0', 64)
   where id = v_id;

  alter table public.administrator_audit_logs
    enable trigger trg_audit_append_only;

  perform tests.assert_true(
    public.verify_audit_chain() = v_id,
    'audit verifier detects a tampered row hash'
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
    'audit chain verifies after the test restores the original hash'
  );
exception when others then
  alter table public.administrator_audit_logs
    enable trigger trg_audit_append_only;
  raise;
end;
$$;
