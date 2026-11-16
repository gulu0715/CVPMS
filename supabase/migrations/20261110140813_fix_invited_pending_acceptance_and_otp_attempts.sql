-- Historical migration marker: fix_invited_pending_acceptance_and_otp_attempts.
-- Its cumulative schema changes are included in the reconstructed local baseline
-- 20261110140722_cvpms_core_schema_and_rls.sql because the original SQL was not
-- preserved in Git. Hosted Supabase already records this version as applied.
select 1;
