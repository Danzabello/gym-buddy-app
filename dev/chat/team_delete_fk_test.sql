-- Test for supabase/migrations/20261214120000_workout_logs_team_fk_set_null.sql.
-- Without the migration the lines marked [fix] FAIL with 23503 workout_logs_team_id_fkey, the error live raised on
-- 2026-12-14; with it every line is PASS.
-- Run ONLY on a local Supabase loaded with a live schema dump (recipe: dev/chat/chat_v1_test.sql header):
--   docker exec -i <db container> psql -U postgres -d postgres < dev/chat/team_delete_fk_test.sql
-- The first statement refuses a database with more than 10 profiles. Nothing persists: the last block ends in a RAISE
-- that carries the results. _send_push is stubbed, so no push is sent.
-- Pairs: A+B block_buddy with every kind of shared history; C+D remove_friend with workout history; E+F no workout
-- history (worked before too). A also has a team with C, which a block of B must not touch.
BEGIN;

DO $$ BEGIN
  IF (SELECT count(*) FROM public.user_profiles) > 10 THEN
    RAISE EXCEPTION 'refusing to run: this is not an empty local database';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                             p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$ BEGIN RETURN true; END $f$;

CREATE TEMP TABLE fx (n text PRIMARY KEY, id uuid NOT NULL DEFAULT gen_random_uuid());
INSERT INTO fx (n) SELECT unnest(ARRAY['a', 'b', 'c', 'd', 'e', 'f']);
CREATE FUNCTION pg_temp.f(p_n text) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.fx WHERE n = p_n $$;
INSERT INTO auth.users (id, email) SELECT id, 'zzfk_' || n || '@example.invalid' FROM fx;  -- sessions reference auth.users
INSERT INTO public.user_profiles (id, age, username, display_name)
SELECT id, 30, 'zzfk_' || n || '_' || left(replace(id::text, '-', ''), 8), 'FK Test ' || n FROM fx;

-- A team with a live streak and a check-in by both today and yesterday.
CREATE FUNCTION pg_temp.pair(p_x uuid, p_y uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE t uuid; s uuid;
BEGIN
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (p_x, p_y, 'accepted');
  INSERT INTO public.buddy_teams (team_name, is_coach_max_team, max_members, created_by) VALUES ('zz fk', false, 2, p_x) RETURNING id INTO t;
  INSERT INTO public.team_members (team_id, user_id, role) VALUES (t, p_x, 'member'), (t, p_y, 'member');
  INSERT INTO public.team_streaks (team_id, current_streak, longest_streak, is_active, last_workout_date)
  VALUES (t, 2, 2, true, current_date) RETURNING id INTO s;
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time)
  SELECT s, u, d, now() FROM unnest(ARRAY[p_x, p_y]) u, unnest(ARRAY[current_date - 1, current_date]) d;
  RETURN t;
END $$;
CREATE FUNCTION pg_temp.log(p_user uuid, p_buddy uuid, p_team uuid, p_days int, p_auto boolean DEFAULT false) RETURNS void LANGUAGE sql AS $$
  INSERT INTO public.workout_logs (user_id, workout_date, workout_time, workout_name, workout_category, actual_duration_minutes,
                                   buddy_id, team_id, notes, intensity_rating, auto_completed)
  VALUES (p_user, current_date - p_days, now() - make_interval(days => p_days), 'zz log', 'Strength', 45, p_buddy, p_team, 'zz', 3, p_auto) $$;

