# Supabase Migration History

## Current architecture

The migration tree contains a recovered cumulative baseline for clean local CI plus forward migrations. The baseline `20261110140722_cvpms_core_schema_and_rls.sql` is **not** the original Production SQL; it reconstructs the cumulative schema from catalog metadata and function definitions. Never push that baseline to an already-provisioned Production database.

## Production history snapshot and reconciliation

The live Production ledger was reviewed on 2026-11-23. It contained 38 records and every source migration name was represented, but eight migrations had timestamp mismatches and two names each appeared twice. The exact pre-repair versions, names, statement counts and SHA-256 statement fingerprints are preserved in [PRODUCTION_MIGRATION_HISTORY_2026-11-23.md](backups/PRODUCTION_MIGRATION_HISTORY_2026-11-23.md).

The SQL statements were compared against their source files:
- Seven of the eight mismatched migration bodies matched exactly after trimming outer whitespace.
- `lock_down_unit_access_key_rate_limits_rls` had the same RLS enablement and table comment statements; only comments and whitespace differed.
- Both pairs of duplicate rows had identical SQL SHA-256 values.
- The two duplicate registrations are history duplicates, not evidence that business SQL ran twice with different content.
- The old documentation entry `20261122150000` did not exist in the live migration ledger or source tree; the current cleanup migration is `20261122065416_retire_household_invitation_primary_member_model.sql`.

A guarded script is provided at `scripts/reconcile_supabase_migration_history.sh`. It captures the live list, checks all expected old versions, verifies canonical local migration files exist, then uses the supported Supabase CLI v3 `migration repair` operation to reconcile history metadata. It does not run or reverse SQL. Keep both before/after CLI snapshots under `.cvpms-migration-backups/`.

**Important:** Do not directly `DELETE` or `INSERT` rows in `supabase_migrations.schema_migrations` with SQL. Use the CLI repair flow after reviewing the committed backup and exact version plan. For a future schema change, create a new forward migration and apply that migration separately.

## Migration validation rules

- Clean CI rebuilds the local database from committed migrations using `supabase db reset`.
- Keep Production-only data and user history out of local seed migration files.
- Before a Production migration is applied, review its forward-only SQL and expected effects.
- After deployment, compare the source migration name/version against `supabase migration list --remote`.
- Run pgTAP and `supabase db lint --level error` on the isolated local database.
- Do not infer that a history mismatch means a SQL migration failed; compare the recorded statements and live schema first.
