-- Test for supabase/migrations/20261230180000_cancel_pair_workouts.sql. Every line is PASS once it is in.
-- Runs on live in one transaction that ends in RAISE, so nothing persists; _send_push is stubbed, so nothing is sent.
-- Accounts: onboard_check1 to 3 (test accounts, as in dev/hygiene/suite). To test the file before it is applied:
--   sed '/^-- @@MIGRATION@@$/r supabase/migrations/20261230180000_cancel_pair_workouts.sql' \
--     dev/chat/pair_workouts_test.sql > /tmp/t.sql && supabase db query --linked -f /tmp/t.sql
BEGIN;
SET LOCAL lock_timeout = '3s';
CREATE TEMP TABLE push_log (recipient uuid, key text);
CREATE TEMP TABLE res (n serial, t text);
GRANT ALL ON push_log, res TO PUBLIC;
GRANT ALL ON SEQUENCE res_n_seq TO PUBLIC;
CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
  p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN INSERT INTO pg_temp.push_log VALUES (p_user, p_key); RETURN true; END $f$;

-- @@MIGRATION@@

CREATE FUNCTION pg_temp.a() RETURNS uuid LANGUAGE sql AS $$ SELECT '81f83cdb-e09b-4f1f-8045-afa0d3d2181e'::uuid $$;
CREATE FUNCTION pg_temp.b() RETURNS uuid LANGUAGE sql AS $$ SELECT 'bc85514c-02f2-4340-90f2-d95e3f62af26'::uuid $$;
CREATE FUNCTION pg_temp.c() RETURNS uuid LANGUAGE sql AS $$ SELECT 'f0f43430-80aa-4c38-8f87-c11226bef86f'::uuid $$;
CREATE FUNCTION pg_temp.max() RETURNS uuid LANGUAGE sql AS $$ SELECT '00000000-0000-0000-0000-000000000001'::uuid $$;

