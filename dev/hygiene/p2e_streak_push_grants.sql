-- Grants for 20261205120000 + 20261205121000, own connection: the migrations are inlined at @@MIGRATION@@ and the
-- first call to each function in this session is the unprivileged one (CLAUDE.md, Testing permissions). Aborts at the end.
BEGIN;
-- @@MIGRATION@@
DO $g$
DECLARE r text[] := '{}'; n text; fn text; u uuid := '81f83cdb-e09b-4f1f-8045-afa0d3d2181e';  -- onboard_check1, test account
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  FOREACH fn IN ARRAY ARRAY['public._reconcile_streaks(NULL)', 'public.reconcile_stale_streaks()',
                            'public._notify_streak_reset(NULL, NULL, NULL)'] LOOP
    BEGIN EXECUTE 'SELECT ' || fn; n := 'no error';
    EXCEPTION WHEN OTHERS THEN n := SQLSTATE || ' ' || SQLERRM; END;
    r := r || (CASE WHEN n LIKE '42501%' THEN 'PASS ' ELSE 'FAIL ' END || 'authenticated cannot execute ' || fn || ' -> ' || n);
  END LOOP;
  BEGIN n := public.reconcile_my_streaks()::text;
  EXCEPTION WHEN OTHERS THEN n := SQLSTATE || ' ' || SQLERRM; END;
  r := r || (CASE WHEN n LIKE '{"reset_count": %}' THEN 'PASS ' ELSE 'FAIL ' END || 'authenticated reconcile_my_streaks answers -> ' || n);
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  SET LOCAL ROLE anon;
  BEGIN n := public.reconcile_my_streaks()::text;
  EXCEPTION WHEN OTHERS THEN n := SQLSTATE || ' ' || SQLERRM; END;
  r := r || (CASE WHEN n LIKE '42501%' THEN 'PASS ' ELSE 'FAIL ' END || 'anon cannot execute reconcile_my_streaks -> ' || n);
  RESET ROLE;
  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$g$;
ROLLBACK;
