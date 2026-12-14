-- SECURITY DEFINER RPCs must never be callable by anonymous API users.
-- Preserve the exact effective grants authenticated and service_role had
-- before removing PUBLIC/anon access, so existing signed-in app flows continue.
do $$
declare
  fn record;
  v_authenticated boolean;
  v_service_role boolean;
begin
  for fn in
    select p.oid, p.oid::regprocedure as signature
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prosecdef
  loop
    v_authenticated := has_function_privilege('authenticated', fn.oid, 'EXECUTE');
    v_service_role := has_function_privilege('service_role', fn.oid, 'EXECUTE');

    execute format(
      'revoke execute on function %s from public, anon',
      fn.signature
    );

    if v_authenticated then
      execute format(
        'grant execute on function %s to authenticated',
        fn.signature
      );
    end if;

    if v_service_role then
      execute format(
        'grant execute on function %s to service_role',
        fn.signature
      );
    end if;
  end loop;
end;
$$;
