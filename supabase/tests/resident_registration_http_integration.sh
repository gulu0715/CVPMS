#!/usr/bin/env bash
set -euo pipefail

: "${SUPABASE_URL:?Set SUPABASE_URL from supabase status -o env}"
: "${SUPABASE_ANON_KEY:?Set SUPABASE_ANON_KEY from supabase status -o env}"
: "${SUPABASE_SERVICE_ROLE_KEY:?Set SUPABASE_SERVICE_ROLE_KEY from supabase status -o env}"
: "${DATABASE_URL:?Set DATABASE_URL from supabase status -o env}"

SUPABASE_URL="${SUPABASE_URL%/}"
case "$SUPABASE_URL" in
  http://127.0.0.1:*|http://localhost:*) ;;
  *)
    echo "Refusing to run registration integration tests against a non-local Supabase URL." >&2
    exit 2
    ;;
esac

for command_name in curl jq psql sha256sum supabase; do
  command -v "$command_name" >/dev/null 2>&1 || {
    echo "Required command not found: $command_name" >&2
    exit 2
  }
done

work_dir="$(mktemp -d)"
edge_log="$work_dir/edge-runtime.log"
resolve_response="$work_dir/resolve.json"
invalid_response="$work_dir/invalid.json"
register_response="$work_dir/register.json"
auth_response="$work_dir/auth-user.json"
duplicate_response="$work_dir/duplicate.json"
edge_pid=""
edge_log_capture_pid=""
created_user_id=""

cleanup() {
  if [[ -n "$edge_log_capture_pid" ]]; then
    kill "$edge_log_capture_pid" 2>/dev/null || true
    wait "$edge_log_capture_pid" 2>/dev/null || true
  fi
  if [[ -n "${stage_user_id:-}" ]]; then
    curl --silent --show-error --max-time 20 -X DELETE \
      -H "apikey: $SUPABASE_SERVICE_ROLE_KEY" \
      -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" \
      "$SUPABASE_URL/auth/v1/admin/users/$stage_user_id" >/dev/null || true
  fi
  if [[ -n "$created_user_id" ]]; then
    curl --silent --show-error --fail-with-body \
      -X DELETE \
      -H "apikey: $SUPABASE_SERVICE_ROLE_KEY" \
      -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" \
      "$SUPABASE_URL/auth/v1/admin/users/$created_user_id" \
      >/dev/null || echo "::warning::Could not remove temporary registration test user $created_user_id."
  fi
  if [[ -n "$edge_pid" ]] && kill -0 "$edge_pid" 2>/dev/null; then
    kill "$edge_pid" 2>/dev/null || true
    wait "$edge_pid" 2>/dev/null || true
  fi
  rm -rf "$work_dir"
}
trap cleanup EXIT

print_edge_log() {
  echo "---- resident-registration CLI log (last 160 lines) ----" >&2
  if [[ -f "$edge_log" ]]; then
    tail -n 160 "$edge_log" >&2 || true
  else
    echo "Edge Function CLI log file is missing." >&2
  fi

  if [[ -f "$work_dir/edge-runtime-docker.log" ]]; then
    echo "---- live Edge Runtime Docker log capture (last 300 lines) ----" >&2
    tail -n 300 "$work_dir/edge-runtime-docker.log" >&2 || true
  fi
  if [[ -n "$edge_pid" ]]; then
    if kill -0 "$edge_pid" 2>/dev/null; then
      echo "Edge Function CLI process is still running (PID $edge_pid)." >&2
      ps -o pid,ppid,stat,etime,args -p "$edge_pid" >&2 || true
    else
      echo "Edge Function CLI process exited (PID $edge_pid)." >&2
      if wait "$edge_pid" 2>/dev/null; then
        edge_exit_code=0
      else
        edge_exit_code=$?
      fi
      echo "Edge Function CLI exit code: $edge_exit_code" >&2
    fi
  fi

  # Include all Supabase container names/statuses because CLI/runtime naming
  # may change between Supabase CLI versions.
  if command -v docker >/dev/null 2>&1; then
    echo "---- Supabase Docker containers ----" >&2
    docker ps -a --no-trunc --format '{{.ID}} {{.Names}} {{.Status}}' |
      grep -Ei 'supabase|edge.?runtime|functions' >&2 || true
    while IFS= read -r container_id; do
      [[ -n "$container_id" ]] || continue
      echo "---- Docker logs: $container_id (last 160 lines) ----" >&2
      docker logs --tail 160 "$container_id" 2>&1 >&2 || true
    done < <(docker ps -a --no-trunc --format '{{.ID}} {{.Names}}' |
      awk 'tolower($0) ~ /edge.?runtime|functions/ {print $1}' || true)
  fi
}

