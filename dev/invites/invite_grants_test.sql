-- Test for supabase/migrations/20261215230000_invites_create_through_rpc_only.sql.
-- Lines marked [fix] FAIL before the migration and PASS after it. Every other line PASSES in both states.
-- Run ONLY on a local Supabase loaded with a live schema dump (recipe: dev/audits/chat_phase4_db_report.md §4.1):
--   docker exec -i <db container> psql -U postgres -d postgres < dev/invites/invite_grants_test.sql
-- The local stack must carry live's grants: after loading the dump, clear the default anon/authenticated grants and
-- replay the dump's GRANT lines. G0 FAILS when the invites grants are neither the before nor the after state.
-- The first statement refuses a database with more than 10 profiles. Nothing persists: the last block ends in a RAISE
-- that carries the results. _send_push is stubbed, so no push is sent.
-- Pairs are made the way the app does it (create_invite, accept_invite, create_invite_team), then given workouts,
-- workout history, check-ins and streak events. Role checks run as dynamic SQL under SET LOCAL ROLE (pg_temp.u), so no
-- cached plan from a privileged call can make them pass; re-run F1 and F3 in a new session for extra certainty.
BEGIN;

DO $$ BEGIN
  IF (SELECT count(*) FROM public.user_profiles) > 10 THEN
    RAISE EXCEPTION 'refusing to run: this is not an empty local database';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                             p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$ BEGIN RETURN true; END $f$;

CREATE FUNCTION pg_temp.usr() RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid := gen_random_uuid(); n text := 'zzinv_' || left(replace(v::text, '-', ''), 12);
BEGIN
  INSERT INTO auth.users (id, email, created_at) VALUES (v, n || '@example.invalid', now());
  INSERT INTO public.user_profiles (id, age, username, display_name) VALUES (v, 30, n, 'Invite Test');
  RETURN v;
END $$;
-- Run SQL as a user. A SELECT returns its value, a write 'ok <rows>', a refusal 'ERR:<sqlstate> <message>'.
CREATE FUNCTION pg_temp.u(p_uid uuid, p_sql text, p_role text DEFAULT 'authenticated') RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text; k bigint;
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN p_uid IS NULL THEN json_build_object('role', p_role) ELSE json_build_object('sub', p_uid, 'role', p_role) END::text, true);
  BEGIN
    EXECUTE format('SET LOCAL ROLE %I', p_role);
    IF p_sql LIKE 'SELECT%' THEN
      EXECUTE p_sql INTO r;
    ELSE
      EXECUTE p_sql;
      GET DIAGNOSTICS k = ROW_COUNT;
      r := 'ok ' || k;
    END IF;
    RESET ROLE;
  EXCEPTION WHEN OTHERS THEN
    r := 'ERR:' || SQLSTATE || ' ' || SQLERRM;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN r;
