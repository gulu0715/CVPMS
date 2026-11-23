# Supabase Migration History

## Source and hosted database baselines

The migration tree contains a recovered cumulative baseline for clean local CI plus forward migrations. The baseline `20261110140722_cvpms_core_schema_and_rls.sql` reconstructs the cumulative schema for isolated local CI; it is **not** the original hosted Production SQL and must not be pushed to an already-provisioned database.

## Production history comparison (2026-11-23)

The first read-only Production snapshot contained 38 migration rows. The comparison found:
- all source migration names were represented;
- two duplicated migration-name pairs, where each duplicate pair had identical SQL statement SHA-256;
- eight timestamp-mismatched migration names; seven source bodies matched the hosted recorded statements exactly after trimming, and the remaining RLS migration differed only by comments/whitespace while retaining the same two DDL statements;
- the original recovered schema baseline must not be treated as the live historical SQL.

The complete initial 38-row snapshot is [PRODUCTION_MIGRATION_HISTORY_2026-11-23.md](backups/PRODUCTION_MIGRATION_HISTORY_2026-11-23.md).

## New Resident block / Unit QR migration

The forward migration `20261123120000_protect_resident_blocks_and_inactive_unit_visitor_passes.sql` was applied to hosted Production on 2026-11-23. The Supabase migration tool recorded it as hosted version `20261123112100` with one SQL statement and SHA-256:

`4c3c7ec1d72c0c2abcd461410e8b6314c6b25cc7007b4c68ec42bc246ce64aa4`

The hosted function/policy checks returned true for active Resident membership checks, Guard QR Unit-active validation, Resident cancellation checks, Unit deactivation invalidation and the Resident notification policies. This introduces one additional timestamp mismatch that must be included in the history repair. The post-deployment record is [PRODUCTION_MIGRATION_HISTORY_2026-11-23-POST-DEPLOY.md](backups/PRODUCTION_MIGRATION_HISTORY_2026-11-23-POST-DEPLOY.md).

## Exact metadata-only repair plan

Mark these eleven hosted versions reverted:

`20261119043905 20261119063020 20261119063028 20261119094505 20261119094523 20261119131002 20261122105115 20261122115720 20261122120211 20261122120608 20261123112100`

Then mark these nine source-controlled canonical versions applied:

`20261119130000 20261119150000 20261119160000 20261119190000 20261122110000 20261122123000 20261122125500 20261122132000 20261123120000`

A guarded script is provided at `scripts/reconcile_supabase_migration_history.sh`. It captures the live list before and after, verifies all eleven old versions and nine source files exist, and uses the supported Supabase CLI `migration repair` metadata operation. It has **not** been executed from this environment. Do not claim Production migration history is reconciled until the script's before/after output confirms it.

This history-only operation does not execute or reverse migration SQL. Do not directly `DELETE` or `INSERT` rows in `supabase_migrations.schema_migrations` using SQL.

## Validation rules

- Clean CI rebuilds the local database from committed source migrations with `supabase db reset`.
- Keep Production-only data and real user records out of local seed migration files.
- Apply Production schema changes with forward migrations.
- Compare Production's hosted migration history to Git after each deploy.
- Run pgTAP, `supabase db lint --level error` and Android tests on the exact commit.
- Do not infer that a timestamp mismatch means SQL failed; compare the stored statement and live schema.
