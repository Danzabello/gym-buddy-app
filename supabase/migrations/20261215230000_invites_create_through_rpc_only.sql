-- Remove direct INSERT on invites from signed-in users; invites are created through create_invite. NOT APPLIED: the
-- owner applies it (CLAUDE.md, Migrations).
-- Rollback: dev/rollback_20261215230000.sql. Test: dev/invites/invite_grants_test.sql. Suite: G9.27, G9.28.
-- Every write to invites goes through SECURITY DEFINER functions owned by postgres (create_invite, accept_invite,
-- block_buddy, remove_friend), which do not need the client grants. The app reads invites as authenticated (the
-- onboarding resume read, own rows only by RLS), so authenticated keeps SELECT. anon has no use for the table.
-- The INSERT policy goes too, so with RLS on a client insert stays refused even if a broad grant is added later.
-- No function changes. md5(pg_get_functiondef) of the six functions that touch invites, unchanged by this file:
--   _fulfil_invite_reward 48de02bfc586b8a1fd89d2d904d5d49a, accept_invite bfec0da4c1775986a3eedc88fa474583,
--   block_buddy 81c6e1c210d71c774b0bee70f12dd954, create_invite d8365d0ed3733bef1c060e270362ff6f,
--   create_invite_team ee4263291996c677fb29045ed0384641, remove_friend 86e1508f537addaefb636170b9373032.
-- Table privileges before (live, 2026-12-15): anon SELECT; authenticated SELECT, INSERT. After: authenticated SELECT.
SET LOCAL lock_timeout = '3s';

REVOKE INSERT ON public.invites FROM authenticated;
REVOKE ALL ON public.invites FROM anon;
REVOKE ALL ON public.invites FROM PUBLIC;

DROP POLICY IF EXISTS "Users can create own invites" ON public.invites;
