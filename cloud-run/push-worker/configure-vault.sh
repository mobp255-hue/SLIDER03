#!/usr/bin/env bash
set -euo pipefail

PROJECT_REF="uhqjqtgqtbmvklcmnfeo"
SECRET_FILE="${1:-${HOME}/.config/slide/slide-push-worker-secret}"

command -v npx >/dev/null || { echo "ERROR: Node.js/npm are required."; exit 1; }
test -s "$SECRET_FILE" || {
  echo "ERROR: Worker secret file not found: $SECRET_FILE"
  exit 1
}

WORKER_SECRET="$(tr -d '\r\n' < "$SECRET_FILE")"
[[ "$WORKER_SECRET" =~ ^[a-f0-9]{64}$ ]] || {
  echo "ERROR: The worker secret file is not a 64-character hex secret."
  exit 1
}

SQL_FILE="$(mktemp)"
chmod 600 "$SQL_FILE"
trap 'rm -f "$SQL_FILE"; unset WORKER_SECRET' EXIT

cat > "$SQL_FILE" <<SQL
DO \$\$
DECLARE
  existing_id uuid;
BEGIN
  SELECT id INTO existing_id
  FROM vault.secrets
  WHERE name = 'slide_push_worker_secret'
  LIMIT 1;

  IF existing_id IS NULL THEN
    PERFORM vault.create_secret(
      '$WORKER_SECRET',
      'slide_push_worker_secret',
      'Shared authentication secret for SLIDE Cloud Run FCM worker'
    );
  ELSE
    PERFORM vault.update_secret(
      existing_id,
      '$WORKER_SECRET',
      'slide_push_worker_secret',
      'Shared authentication secret for SLIDE Cloud Run FCM worker'
    );
  END IF;
END
\$\$;
SQL

npx --yes supabase@3.6.0 db query \
  --remote="$PROJECT_REF" \
  -f "$SQL_FILE"

echo "Supabase Vault worker secret configured without printing its value."