# The Supabase CLI injects SUPABASE_URL, SUPABASE_ANON_KEY and
# SUPABASE_SERVICE_ROLE_KEY into the local Edge Runtime automatically.
# Do not pass those reserved SUPABASE_* names through --env-file: the CLI
# explicitly rejects them and a successful OPTIONS response can be a Kong
# preflight response even while the function upstream is unavailable.

# The seed fixture defines this 32-character key deterministically for Block A / Floor 1 / Unit 1.
unit_key="$(printf '%s' 'MAPLE-UNIT:A:1:1' | sha256sum | cut -c1-32)"
expected_unit_id="$(psql "$DATABASE_URL" -X -A -t -q -v ON_ERROR_STOP=1 \
  -c "select residential_units_id::text from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1' and is_active")"
if [[ -z "$expected_unit_id" ]]; then
  echo "Seeded target Unit MAPLE RESIDENCES - BLOCK A / F1-U1 is missing." >&2
  exit 1
fi

key_count="$(psql "$DATABASE_URL" -X -A -t -q -v ON_ERROR_STOP=1 \
  -v unit_id="$expected_unit_id" -v unit_key="$unit_key" <<'SQL'
select count(*)
from app_private.registration_access_keys
where residential_units_id = :'unit_id'::uuid
  and key_value = :'unit_key'
  and is_active;
SQL
)"
if [[ "$key_count" != "1" ]]; then
  echo "Expected exactly one active seeded Unit Access Key for the registration fixture." >&2
  exit 1
fi

# Stage-by-stage service preflight. This deliberately bypasses the Edge Function
# so Auth, Profile/PostgREST, Membership RPC and password Session can be
# confirmed independently before the HTTP registration path is exercised.
stage_run_id="\${GITHUB_RUN_ID:-local-$(date +%s)-$}"
stage_attempt="\${GITHUB_RUN_ATTEMPT:-1}"
stage_email="ci.stage-probe.\${stage_run_id}.\${stage_attempt}@cvpms.test"
stage_password='CVPMS-Register-Test-2026#'
stage_user_id=""

stage_request() {
  local label="$1"
  local method="$2"
  local url="$3"
  local key="$4"
  local body="$5"
  local output="$6"
  local prefer="\${7:-}"
  local status
  local -a headers
  headers=(-H "apikey: $key" -H "Authorization: Bearer $key" -H "Content-Type: application/json")
  if [[ -n "$prefer" ]]; then headers+=(-H "Prefer: $prefer"); fi
  status="$(curl --silent --show-error --max-time 30 \
    --output "$output" --write-out '%{http_code}' \
    -X "$method" "\${headers[@]}" --data "$body" "$url")"
  echo "Registration stage probe [$label]: HTTP $status" >&2
  if [[ "$status" != 2* ]]; then
    jq '{code,error,error_code,message,msg,hint,details}' "$output" >&2 2>/dev/null || cat "$output" >&2
    return 1
  fi
  return 0
}

# A. Auth Admin createUser
stage_auth_payload="$(jq -n --arg email "$stage_email" --arg password "$stage_password" \
  '{email:$email,password:$password,email_confirm:true,user_metadata:{full_name:"CI Stage Probe",phone:"012-555-0198"}}')"
stage_request "Auth.createUser" POST "$SUPABASE_URL/auth/v1/admin/users" \
  "$SUPABASE_SERVICE_ROLE_KEY" "$stage_auth_payload" "$work_dir/stage-auth.json"
stage_user_id="$(jq -er '.id' "$work_dir/stage-auth.json")"
echo "Registration stage probe [Auth.createUser]: user created (id recorded, not printed)." >&2

# B. Profile upsert via PostgREST, using the same payload and conflict key as the Edge Function.
stage_profile_payload="$(jq -n --arg id "$stage_user_id" \
  '{id:$id,full_name:"CI Stage Probe",phone:"012-555-0198",app_role:"resident",account_status:"active"}')"
