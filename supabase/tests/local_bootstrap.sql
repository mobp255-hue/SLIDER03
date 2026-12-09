-- =============================================================================
-- Local/CI bootstrap that emulates the parts of Supabase the schema relies on:
--   auth.users, auth.uid(), auth.role(), the API roles, the realtime publication
-- and a tiny assertion helper. Not used in production.
-- =============================================================================

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create extension if not exists dblink;

create schema if not exists auth;

create table if not exists auth.users (
  id                 uuid primary key default gen_random_uuid(),
  email              text,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  created_at         timestamptz not null default now()
);

create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;

create or replace function auth.role()
returns text language sql stable
as $$ select coalesce(nullif(current_setting('test.role', true), ''), 'anon') $$;

do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin; exception when duplicate_object then null; end $$;

grant usage on schema public to anon, authenticated, service_role;

do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;

create schema if not exists tests;

create or replace function tests.assert_true(p_condition boolean, p_message text)
returns void language plpgsql
as $$
begin
  if p_condition is not true then
    raise exception 'ASSERTION FAILED: %', p_message;
  end if;
  raise notice 'PASS: %', p_message;
end;
$$;

create or replace function tests.assert_raises(p_sql text, p_expected_state text, p_message text)
returns void language plpgsql
as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlstate = p_expected_state then
      raise notice 'PASS: %', p_message;
      return;
    end if;
    raise exception 'ASSERTION FAILED: % (expected state %, got % - %)',
      p_message, p_expected_state, sqlstate, sqlerrm;
  end;
  raise exception 'ASSERTION FAILED: % (no exception raised)', p_message;
end;
$$;
