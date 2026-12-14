-- Pin the search_path on every public function that did not already pin it.
-- This prevents caller-controlled schemas from shadowing unqualified objects.
do $$
declare
  fn record;
begin
  for fn in
    select p.oid::regprocedure as signature
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and not exists (
         select 1
           from unnest(coalesce(p.proconfig, array[]::text[])) as setting
          where setting like 'search_path=%'
       )
  loop
    execute format(
      'alter function %s set search_path = public, pg_temp',
      fn.signature
    );
  end loop;
end;
$$;