END $f$;
CREATE FUNCTION pg_temp.ok(p_t text, p_ok boolean, p_info text DEFAULT '') RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN coalesce(p_ok, false) THEN 'PASS ' ELSE 'FAIL ' END || p_t || ' -> ' || coalesce(p_info, 'NULL') $$;
CREATE FUNCTION pg_temp.is(p_t text, p_got text, p_want text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.ok(p_t, p_got IS NOT DISTINCT FROM p_want, 'got ' || coalesce(p_got, 'NULL')
         || CASE WHEN p_got IS DISTINCT FROM p_want THEN ', want ' || coalesce(p_want, 'NULL') ELSE '' END) $$;

-- The app's calls. x is the inviter, y the one who accepts.
CREATE FUNCTION pg_temp.link(x uuid) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.u(x, format('SELECT public.create_invite(%L)', x)) $$;
CREATE FUNCTION pg_temp.accept(y uuid, p_code text) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.u(y, format('SELECT public.accept_invite(%L)::text', p_code)) $$;
CREATE FUNCTION pg_temp.team(x uuid, y uuid) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.u(y, format('SELECT public.create_invite_team(%L, %L)::text', x, y)) $$;
-- The onboarding resume read (lib/onboarding/onboarding_resume.dart), as y.
CREATE FUNCTION pg_temp.resume(y uuid) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(y, format('SELECT inviter_id::text FROM public.invites WHERE accepted_by = %L AND status = ''accepted'' ORDER BY accepted_at DESC LIMIT 1', y)) $$;
-- A direct client insert into invites, as x.
CREATE FUNCTION pg_temp.direct(x uuid, p_cols text, p_vals text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(x, format('INSERT INTO public.invites (inviter_id, code%s) VALUES (%L, %L%s)', p_cols, x,
                             upper(left(md5(random()::text), 8)), p_vals)) $$;

-- What the pair has: accepted friendships / shared teams / check-ins / streak events / workouts / workout logs.
CREATE FUNCTION pg_temp.has(x uuid, y uuid) RETURNS text LANGUAGE sql AS $$
  WITH t AS (SELECT p.team_id FROM public.team_members p JOIN public.team_members q ON q.team_id = p.team_id WHERE p.user_id = x AND q.user_id = y)
  SELECT concat_ws('/',
    (SELECT count(*) FROM public.friendships WHERE status = 'accepted' AND ((user_id = x AND friend_id = y) OR (user_id = y AND friend_id = x))),
    (SELECT count(*) FROM t),
    (SELECT count(*) FROM public.daily_team_checkins c JOIN public.team_streaks s ON s.id = c.team_streak_id WHERE s.team_id IN (SELECT team_id FROM t)),
    (SELECT count(*) FROM public.streak_events WHERE team_id IN (SELECT team_id FROM t)),
    (SELECT count(*) FROM public.workouts WHERE (user_id = x AND buddy_id = y) OR (user_id = y AND buddy_id = x)),
    (SELECT count(*) FROM public.workout_logs WHERE team_id IN (SELECT team_id FROM t))) $$;

-- Gives a paired x and y the history a real pair has: a 3-day streak, check-ins on two days, streak events, workouts
-- and workout logs. The check-ins are written as the credit path writes them, so the reward trigger runs.
CREATE FUNCTION pg_temp.history(x uuid, y uuid, t uuid) RETURNS void LANGUAGE plpgsql AS $$
DECLARE s uuid;
BEGIN
  UPDATE public.team_streaks SET current_streak = 3, longest_streak = 3, last_workout_date = current_date - 1 WHERE team_id = t RETURNING id INTO s;
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time)
  SELECT s, u, d, now() FROM unnest(ARRAY[x, y]) u, unnest(ARRAY[current_date - 2, current_date - 1]) d;
  INSERT INTO public.streak_events (user_id, team_id, kind, lost_streak, missed_user_id) VALUES (x, t, 'friend', 4, y), (y, t, 'friend', 4, x);
  INSERT INTO public.workouts (user_id, buddy_id, workout_type, workout_date, workout_time, status, buddy_status, planned_duration_minutes, actual_duration_minutes)
  VALUES (x, y, 'Strength', current_date - 1, '10:00', 'completed', 'accepted', 45, 45), (y, x, 'Cardio', current_date + 2, '10:00', 'scheduled', 'pending', 60, NULL);
  INSERT INTO public.workout_logs (user_id, workout_date, workout_time, workout_name, workout_category, actual_duration_minutes, buddy_id, team_id)
  VALUES (x, current_date - 1, now(), 'zz log', 'Strength', 45, y, t), (y, current_date - 1, now(), 'zz log', 'Strength', 45, x, t);
END $$;

-- A pair made by link, with full history. has() is then 1/1/4/2/2/2.
CREATE FUNCTION pg_temp.pair(x uuid, y uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE t uuid;
BEGIN
  IF pg_temp.accept(y, pg_temp.link(x)) IS DISTINCT FROM x::text THEN RAISE EXCEPTION 'fixture: accept'; END IF;
  t := pg_temp.team(x, y)::uuid;
  PERFORM pg_temp.history(x, y, t);
  RETURN t;
END $$;

CREATE FUNCTION pg_temp.coins(p_u uuid, p_type text) RETURNS text LANGUAGE sql AS $$
  SELECT count(*) || '/' || coalesce(sum(amount), 0) FROM public.coin_transactions WHERE user_id = p_u AND transaction_type = p_type $$;

DO $suite$
DECLARE
  r text[] := ARRAY[]::text[];
  full_pair CONSTANT text := '1/1/4/2/2/2'; fresh CONSTANT text := '1/1/0/0/0/0';
  gone CONSTANT text := '0/0/0/0/2/0';   -- after a block or removal the workout rows are kept as history
  a uuid; b uuid; c uuid; d uuid; e uuid; t text; n text; v_code text; team uuid; state text; k int;
BEGIN
  -- G0. The invites grants are live's, before or after the migration.
  SELECT string_agg(ro.rolname || ':' || x.privilege_type, ',' ORDER BY ro.rolname, x.privilege_type) INTO state
  FROM pg_class cl CROSS JOIN LATERAL aclexplode(cl.relacl) x JOIN pg_roles ro ON ro.oid = x.grantee
  WHERE cl.oid = 'public.invites'::regclass AND ro.rolname IN ('anon', 'authenticated');
  r := r || pg_temp.ok('G0 invites grants are a known state', state IN ('anon:SELECT,authenticated:INSERT,authenticated:SELECT', 'authenticated:SELECT'),
                       CASE state WHEN 'authenticated:SELECT' THEN 'after: ' WHEN 'anon:SELECT,authenticated:INSERT,authenticated:SELECT' THEN 'before: ' ELSE 'unknown: ' END || coalesce(state, 'none'));

  a := pg_temp.usr(); b := pg_temp.usr(); c := pg_temp.usr();

  -- F. Direct client access.
  t := pg_temp.direct(a, '', '');
  r := r || pg_temp.ok('F1 [fix] authenticated direct INSERT of a pending invite -> 42501', t LIKE 'ERR:42501%', t);
  t := pg_temp.direct(a, ', status, accepted_by, accepted_at, created_at', format(', ''accepted'', %L, now(), now() - interval ''1 day''', b));
  r := r || pg_temp.ok('F2 [fix] authenticated direct INSERT of an accepted row -> 42501', t LIKE 'ERR:42501%', t);
  t := pg_temp.u(NULL, 'SELECT count(*)::text FROM public.invites', 'anon');
  r := r || pg_temp.ok('F3 [fix] anon SELECT invites -> 42501', t LIKE 'ERR:42501%', t);
  SELECT string_agg(x, ', ') INTO n FROM unnest(ARRAY[
    CASE WHEN has_table_privilege('authenticated', 'public.invites', 'INSERT') THEN 'authenticated INSERT' END,
    CASE WHEN has_any_column_privilege('authenticated', 'public.invites', 'INSERT') THEN 'authenticated column INSERT' END,
    CASE WHEN has_table_privilege('authenticated', 'public.invites', 'UPDATE') THEN 'authenticated UPDATE' END,
    CASE WHEN has_table_privilege('authenticated', 'public.invites', 'DELETE') THEN 'authenticated DELETE' END,
    CASE WHEN has_any_column_privilege('anon', 'public.invites', 'SELECT') THEN 'anon SELECT' END,
    CASE WHEN EXISTS (SELECT 1 FROM pg_class cl, aclexplode(cl.relacl) x WHERE cl.oid = 'public.invites'::regclass AND x.grantee = 0) THEN 'PUBLIC grant' END,
    CASE WHEN EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'invites' AND cmd IN ('INSERT', 'ALL')) THEN 'INSERT policy' END,
    CASE WHEN NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.invites'::regclass) THEN 'RLS off' END]) x;
  r := r || pg_temp.ok('F4 [fix] invites: no client INSERT, UPDATE or DELETE, nothing for anon or PUBLIC, no INSERT policy, RLS on', n IS NULL, coalesce(n, 'ok'));
  -- F5: d is paired with e through a real link and has two credited days; a's own rows naming d pay a nothing.
  d := pg_temp.usr(); e := pg_temp.usr();
  team := pg_temp.pair(e, d);
  n := '';
  FOR k IN 1..3 LOOP
    n := n || left(pg_temp.direct(a, ', status, accepted_by, accepted_at, created_at', format(', ''accepted'', %L, now(), now() - interval ''1 day''', d)), 9) || ' ';
  END LOOP;
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time)
  SELECT s.id, d, current_date - 3, now() FROM public.team_streaks s WHERE s.team_id = team;
  r := r || pg_temp.is('F5 [fix] three direct rows: all refused, and the inviter is paid nothing',
                       rtrim(n) || ' | ' || pg_temp.coins(a, 'invite_reward'), 'ERR:42501 ERR:42501 ERR:42501 | 0/0');

  -- R. What must keep working, in both states.
  v_code := pg_temp.link(a);
  r := r || pg_temp.ok('R1 create_invite as authenticated returns a code', v_code ~ '^[0-9A-F]{8}$', CASE WHEN v_code ~ '^[0-9A-F]{8}$' THEN 'code' ELSE v_code END);
  r := r || pg_temp.is('R2 accept_invite returns the inviter', replace(pg_temp.accept(b, v_code), a::text, 'inviter'), 'inviter');
  t := pg_temp.team(a, b);
  r := r || pg_temp.is('R3 create_invite_team: buddy, team and streak made', pg_temp.has(a, b), fresh);
  PERFORM pg_temp.history(a, b, t::uuid);
  r := r || pg_temp.is('R3b the pair carries workouts, logs, check-ins and streak events', pg_temp.has(a, b), full_pair);
  r := r || pg_temp.is('R4a resume read as the one who accepted: the inviter', replace(pg_temp.resume(b), a::text, 'inviter'), 'inviter');
  r := r || pg_temp.is('R4b the inviter sees only own invites', pg_temp.u(a, 'SELECT count(*)::text FROM public.invites'),
                       (SELECT count(*)::text FROM public.invites WHERE inviter_id = a OR accepted_by = a));
  r := r || pg_temp.is('R4c a stranger sees none', pg_temp.u(c, 'SELECT count(*)::text FROM public.invites'), '0');
  r := r || pg_temp.ok('R5a authenticated keeps SELECT on invites', has_table_privilege('authenticated', 'public.invites', 'SELECT'), '');
  r := r || pg_temp.is('R5b own invite', pg_temp.accept(a, pg_temp.link(a)), 'ERR:P0001 cannot_accept_own_invite');
  r := r || pg_temp.is('R5c used code', pg_temp.accept(c, v_code), NULL);
  v_code := pg_temp.link(a);
  UPDATE public.invites SET created_at = now() - interval '8 days' WHERE invites.code = v_code;
  r := r || pg_temp.is('R5d code older than 7 days', pg_temp.accept(c, v_code), NULL);
  v_code := pg_temp.link(a);
  INSERT INTO public.chat_blocks (blocker_id, blocked_id) VALUES (a, c);
  r := r || pg_temp.is('R5e blocked pair', pg_temp.accept(c, v_code), NULL);
  DELETE FROM public.chat_blocks WHERE blocker_id = a AND blocked_id = c;

  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  r := r || pg_temp.is('R6a block_buddy on a full pair', pg_temp.u(a, format('SELECT public.block_buddy(%L)::text', b)) || ' ' || pg_temp.has(a, b),
                       'true ' || gone);
  r := r || pg_temp.is('R6b block_buddy ended the accepted invite', (SELECT count(*)::text FROM public.invites WHERE inviter_id = a AND accepted_by = b AND ended_at IS NOT NULL), '1');
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  r := r || pg_temp.is('R7a remove_friend on a full pair', pg_temp.u(b, format('SELECT public.remove_friend(%L)::text', a)) || ' ' || pg_temp.has(a, b), 'true ' || gone);
  r := r || pg_temp.is('R7b remove_friend ended the accepted invite', (SELECT count(*)::text FROM public.invites WHERE inviter_id = a AND accepted_by = b AND ended_at IS NOT NULL), '1');
  r := r || pg_temp.is('R7c workout history is kept', (SELECT count(*)::text FROM public.workout_logs WHERE user_id IN (a, b)), '2');

  -- R8: a link made before the invitee signed up pays both sides once the invitee has two credited days.
  a := pg_temp.usr(); d := pg_temp.usr();
  v_code := pg_temp.link(a);
  UPDATE public.invites SET created_at = now() - interval '1 hour' WHERE invites.code = v_code;
  r := r || pg_temp.is('R8a the new account accepts', replace(pg_temp.accept(d, v_code), a::text, 'inviter'), 'inviter');
  t := pg_temp.team(a, d);
  PERFORM pg_temp.history(a, d, t::uuid);
  r := r || pg_temp.is('R8b invitee bonus paid once', pg_temp.coins(d, 'invite_bonus'), '1/20');
  r := r || pg_temp.is('R8c inviter reward paid once', pg_temp.coins(a, 'invite_reward'), '1/20');

  -- R9: no function body changed.
  SELECT string_agg(p.proname || ' ' || md5(pg_get_functiondef(p.oid)), ', ' ORDER BY p.proname) INTO n
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
    AND p.proname IN ('_fulfil_invite_reward', 'accept_invite', 'block_buddy', 'create_invite', 'create_invite_team', 'remove_friend');
  r := r || pg_temp.is('R9 the six function bodies are the live ones', n,
    '_fulfil_invite_reward 48de02bfc586b8a1fd89d2d904d5d49a, accept_invite bfec0da4c1775986a3eedc88fa474583, '
    'block_buddy 81c6e1c210d71c774b0bee70f12dd954, create_invite d8365d0ed3733bef1c060e270362ff6f, '
    'create_invite_team ee4263291996c677fb29045ed0384641, remove_friend 86e1508f537addaefb636170b9373032');

  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$suite$;
ROLLBACK;