CREATE FUNCTION pg_temp.u(p_uid uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  BEGIN
    SET LOCAL ROLE authenticated;
    EXECUTE p_sql INTO r;
    RESET ROLE;
  EXCEPTION WHEN OTHERS THEN
    r := 'ERR:' || SQLSTATE || ' ' || SQLERRM;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN r;
END $f$;
CREATE FUNCTION pg_temp.is(p_t text, p_got text, p_want text) RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN p_got IS NOT DISTINCT FROM p_want THEN 'PASS ' || p_t || ' -> ' || coalesce(p_got, 'NULL')
              ELSE 'FAIL ' || p_t || ' -> got ' || coalesce(p_got, 'NULL') || ', want ' || coalesce(p_want, 'NULL') END $$;
CREATE FUNCTION pg_temp.cnt(p_from_where text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE n text; BEGIN EXECUTE 'SELECT count(*)::text FROM ' || p_from_where INTO n; RETURN n; END $$;
-- What is left of a pair: friendships/teams/members/streaks/check-ins/streak events.
CREATE FUNCTION pg_temp.left_over(p_team uuid, p_streak uuid, p_x uuid, p_y uuid) RETURNS text LANGUAGE sql AS $$
  SELECT concat_ws('/',
    (SELECT count(*) FROM public.friendships WHERE (user_id = p_x AND friend_id = p_y) OR (user_id = p_y AND friend_id = p_x)),
    (SELECT count(*) FROM public.buddy_teams WHERE id = p_team), (SELECT count(*) FROM public.team_members WHERE team_id = p_team),
    (SELECT count(*) FROM public.team_streaks WHERE team_id = p_team),
    (SELECT count(*) FROM public.daily_team_checkins WHERE team_streak_id = p_streak),
    (SELECT count(*) FROM public.streak_events WHERE team_id = p_team)) $$;
-- The users' history rows with everything except team_id: equal before and after means only the link changed.
CREATE FUNCTION pg_temp.logs(p_users uuid[]) RETURNS text LANGUAGE sql AS $$
  SELECT count(*) || ':' || md5(string_agg((to_jsonb(l) - 'team_id')::text, '|' ORDER BY l.id))
  FROM public.workout_logs l WHERE user_id = ANY(p_users) $$;
CREATE FUNCTION pg_temp.money(p_users uuid[]) RETURNS text LANGUAGE sql AS $$
  SELECT (SELECT string_agg(coin_balance || ',' || xp || ',' || level, ';' ORDER BY id) FROM public.user_profiles WHERE id = ANY(p_users))
    || '|' || (SELECT count(*) FROM public.coin_transactions WHERE user_id = ANY(p_users))
    || '|' || (SELECT count(*) FROM public.xp_transactions WHERE user_id = ANY(p_users)) $$;

DO $suite$
DECLARE
  r text[] := ARRAY[]::text[];
  a uuid := pg_temp.f('a'); b uuid := pg_temp.f('b'); c uuid := pg_temp.f('c');
  d uuid := pg_temp.f('d'); e uuid := pg_temp.f('e'); f uuid := pg_temp.f('f');
  ab uuid; ac uuid; cd uuid; ef uuid; s_ab uuid; s_cd uuid; s_ef uuid; fid uuid; w uuid;
  logs_ab text; money_ab text; fav text; logs_cd text; t text;
BEGIN
  ab := pg_temp.pair(a, b); ac := pg_temp.pair(a, c); cd := pg_temp.pair(c, d); ef := pg_temp.pair(e, f);
  SELECT id INTO s_ab FROM public.team_streaks WHERE team_id = ab;
  SELECT id INTO s_cd FROM public.team_streaks WHERE team_id = cd;
  SELECT id INTO s_ef FROM public.team_streaks WHERE team_id = ef;
  SELECT id INTO fid FROM public.friendships WHERE user_id = a AND friend_id = b;

  -- Workout history: A and B on their team (one auto-completed), A solo, A with C, C and D on theirs.
  PERFORM pg_temp.log(a, b, ab, 3), pg_temp.log(a, b, ab, 0), pg_temp.log(b, a, ab, 3), pg_temp.log(b, a, ab, 1, true),
          pg_temp.log(a, NULL, NULL, 5), pg_temp.log(a, c, ac, 2), pg_temp.log(c, d, cd, 2), pg_temp.log(d, c, cd, 2);

  -- Everything else A and B can share: workouts in every state, running sessions, streak events, chat, mutes both
  -- ways, a report, a nudge, a nickname, inbox and log rows, accepted invites, coin and xp rows naming the team.
  INSERT INTO public.workouts (user_id, buddy_id, workout_type, workout_date, workout_time, status, buddy_status, planned_duration_minutes,
                               actual_duration_minutes, workout_started_at, workout_completed_at)
  VALUES (a, b, 'Strength', current_date - 1, '10:00', 'completed', 'accepted', 45, 45, now() - interval '25 hours', now() - interval '24 hours'),
         (b, a, 'Cardio',   current_date - 2, '10:00', 'cancelled', 'declined', 45, NULL, NULL, NULL),
         (a, b, 'Strength', current_date + 2, '10:00', 'scheduled', 'pending',  60, NULL, NULL, NULL),
         (b, a, 'Cardio',   current_date + 3, '10:00', 'scheduled', 'pending',  60, NULL, NULL, NULL),
         (a, b, 'Yoga',     current_date + 4, '10:00', 'scheduled', 'accepted', 60, NULL, NULL, NULL);
  INSERT INTO public.workouts (user_id, buddy_id, workout_type, workout_date, workout_time, status, buddy_status, planned_duration_minutes, workout_started_at)
  VALUES (a, b, 'Strength', current_date, '10:00', 'in_progress', 'accepted', 60, now() - interval '20 minutes') RETURNING id INTO w;
  INSERT INTO public.active_checkin_sessions (user_id, started_at, workout_type, planned_duration, workout_id)
  VALUES (a, now() - interval '20 minutes', 'Strength', 60, w), (b, now() - interval '20 minutes', 'Strength', 60, w);
  INSERT INTO public.streak_events (user_id, team_id, kind, lost_streak, missed_user_id) VALUES (a, ab, 'friend', 4, b), (b, ab, 'friend', 4, a);
  INSERT INTO public.chat_messages (id, friendship_id, sender_id, recipient_id, body)
  VALUES (gen_random_uuid(), fid, a, b, 'zz one'), (gen_random_uuid(), fid, b, a, 'zz two');
  INSERT INTO public.chat_reads (friendship_id, user_id, last_read_at) VALUES (fid, a, now()), (fid, b, now());
  INSERT INTO public.chat_mutes (user_id, buddy_id, muted_until) VALUES (a, b, NULL), (b, a, now() + interval '8 hours');
  INSERT INTO public.chat_reports (reporter_id, reported_user_id, message_id, reason, snapshot)
  SELECT a, b, id, 'spam', '{}'::jsonb FROM public.chat_messages WHERE sender_id = b;
  INSERT INTO public.buddy_nudges (sender_id, receiver_id, nudge_date) VALUES (a, b, current_date);
  INSERT INTO public.friend_nicknames (user_id, friend_id, nickname) VALUES (a, b, 'zz');
  INSERT INTO public.notification_inbox (user_id, notification_type, title, body, reference_id, sender_id) VALUES (b, 'streak', 'zz', 'zz', ab::text, a);
  INSERT INTO public.notification_log (user_id, notification_type, reference_id) VALUES (b, 'streak', ab::text);
  INSERT INTO public.invites (inviter_id, code, status, accepted_by, accepted_at) VALUES (a, 'ZZFKTEST', 'accepted', b, now());
  INSERT INTO public.coin_transactions (user_id, amount, transaction_type, reference_id) VALUES (a, 5, 'checkin', ab::text), (b, 5, 'checkin', ab::text);
  INSERT INTO public.xp_transactions (user_id, amount, transaction_type, reference_id) VALUES (a, 5, 'checkin', ab::text), (b, 5, 'checkin', ab::text);
  SET CONSTRAINTS ALL IMMEDIATE;

  logs_ab := pg_temp.logs(ARRAY[a, b]); logs_cd := pg_temp.logs(ARRAY[c, d]); money_ab := pg_temp.money(ARRAY[a, b]);
  fav := pg_temp.u(a, format('SELECT array_agg(x)::text FROM public.get_favourite_categories(%L) x', a));

  -- 0. No foreign key into a table remove_friend deletes from may refuse the delete.
  SELECT string_agg(conrelid::regclass || '.' || conname, ', ') INTO t FROM pg_constraint
  WHERE contype = 'f' AND confdeltype IN ('a', 'r') AND confrelid IN ('public.friendships'::regclass, 'public.buddy_teams'::regclass,
    'public.team_members'::regclass, 'public.team_streaks'::regclass, 'public.daily_team_checkins'::regclass);
  r := r || pg_temp.is('0 [fix] no key blocks the teardown', coalesce(t, 'none'), 'none');

  -- 1. block_buddy, the live failure.
  r := r || pg_temp.is('1a [fix] A blocks B', pg_temp.u(a, format('SELECT public.block_buddy(%L)::text', b)), 'true');
  r := r || pg_temp.is('1b [fix] block row written', pg_temp.cnt(format('public.chat_blocks WHERE blocker_id = %L AND blocked_id = %L', a, b)), '1');
  r := r || pg_temp.is('1c [fix] friendship/team/members/streak/check-ins/events gone', pg_temp.left_over(ab, s_ab, a, b), '0/0/0/0/0/0');
  r := r || pg_temp.is('1d [fix] A''s and B''s team logs keep the row and the buddy, team_id NULL',
              pg_temp.cnt(format('public.workout_logs WHERE team_id IS NULL AND buddy_id IN (%L, %L)', a, b)), '4');
  r := r || pg_temp.is('1e every history row is otherwise unchanged', pg_temp.logs(ARRAY[a, b]), logs_ab);
  r := r || pg_temp.is('1f A still reads all 4 own logs, B both', pg_temp.u(a, 'SELECT count(*)::text FROM public.workout_logs') || '/'
              || pg_temp.u(b, 'SELECT count(*)::text FROM public.workout_logs'), '4/2');
  r := r || pg_temp.is('1g favourite categories unchanged', pg_temp.u(a, format('SELECT array_agg(x)::text FROM public.get_favourite_categories(%L) x', a)), fav);
  r := r || pg_temp.is('1h [fix] B''s notice for the auto-completed log still shows (the streak events went with the team)',
              (pg_temp.u(b, 'SELECT public.get_pending_notice()::text'))::jsonb ->> 'kind', 'auto_completed');
  r := r || pg_temp.is('1i coins, xp, level and transactions unchanged', pg_temp.money(ARRAY[a, b]), money_ab);
  r := r || pg_temp.is('1j [fix] both pending invites closed; finished, running and accepted workouts stay',
              (SELECT string_agg(status || ' ' || n, ', ' ORDER BY status) FROM (SELECT status, count(*) n FROM public.workouts
               WHERE user_id IN (a, b) GROUP BY 1) q), 'cancelled 3, completed 1, in_progress 1, scheduled 1');
  r := r || pg_temp.is('1k [fix] messages kept but detached, read rows gone, mutes and report kept',
              pg_temp.cnt('public.chat_messages WHERE friendship_id IS NULL') || '/' || pg_temp.cnt(format('public.chat_reads WHERE friendship_id = %L', fid))
              || '/' || pg_temp.cnt('public.chat_mutes') || '/' || pg_temp.cnt('public.chat_reports'), '2/0/2/1');
  r := r || pg_temp.is('1l A''s team and log with C untouched',
              pg_temp.cnt(format('public.buddy_teams WHERE id = %L', ac)) || '/' || pg_temp.cnt(format('public.workout_logs WHERE team_id = %L', ac)), '1/1');
  r := r || pg_temp.is('1m [fix] a repeat block succeeds', pg_temp.u(a, format('SELECT public.block_buddy(%L)::text', b)), 'true');

  -- 2. remove_friend, the same fault without chat. D removes C.
  r := r || pg_temp.is('2a [fix] D removes C', pg_temp.u(d, format('SELECT public.remove_friend(%L)::text', c)), 'true');
  r := r || pg_temp.is('2b [fix] friendship/team/members/streak/check-ins/events gone', pg_temp.left_over(cd, s_cd, c, d), '0/0/0/0/0/0');
  r := r || pg_temp.is('2c [fix] both logs kept with team_id NULL', pg_temp.cnt(format('public.workout_logs WHERE user_id IN (%L, %L) AND team_id IS NULL AND buddy_id IS NOT NULL', c, d)), '2');
  r := r || pg_temp.is('2d every history row is otherwise unchanged', pg_temp.logs(ARRAY[c, d]), logs_cd);

  -- 3. No workout history: worked before, still works. F removes E.
  r := r || pg_temp.is('3a F removes E', pg_temp.u(f, format('SELECT public.remove_friend(%L)::text', e)), 'true');
  r := r || pg_temp.is('3b friendship/team/members/streak/check-ins/events gone', pg_temp.left_over(ef, s_ef, e, f), '0/0/0/0/0/0');

  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$suite$;
ROLLBACK;
