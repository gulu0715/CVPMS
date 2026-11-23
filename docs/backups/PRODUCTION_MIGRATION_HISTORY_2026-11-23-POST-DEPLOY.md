# Production Migration History Addendum — 2026-11-23

Project ref: `kungburtizbyaxiifkck`  
Migration applied: `protect_resident_blocks_and_inactive_unit_visitor_passes`  
Git source version: `20261123120000`  
Hosted recorded version: `20261123112100`  
SQL statement count: `1`  
SHA-256 of hosted recorded statement: `4c3c7ec1d72c0c2abcd461410e8b6314c6b25cc7007b4c68ec42bc246ce64aa4`

The migration was applied through the Supabase migration operation from the exact SQL file in Git. The operation recorded a hosted timestamp based on its execution time rather than the source filename timestamp. The RLS/function state was read back and verified after application.

The live history therefore contains the original 38-row snapshot plus this new record (**39 rows** before history repair). The repair script now includes:
- hosted version `20261123112100` in the `reverted` list;
- Git version `20261123120000` in the canonical `applied` list.

This addendum supplements, and does not overwrite, the pre-deployment 38-row snapshot.
