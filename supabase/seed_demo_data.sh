#!/usr/bin/env bash
set -euo pipefail

# CVPMS demo fixture bootstrap (local or explicitly confirmed hosted Demo project).
# Creates real Supabase Auth identities through the Supabase Auth Admin API,
# then seeds linked relational data. Remote writes are limited to the CVPMS student project ref.

SUPABASE_URL="${SUPABASE_URL:-http://127.0.0.1:54321}"
SUPABASE_URL="${SUPABASE_URL%/}"
SUPABASE_SERVICE_ROLE_KEY="${SUPABASE_SERVICE_ROLE_KEY:-${SERVICE_ROLE_KEY:-}}"
DATABASE_URL="${DATABASE_URL:-${DB_URL:-}}"
CVPMS_DEMO_PASSWORD="${CVPMS_DEMO_PASSWORD:-CVPMS-Demo-Only-2026!}"

case "$SUPABASE_URL" in
  http://127.0.0.1:*|http://localhost:*)
    ;;
  https://kungburtizbyaxiifkck.supabase.co)
    if [[ "${CVPMS_ALLOW_REMOTE_SEED:-}" != "YES" || "${CVPMS_DEMO_SEED_CONFIRM:-}" != "WRITE-CVPMS-DEMO-DATA" ]]; then
      echo "Hosted CVPMS demo seeding requires both explicit confirmation variables." >&2
      echo "Set CVPMS_ALLOW_REMOTE_SEED=YES and CVPMS_DEMO_SEED_CONFIRM=WRITE-CVPMS-DEMO-DATA." >&2
      exit 2
    fi
    ;;
  *)
    echo "Refusing an unknown Supabase URL: $SUPABASE_URL" >&2
    echo "Only localhost or https://kungburtizbyaxiifkck.supabase.co is accepted." >&2
    exit 2
    ;;
esac

if [[ -z "$SUPABASE_SERVICE_ROLE_KEY" || -z "$DATABASE_URL" ]]; then
  echo "Missing local Supabase credentials." >&2
  echo "Set SUPABASE_SERVICE_ROLE_KEY (or SERVICE_ROLE_KEY) and DATABASE_URL (or DB_URL)." >&2
  echo "Run 'supabase status -o env' and export the corresponding local values first." >&2
  exit 2
fi

for command_name in curl jq psql; do
  command -v "$command_name" >/dev/null 2>&1 || {
    echo "Required command not found: $command_name" >&2
    exit 2
  }
done

auth_headers=(
  -H "apikey: $SUPABASE_SERVICE_ROLE_KEY"
  -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY"
  -H "Content-Type: application/json"
)

ensure_demo_user() {
  local email="$1"
  local full_name="$2"
  local phone="$3"
  local users_json user_id payload response

  users_json="$(curl --fail --silent --show-error \
    "${auth_headers[@]}" \
    "$SUPABASE_URL/auth/v1/admin/users?page=1&per_page=1000")"
  user_id="$(printf '%s' "$users_json" | jq -r --arg email "$email" \
    '.users[]? | select((.email // "" | ascii_downcase) == ($email | ascii_downcase)) | .id' | head -n 1)"

  if [[ -n "$user_id" && "$user_id" != "null" ]]; then
    echo "Auth account already exists: $email ($user_id)"
    return
  fi

  payload="$(jq -n \
    --arg email "$email" \
    --arg password "$CVPMS_DEMO_PASSWORD" \
    --arg full_name "$full_name" \
    --arg phone "$phone" \
    '{email:$email,password:$password,email_confirm:true,user_metadata:{full_name:$full_name,phone:$phone}}')"

  response="$(curl --fail --silent --show-error -X POST \
    "${auth_headers[@]}" \
    -d "$payload" \
    "$SUPABASE_URL/auth/v1/admin/users")"
  user_id="$(printf '%s' "$response" | jq -r '.id // .user.id // empty')"
  if [[ -z "$user_id" ]]; then
    echo "Auth Admin did not return a user ID for $email" >&2
    printf '%s\n' "$response" >&2
    exit 1
  fi
  echo "Created local demo Auth account: $email ($user_id)"
}

ensure_demo_user "admin@cvpms.test" "Carmen Lee" "012-555-0100"
ensure_demo_user "guard@cvpms.test" "Daniel Rahman" "012-555-0101"
ensure_demo_user "alicia.tan@cvpms.test" "Alicia Tan" "012-555-0111"
ensure_demo_user "brandon.lim@cvpms.test" "Brandon Lim" "012-555-0112"
ensure_demo_user "chloe.ng@cvpms.test" "Chloe Ng" "012-555-0113"
ensure_demo_user "darren.wong@cvpms.test" "Darren Wong" "012-555-0114"
ensure_demo_user "evelyn.goh@cvpms.test" "Evelyn Goh" "012-555-0115"
ensure_demo_user "farid.aziz@cvpms.test" "Farid Aziz" "012-555-0116"
ensure_demo_user "grace.chan@cvpms.test" "Grace Chan" "012-555-0117"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$script_dir/test_seed.sql"

echo
echo "CVPMS demo fixtures are ready in: $SUPABASE_URL"
echo "Demo login password for all seeded test accounts: $CVPMS_DEMO_PASSWORD"
echo "Existing Auth users keep their existing passwords."
echo "Admin can reveal each current Unit Access Key from Unit Management; see docs/TEST_DATA_GUIDE.md."