stage_request "Profile.upsert" POST \
  "$SUPABASE_URL/rest/v1/profiles?on_conflict=id" "$SUPABASE_SERVICE_ROLE_KEY" \
  "$stage_profile_payload" "$work_dir/stage-profile.json" "resolution=merge-duplicates,return=representation"
if ! jq -e --arg id "$stage_user_id" \
  'length == 1 and .[0].id == $id and .[0].app_role == "resident" and .[0].account_status == "active"' \
  "$work_dir/stage-profile.json" >/dev/null; then
  echo "Registration stage probe [Profile.upsert]: response did not contain the expected active Resident profile." >&2
  jq . "$work_dir/stage-profile.json" >&2 || true
  exit 1
fi
echo "Registration stage probe [Profile.upsert]: active Resident profile confirmed." >&2

# C. Membership assignment RPC
stage_membership_payload="$(jq -n --arg user_id "$stage_user_id" --arg unit_id "$expected_unit_id" \
  '{p_user_id:$user_id,p_residential_units_id:$unit_id}')"
stage_request "Membership RPC" POST \
  "$SUPABASE_URL/rest/v1/rpc/resident_assign_unit_after_registration" \
  "$SUPABASE_SERVICE_ROLE_KEY" "$stage_membership_payload" "$work_dir/stage-membership.json"
stage_membership_state="$(psql "$DATABASE_URL" -X -A -t -q -v ON_ERROR_STOP=1 \
  -v user_id="$stage_user_id" -v unit_id="$expected_unit_id" <<'SQL'
select case when exists (
  select 1 from public.profiles p
  join public.unit_memberships m on m.profiles_id = p.profiles_id
  where p.id = :'user_id'::uuid
    and m.residential_units_id = :'unit_id'::uuid
    and m.is_active
) then 'ok' else 'missing_active_membership' end;
SQL
)"
if [[ "$stage_membership_state" != "ok" ]]; then
  echo "Registration stage probe [Membership RPC]: RPC returned success but active membership is missing ($stage_membership_state)." >&2
  exit 1
fi
echo "Registration stage probe [Membership RPC]: active Unit membership confirmed." >&2

# D. Password Session creation with the public/publishable key
stage_session_payload="$(jq -n --arg email "$stage_email" --arg password "$stage_password" \
  '{email:$email,password:$password}')"
stage_request "Session.password grant" POST \
  "$SUPABASE_URL/auth/v1/token?grant_type=password" "$SUPABASE_ANON_KEY" \
  "$stage_session_payload" "$work_dir/stage-session.json"
if ! jq -e '.access_token|type == "string" and length > 0' "$work_dir/stage-session.json" >/dev/null ||
   ! jq -e '.refresh_token|type == "string" and length > 0' "$work_dir/stage-session.json" >/dev/null; then
  echo "Registration stage probe [Session.password grant]: access/refresh token missing." >&2
  jq '{error,error_code,message}' "$work_dir/stage-session.json" >&2 || true
  exit 1
fi
echo "Registration stage probe [Session.password grant]: access and refresh tokens confirmed." >&2

# Remove the probe identity before the actual Edge Function registration test.
curl --silent --show-error --max-time 20 --fail-with-body \
  -X DELETE -H "apikey: $SUPABASE_SERVICE_ROLE_KEY" \
  -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" \
  "$SUPABASE_URL/auth/v1/admin/users/$stage_user_id" >/dev/null
stage_user_id=""
echo "Registration stage probes passed independently: Auth -> Profile -> Membership RPC -> Session." >&2


# Exercise the exact rate-limit RPC through PostgREST with the service-role
# credential before starting Deno. This separates database/RPC issues from
# Edge Runtime networking and environment-variable issues.
rpc_nonce="${GITHUB_RUN_ID:-local-$(date +%s)-$}:${GITHUB_RUN_ATTEMPT:-1}"
rpc_fingerprint="$(printf '%s' "$SUPABASE_SERVICE_ROLE_KEY:$rpc_nonce:203.0.113.20" | sha256sum | cut -c1-64)"
rpc_payload="$(jq -n --arg fingerprint "$rpc_fingerprint" \
  '{p_ip_fingerprint:$fingerprint,p_max_attempts:1,p_window_seconds:900}')"
