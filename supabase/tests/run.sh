#!/usr/bin/env bash
# =============================================================================
# Runs the full SQL test suite against a throw-away local PostgreSQL database.
# Requires: postgresql server binaries on PATH (psql, createdb), running as a
# user that can create databases.
#   ./supabase/tests/run.sh
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DB="${SLIDE_TEST_DB:-slide_test}"
PSQL="${PSQL:-psql}"

echo "==> Recreating database ${DB}"
dropdb --if-exists "${DB}"
createdb "${DB}"

echo "==> Bootstrap (auth + roles + assertion helpers)"
"${PSQL}" -v ON_ERROR_STOP=1 -q -d "${DB}" -f "${ROOT}/supabase/tests/local_bootstrap.sql"

echo "==> Applying migrations"
for f in "${ROOT}"/supabase/migrations/*.sql; do
  echo "    - $(basename "$f")"
  "${PSQL}" -v ON_ERROR_STOP=1 -q -d "${DB}" -f "$f"
done

echo "==> Applying seed"
"${PSQL}" -v ON_ERROR_STOP=1 -q -d "${DB}" -f "${ROOT}/supabase/seed.sql"

echo "==> Granting API role privileges (mirrors Supabase defaults)"
"${PSQL}" -v ON_ERROR_STOP=1 -q -d "${DB}" <<'SQL'
grant usage on schema public to anon, authenticated, service_role;
grant all on all tables in schema public to authenticated, service_role;
grant all on all sequences in schema public to authenticated, service_role;
-- Preserve the explicit deny on the private rate-limit counter table.
revoke all on public.api_rate_limit_events from public, anon, authenticated;
revoke insert on public.driver_locations from public, anon, authenticated;
alter default privileges in schema public grant all on tables to authenticated, service_role;
alter default privileges in schema public grant all on sequences to authenticated, service_role;
grant usage on schema tests to anon, authenticated, service_role;
grant execute on all functions in schema tests to authenticated, service_role;
SQL

echo "==> Running SQL tests"
for f in "${ROOT}"/supabase/tests/sql/*.sql; do
  echo "    - $(basename "$f")"
  "${PSQL}" -v ON_ERROR_STOP=1 -q -d "${DB}" -f "$f"
done

echo "==> ALL SQL TESTS PASSED"