CREATE FUNCTION pg_temp.ok(p_t text, p_got text, p_want text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO pg_temp.res (t) SELECT CASE WHEN p_got IS NOT DISTINCT FROM p_want THEN 'PASS ' || p_t
    ELSE 'FAIL ' || p_t || ': got ' || coalesce(p_got, 'NULL') || ', want ' || coalesce(p_want, 'NULL') END $$;

-- Runs SQL as a signed-in user: 'ok' or the error.
CREATE FUNCTION pg_temp.u(p_uid uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text := 'ok';
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  BEGIN
    SET LOCAL ROLE authenticated;
    EXECUTE p_sql;
    RESET ROLE;
  EXCEPTION WHEN OTHERS THEN r := SQLERRM; END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN r;
END $f$;

-- The row the app inserts (WorkoutService.createWorkout), for tomorrow.
CREATE FUNCTION pg_temp.plan(p_from uuid, p_to uuid) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(p_from, format('INSERT INTO workouts (user_id, buddy_id, workout_type, workout_date, workout_time,
    planned_duration_minutes, status, buddy_status) VALUES (%L, %L, ''Cardio'', %L, ''18:00'', 30, ''scheduled'', %L)',
    p_from, p_to, current_date + 1, CASE WHEN p_to IS NULL THEN NULL ELSE 'pending' END)) $$;

-- What must not move: my and the buddy's coins, XP, coin rows and streaks with Coach Max.
CREATE FUNCTION pg_temp.money() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(x, ';' ORDER BY x) FROM (
    SELECT id || ':' || coin_balance || ':' || xp || ':' || level AS x FROM user_profiles WHERE id IN (pg_temp.a(), pg_temp.b())
    UNION ALL SELECT 'rows ' || count(*) FROM coin_transactions WHERE user_id IN (pg_temp.a(), pg_temp.b())
    UNION ALL SELECT ts.id || ':' || ts.current_streak || ':' || ts.longest_streak FROM team_streaks ts
      JOIN buddy_teams bt ON bt.id = ts.team_id AND bt.is_coach_max_team
      JOIN team_members tm ON tm.team_id = ts.team_id AND tm.user_id IN (pg_temp.a(), pg_temp.b())) q $$;

CREATE FUNCTION pg_temp.fresh(p_status text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  DELETE FROM workouts WHERE user_id IN (pg_temp.a(), pg_temp.b());
  DELETE FROM friendships WHERE user_id IN (pg_temp.a(), pg_temp.b()) AND friend_id IN (pg_temp.a(), pg_temp.b());
  DELETE FROM chat_blocks WHERE blocker_id IN (pg_temp.a(), pg_temp.b()) AND blocked_id IN (pg_temp.a(), pg_temp.b());
  IF p_status IS NOT NULL THEN
    INSERT INTO friendships (user_id, friend_id, status) VALUES (pg_temp.a(), pg_temp.b(), p_status);
  END IF;
END $f$;

CREATE FUNCTION pg_temp.ends(p_how text, p_friends boolean) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE a uuid := pg_temp.a(); b uuid := pg_temp.b(); d date := current_date + 1; m text;
  w text := p_how || CASE WHEN p_friends THEN '' ELSE ' (not buddies)' END;
BEGIN
  PERFORM pg_temp.fresh(CASE WHEN p_friends THEN 'accepted' END);
  INSERT INTO workouts (user_id, buddy_id, workout_type, workout_date, workout_time, status, buddy_status, notes,
                        planned_duration_minutes, workout_started_at, workout_completed_at, actual_duration_minutes)
  VALUES (a, b, 'Cardio', d, '10:00', 'scheduled', 'pending', 'off', 30, NULL, NULL, NULL),
         (b, a, 'Cardio', d, '11:00', 'scheduled', 'pending', 'off', 30, NULL, NULL, NULL),
         (a, b, 'Cardio', d, '12:00', 'scheduled', 'accepted', 'off', 30, NULL, NULL, NULL),
         (b, a, 'Cardio', d, '13:00', 'scheduled', 'accepted', 'off', 30, NULL, NULL, NULL),
         (a, b, 'Cardio', current_date, '00:30', 'in_progress', 'accepted', 'running', 30, now() - interval '5 min', NULL, NULL),
         (a, b, 'Cardio', d - 4, '10:00', 'completed', 'accepted', 'finished', 30, now() - interval '3 days',
          now() - interval '3 days' + interval '40 min', 40),
         (a, pg_temp.c(), 'Cardio', d, '15:00', 'scheduled', 'pending', 'another buddy', 30, NULL, NULL, NULL),
         (a, NULL, 'Cardio', d, '16:00', 'scheduled', NULL, 'solo', 30, NULL, NULL, NULL);
  m := pg_temp.money();
  DELETE FROM pg_temp.push_log;
  PERFORM pg_temp.ok(w || ' runs', pg_temp.u(a, format('SELECT public.%I(%L)', p_how, b)), 'ok');
  PERFORM pg_temp.ok(w || ': only what had not started between the two is off',
    (SELECT string_agg(DISTINCT notes || '=' || status, ' ' ORDER BY notes || '=' || status) FROM workouts WHERE user_id IN (a, b)),
    'another buddy=scheduled finished=completed off=cancelled running=in_progress solo=scheduled');
  PERFORM pg_temp.ok(w || ': pushes', (SELECT count(*)::text FROM pg_temp.push_log), '0');
  PERFORM pg_temp.ok(w || ': coins, XP and Coach Max streaks', pg_temp.money(), m);
  PERFORM pg_temp.ok(w || ': the other one cannot invite', pg_temp.plan(b, a), 'not_buddies');
  PERFORM pg_temp.ok(w || ': nor can the caller', pg_temp.plan(a, b), 'not_buddies');
  PERFORM pg_temp.ok(w || ': no push from a refused invite', (SELECT count(*)::text FROM pg_temp.push_log), '0');
END $f$;

SELECT pg_temp.fresh('accepted');
SELECT pg_temp.ok('buddies can invite', pg_temp.plan(pg_temp.a(), pg_temp.b()), 'ok');
SELECT pg_temp.ok('either way round', pg_temp.plan(pg_temp.b(), pg_temp.a()), 'ok');
SELECT pg_temp.ok('an invite still pushes', (SELECT string_agg(key, ',') FROM push_log), 'invite_received,invite_received');
SELECT pg_temp.ok('solo workout', pg_temp.plan(pg_temp.a(), NULL), 'ok');
SELECT pg_temp.ok('workout with Coach Max', pg_temp.plan(pg_temp.a(), pg_temp.max()), 'ok');
SELECT pg_temp.fresh('pending');
SELECT pg_temp.ok('an unanswered buddy request is not a buddy', pg_temp.plan(pg_temp.a(), pg_temp.b()), 'not_buddies');
SELECT pg_temp.ends('remove_friend', true);
SELECT pg_temp.ends('block_buddy', true);
SELECT pg_temp.ends('block_buddy', false);
SELECT pg_temp.ok('solo workout after a block', pg_temp.plan(pg_temp.a(), NULL), 'ok');
SELECT pg_temp.ok('Coach Max after a block', pg_temp.plan(pg_temp.a(), pg_temp.max()), 'ok');
SELECT pg_temp.ok('grants', (SELECT string_agg(has_function_privilege(r, f, 'execute')::text, ',' ORDER BY r, f)
  FROM unnest(ARRAY['anon', 'authenticated']) r, unnest(ARRAY['public.block_buddy(uuid)', 'public.remove_friend(uuid)']) f),
  'false,false,true,true');

-- @@ROLLBACK@@

DO $$ DECLARE v text; BEGIN
  SELECT string_agg(t, E'\n' ORDER BY n) INTO v FROM pg_temp.res;
  RAISE EXCEPTION E'RESULTS\n%', v;
END $$;
ROLLBACK;