rpc_status="$(curl --silent --show-error --max-time 20 \
  --output "$work_dir/rate-limit-rpc.json" \
  --write-out '%{http_code}' \
  -X POST \
  -H "apikey: $SUPABASE_SERVICE_ROLE_KEY" \
  -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" \
  -H "Content-Type: application/json" \
  --data "$rpc_payload" \
  "$SUPABASE_URL/rest/v1/rpc/consume_unit_access_key_attempt")"
if [[ "$rpc_status" != "200" ]] || ! jq -e '. == true' "$work_dir/rate-limit-rpc.json" >/dev/null; then
  echo "Service-role rate-limit RPC preflight failed (HTTP $rpc_status)." >&2
  jq . "$work_dir/rate-limit-rpc.json" >&2 || true
  exit 1
fi

supabase functions serve resident-registration --debug >"$edge_log" 2>&1 &
edge_pid="$!"
docker logs --follow --since 3m --timestamps supabase_edge_runtime_kungburtizbyaxiifkck >"$work_dir/edge-runtime-docker.log" 2>&1 &
edge_log_capture_pid="$!"

# OPTIONS may be answered by Kong even when the Edge Function upstream is
# missing. Probe the actual Deno handler with an intentionally unknown action;
# its stable 400 response proves the function is serving without consuming a
# Unit Access Key rate-limit attempt.
probe_payload='{"action":"__cvpms_readiness_probe__"}'
ready=0
for attempt in $(seq 1 60); do
  if ! kill -0 "$edge_pid" 2>/dev/null; then
    echo "Resident registration Edge Function CLI exited before the handler became ready." >&2
    print_edge_log
    exit 1
  fi

  probe_status="$(curl --silent --show-error --max-time 3 \
    --output "$work_dir/readiness.json" \
    --write-out '%{http_code}' \
    -X POST \
    -H "apikey: $SUPABASE_ANON_KEY" \
    -H "Authorization: Bearer $SUPABASE_ANON_KEY" \
    -H "Content-Type: application/json" \
    --data "$probe_payload" \
    "$SUPABASE_URL/functions/v1/resident-registration" 2>/dev/null || true)"

  if [[ "$probe_status" == "400" ]] && jq -e \
    '.success == false and .message == "Unknown registration action."' \
    "$work_dir/readiness.json" >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 2
done
if [[ "$ready" != "1" ]]; then
  echo "Resident registration Edge Function handler did not become ready." >&2
  echo "Last readiness HTTP status: ${probe_status:-none}" >&2
  jq . "$work_dir/readiness.json" >&2 2>/dev/null || true
  print_edge_log
  exit 1
fi

post_json() {
  local payload="$1"
  local output="$2"
  curl --silent --show-error --max-time 45 \
    --output "$output" \
    --write-out '%{http_code}' \
    -X POST \
    -H "apikey: $SUPABASE_ANON_KEY" \
    -H "Authorization: Bearer $SUPABASE_ANON_KEY" \
    -H "Content-Type: application/json" \
    -H "cf-connecting-ip: 203.0.113.19" \
    --data "$payload" \
    "$SUPABASE_URL/functions/v1/resident-registration"
}

# 1. Verify that the real HTTP resolver validates a seeded key and returns the correct Unit.
resolve_payload="$(jq -n --arg key "$unit_key" '{action:"resolve_unit",unit_access_key:$key}')"
http_status="$(post_json "$resolve_payload" "$resolve_response")"
if [[ "$http_status" != "200" ]] || ! jq -e \
  --arg unit_id "$expected_unit_id" \
  '.success == true and .data.residential_units_id == $unit_id and
   .data.block_name == "MAPLE RESIDENCES - BLOCK A" and
   .data.unit_number == "F1-U1"' "$resolve_response" >/dev/null; then
  echo "Valid Unit Access Key did not resolve to the expected Unit (HTTP $http_status)." >&2
  jq 'del(.data.access,.data.refresh)' "$resolve_response" >&2 || true
  print_edge_log
  exit 1
fi

# 2. Verify that an unknown key is rejected with the stable application error code.
invalid_payload="$(jq -n '{action:"resolve_unit",unit_access_key:"00000000000000000000000000000000"}')"
http_status="$(post_json "$invalid_payload" "$invalid_response")"
if [[ "$http_status" != "403" ]] || ! jq -e \
  '.success == false and .code == "invalid_unit_access_key"' "$invalid_response" >/dev/null; then
  echo "Invalid Unit Access Key did not return invalid_unit_access_key (HTTP $http_status)." >&2
  jq '{success,code,message}' "$invalid_response" >&2 || true
  print_edge_log
  exit 1
