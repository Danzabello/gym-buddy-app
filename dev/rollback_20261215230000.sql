-- Rollback for supabase/migrations/20261215230000_invites_create_through_rpc_only.sql. NOT a migration: it lives in
-- dev/ so `supabase db push` never runs it. Puts back the grants and the INSERT policy as they were on live on
-- 2026-12-15 (policy text from pg_policies). Safe to run twice.
-- After running it: supabase migration repair --status reverted is NOT the next step (CLAUDE.md: never revert existing
-- versions); ask the owner how the history should record it.
--
-- Check before and after (read-only). Compare as a sorted set, because a re-grant can reorder relacl:
--   SELECT string_agg(r.rolname || ':' || a.privilege_type, ',' ORDER BY r.rolname, a.privilege_type)
--   FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) a JOIN pg_roles r ON r.oid = a.grantee
--   WHERE c.oid = 'public.invites'::regclass AND r.rolname IN ('anon', 'authenticated');
--     migration applied: authenticated:SELECT
--     rolled back:       anon:SELECT,authenticated:INSERT,authenticated:SELECT
--   SELECT string_agg(policyname || ' ' || cmd, '; ' ORDER BY policyname) FROM pg_policies
--   WHERE schemaname = 'public' AND tablename = 'invites';
--     migration applied: Users can view own invites SELECT
--     rolled back:       Users can create own invites INSERT; Users can view own invites SELECT
--   Function bodies are not touched by either file; the six md5 values in the migration header must not change.
SET LOCAL lock_timeout = '3s';

GRANT SELECT, INSERT ON public.invites TO authenticated;
GRANT SELECT ON public.invites TO anon;

DROP POLICY IF EXISTS "Users can create own invites" ON public.invites;
CREATE POLICY "Users can create own invites" ON public.invites
  AS PERMISSIVE FOR INSERT TO public
  WITH CHECK ((( SELECT auth.uid() AS uid) = inviter_id));
