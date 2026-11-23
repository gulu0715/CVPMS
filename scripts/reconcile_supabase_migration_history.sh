#!/usr/bin/env bash
set -euo pipefail

PROJECT_REF="${SUPABASE_PROJECT_REF:-kungburtizbyaxiifkck}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! command -v supabase >/dev/null 2>&1; then
  echo "Supabase CLI is required. Install CLI v3.1.0 or newer and authenticate first." >&2
  exit 1
fi

OLD_VERSIONS=(
  20261119043905
  20261119063020
  20261119063028
  20261119094505
  20261119094523
  20261119131002
  20261122105115
  20261122115720
  20261122120211
  20261122120608
  20261123112100
)

CANONICAL_VERSIONS=(
  20261119130000
  20261119150000
  20261119160000
  20261119190000
  20261122110000
  20261122123000
  20261122125500
  20261122132000
  20261123120000
)

# Do not continue unless every canonical source migration is present.
for version in "${CANONICAL_VERSIONS[@]}"; do
  matches=(supabase/migrations/"${version}"_*.sql)
  if [[ ! -f "${matches[0]}" ]]; then
    echo "Missing source migration for ${version}; refusing to repair." >&2
    exit 1
  fi
done

BACKUP_DIR="$ROOT/.cvpms-migration-backups"
mkdir -p "$BACKUP_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
BEFORE="$BACKUP_DIR/${PROJECT_REF}-before-${STAMP}.txt"
AFTER="$BACKUP_DIR/${PROJECT_REF}-after-${STAMP}.txt"

echo "Capturing Production migration list before changes..."
supabase migration list --remote="$PROJECT_REF" | tee "$BEFORE"

# Preflight: all ten known legacy versions must still be present remotely.
for version in "${OLD_VERSIONS[@]}"; do
  if ! grep -Fq "$version" "$BEFORE"; then
    echo "Expected legacy version $version was not found in the remote snapshot; refusing to repair." >&2
    echo "Review $BEFORE and reconcile manually." >&2
    exit 1
  fi
done

echo "Removing only the ten confirmed incorrect/duplicate history versions..."
supabase migration repair "${OLD_VERSIONS[@]}" --status reverted --yes --remote="$PROJECT_REF"

echo "Registering the eight source-controlled canonical versions as applied..."
supabase migration repair "${CANONICAL_VERSIONS[@]}" --status applied --yes --remote="$PROJECT_REF"

echo "Capturing and verifying the resulting Production migration list..."
supabase migration list --remote="$PROJECT_REF" | tee "$AFTER"

for version in "${OLD_VERSIONS[@]}"; do
  if grep -Fq "$version" "$AFTER"; then
    echo "Legacy version $version is still present; inspect $AFTER." >&2
    exit 1
  fi
done

echo "Migration history reconciliation completed."
echo "Before snapshot: $BEFORE"
echo "After snapshot:  $AFTER"
echo "This script does not execute migration SQL; it repairs history metadata only."