fi

# 3. Register a real disposable Auth identity through the HTTP Edge Function.
run_id="${GITHUB_RUN_ID:-local-$(date +%s)-$$}"
run_attempt="${GITHUB_RUN_ATTEMPT:-1}"
email="ci.registration.${run_id}.${run_attempt}@cvpms.test"
password='CVPMS-Register-Test-2026#'
register_payload="$(jq -n \
  --arg email "$email" \
  --arg password "$password" \
  --arg key "$unit_key" \
  '{action:"register",email:$email,password:$password,confirm_password:$password,
    full_name:"CI Registration Probe",phone:"012-555-0199",unit_access_key:$key}')"

http_status="$(post_json "$register_payload" "$register_response")"
if [[ "$http_status" != "200" ]] || ! jq -e \
  '.success == true and (.data.user_id | type == "string") and
   (.data.access | type == "string" and length > 0) and
   (.data.refresh | type == "string" and length > 0)' "$register_response" >/dev/null; then
  echo "Resident registration did not complete successfully (HTTP $http_status)." >&2
  jq '{success,code,message,unit:.data.unit}' "$register_response" >&2 || true
  print_edge_log
  exit 1
fi

created_user_id="$(jq -er '.data.user_id' "$register_response")"
access_token="$(jq -er '.data.access' "$register_response")"

# 4. Verify that the returned session authenticates as the newly registered user.
auth_status="$(curl --silent --show-error --max-time 20 \
  --output "$auth_response" \
  --write-out '%{http_code}' \
  -H "apikey: $SUPABASE_ANON_KEY" \
  -H "Authorization: Bearer $access_token" \
  "$SUPABASE_URL/auth/v1/user")"
if [[ "$auth_status" != "200" ]] || ! jq -e \
  --arg user_id "$created_user_id" --arg email "$email" \
  '.id == $user_id and (.email | ascii_downcase) == ($email | ascii_downcase)' \
  "$auth_response" >/dev/null; then
  echo "Returned registration session did not authenticate as the new user (HTTP $auth_status)." >&2
  jq '{id,email}' "$auth_response" >&2 || true
  exit 1
fi

# 5. Verify the actual database rows: active Resident profile + exactly one active membership in the resolved Unit.
db_result="$(psql "$DATABASE_URL" -X -A -t -q -v ON_ERROR_STOP=1 \
  -v user_id="$created_user_id" -v unit_id="$expected_unit_id" -v email="$email" <<'SQL'
select case when
  exists (
    select 1
    from auth.users u
    join public.profiles p on p.id = u.id
    where u.id = :'user_id'::uuid
      and lower(u.email) = lower(:'email')
      and p.app_role = 'resident'
      and p.account_status = 'active'
  )
  and exists (
    select 1
    from public.profiles p
    join public.unit_memberships m on m.profiles_id = p.profiles_id
    where p.id = :'user_id'::uuid
      and m.residential_units_id = :'unit_id'::uuid
      and m.is_active
  )
  and (
    select count(*)
    from public.profiles p
    join public.unit_memberships m on m.profiles_id = p.profiles_id
    where p.id = :'user_id'::uuid and m.is_active
  ) = 1
then 'ok' else 'registration_database_state_invalid' end;
SQL
)"
if [[ "$db_result" != "ok" ]]; then
  echo "Auth/Profile/UnitMembership state does not match the successful registration response: $db_result" >&2
  exit 1
fi

# 6. Verify duplicate registration is rejected rather than creating a second identity.
http_status="$(post_json "$register_payload" "$duplicate_response")"
if [[ "$http_status" != "409" ]] || ! jq -e \
  '.success == false and .code == "account_already_exists"' "$duplicate_response" >/dev/null; then
  echo "Duplicate registration did not return account_already_exists (HTTP $http_status)." >&2
  jq '{success,code,message}' "$duplicate_response" >&2 || true
  exit 1
fi

echo "Resident registration HTTP integration passed:"
echo "  - valid and invalid Unit Access Key resolution"
echo "  - Auth user creation and confirmed password session"
echo "  - active Resident profile and exactly one active Unit membership"
echo "  - duplicate-email rejection"
echo "  - disposable Auth user cleanup is scheduled on exit"
