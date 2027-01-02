-- Profile visibility suite. One transaction, fixture accounts only, ends in RAISE: nothing persists.
BEGIN;
-- @@MIGRATION@@

CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                             p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE sql AS 'SELECT true';   -- no HTTP from fixtures

-- 0 viewer, 1 victim (no relationship), 2 and 3 buddies (each direction), 4 asked the viewer, 5 asked by the viewer,
-- 6 ex-buddy with a completed workout (viewer made it), 7 same (they made it), 8 blocked by the viewer, 9 sent a bell
-- row, 10 a second stranger with no relationship at all, 11 ex-buddy with a cancelled workout only, 12 blocked the viewer
CREATE TEMP TABLE fx (n int PRIMARY KEY, id uuid NOT NULL DEFAULT gen_random_uuid());
INSERT INTO fx (n) SELECT generate_series(0, 12);
INSERT INTO user_profiles (id, age, username, display_name) SELECT id, 30, 'zzvis_' || n, 'vis ' || n FROM fx;
CREATE FUNCTION pg_temp.f(p_n int) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.fx WHERE n = p_n $$;

-- Run SQL as a user, return its text result or 'ERR:<sqlstate> <message>'. EXECUTE: no plan is reused across roles.
CREATE FUNCTION pg_temp.u(p_uid uuid, p_sql text, p_role text DEFAULT 'authenticated')
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', p_role)::text, true);
  BEGIN
    EXECUTE format('SET LOCAL ROLE %I', p_role);
    EXECUTE p_sql INTO r;
  EXCEPTION WHEN OTHERS THEN r := 'ERR:' || SQLSTATE || ' ' || SQLERRM;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN r;
END $f$;
CREATE FUNCTION pg_temp.is(p_t text, p_got text, p_want text) RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN p_got IS NOT DISTINCT FROM p_want THEN 'PASS ' ELSE 'FAIL ' END || p_t || ' -> got '
         || coalesce(p_got, 'NULL') || CASE WHEN p_got IS DISTINCT FROM p_want THEN ', want ' || coalesce(p_want, 'NULL') ELSE '' END $$;
-- How many rows user a sees for user b, by id.
CREATE FUNCTION pg_temp.sees(a int, b int) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(pg_temp.f(a), format('SELECT count(*)::text FROM public.user_profiles WHERE id = %L', pg_temp.f(b))) $$;

DO $suite$
DECLARE
  r text[] := '{}';
  cm constant uuid := '00000000-0000-0000-0000-000000000001';
  v uuid := pg_temp.f(0); x uuid := pg_temp.f(1); s uuid := pg_temp.f(10);
  t uuid; k int; n text;
BEGIN
  INSERT INTO friendships (user_id, friend_id, status) VALUES
    (v, pg_temp.f(2), 'accepted'), (pg_temp.f(3), v, 'accepted'), (pg_temp.f(4), v, 'pending'), (v, pg_temp.f(5), 'pending');
  INSERT INTO buddy_teams (team_name, is_coach_max_team, created_by) VALUES ('zzvis coach', true, v) RETURNING id INTO t;
  INSERT INTO team_members (team_id, user_id) VALUES (t, v), (t, cm);
  INSERT INTO workouts (user_id, buddy_id, workout_type, workout_date, workout_time, planned_duration_minutes, actual_duration_minutes,
                        status, buddy_status, workout_started_at, workout_completed_at)
  VALUES (v, pg_temp.f(6), 'Strength', current_date - 9, '07:00', 30, 30, 'completed', 'accepted', now() - interval '9 days', now() - interval '9 days' + interval '30 minutes'),
         (pg_temp.f(7), v, 'Strength', current_date - 8, '07:00', 30, 30, 'completed', 'accepted', now() - interval '8 days', now() - interval '8 days' + interval '30 minutes'),
         (v, pg_temp.f(11), 'Strength', current_date - 7, '07:00', 30, NULL, 'cancelled', 'pending', NULL, NULL);
  INSERT INTO chat_blocks (blocker_id, blocked_id) VALUES (v, pg_temp.f(8)), (pg_temp.f(12), v);
  INSERT INTO notification_inbox (user_id, notification_type, title, body, quiet, sender_id) VALUES (v, 'nudge', 't', 'b', false, pg_temp.f(9));

  -- ── N: a stranger gets nothing ──
  r := r || pg_temp.is('N1 a user with no relationships reads exactly one row in the whole table, their own',
    pg_temp.u(s, 'SELECT count(*) || ''/'' || count(*) FILTER (WHERE id = auth.uid()) FROM public.user_profiles'), '1/1');
  r := r || pg_temp.is('N2 by id', pg_temp.sees(10, 1), '0');
  r := r || pg_temp.is('N3 by exact username', pg_temp.u(s, $q$SELECT count(*)::text FROM public.user_profiles WHERE username = 'zzvis_1'$q$), '0');
  r := r || pg_temp.is('N4 by pattern, only their own', pg_temp.u(s, $q$SELECT string_agg(username, ',') FROM public.user_profiles WHERE username ILIKE 'zzvis%'$q$), 'zzvis_10');
  r := r || pg_temp.is('N5 anon is refused', left(pg_temp.u(NULL, 'SELECT count(*)::text FROM public.user_profiles', 'anon'), 9), 'ERR:42501');

  -- ── P: what the app needs still reads (positive controls) ──
  r := r || pg_temp.is('P1 the viewer sees exactly these fixtures',
    pg_temp.u(v, $q$SELECT string_agg(substr(username, 7), ',' ORDER BY substr(username, 7)::int) FROM public.user_profiles WHERE username LIKE 'zzvis%'$q$), '0,2,3,4,6,7,8,9');
  r := r || pg_temp.is('P2 and Coach Max, and nobody else (8 fixtures + Coach Max)', pg_temp.u(v, 'SELECT count(*)::text FROM public.user_profiles'), '9');
  r := r || pg_temp.is('P3 a request: the receiver sees the sender, the sender does not see the receiver', pg_temp.sees(0, 4) || pg_temp.sees(4, 0) || pg_temp.sees(0, 5) || pg_temp.sees(5, 0), '1001');
  r := r || pg_temp.is('P4 a block: only the blocker sees the other', pg_temp.sees(0, 8) || pg_temp.sees(8, 0) || pg_temp.sees(12, 0) || pg_temp.sees(0, 12), '1010');
  r := r || pg_temp.is('P5 the history embed names a removed buddy',
    pg_temp.u(v, $q$SELECT string_agg(coalesce((SELECT p.display_name FROM public.user_profiles p WHERE p.id = w.buddy_id), 'none'), ',' ORDER BY w.workout_date)
                    FROM public.workouts w WHERE w.user_id = auth.uid()$q$), 'vis 6,none');
  r := r || pg_temp.is('P6 update my row and get its id back (onboarding)', pg_temp.u(s, 'UPDATE public.user_profiles SET display_name = ''me'' WHERE id = auth.uid() RETURNING (id = auth.uid())::text'), 'true');
  r := r || pg_temp.is('P7 search still finds a stranger by the whole username', pg_temp.u(s, $q$SELECT string_agg(username, ',') FROM public.search_usernames('zzvis_1')$q$), 'zzvis_1');

  -- ── M: the stranger knows the id and tries to make a relationship alone ──
  PERFORM pg_temp.u(s, format('INSERT INTO public.friendships (user_id, friend_id, status) VALUES (%L, %L, ''pending'') RETURNING status', s, x));
  r := r || pg_temp.is('M1 sending a request (row exists) shows nothing', (SELECT count(*) FROM friendships WHERE user_id = s AND friend_id = x) || '/' || pg_temp.sees(10, 1), '1/0');
  PERFORM pg_temp.u(s, format('INSERT INTO public.workout_logs (user_id, workout_date, workout_time, workout_name, workout_category, buddy_id, actual_duration_minutes) VALUES (%L, current_date, now(), ''z'', ''Strength'', %L, 30) RETURNING ''ok''', s, x));
  r := r || pg_temp.is('M2 a workout log naming them (row exists) shows nothing', (SELECT count(*) FROM workout_logs WHERE user_id = s AND buddy_id = x) || '/' || pg_temp.sees(10, 1), '1/0');
  n := pg_temp.u(s, format('INSERT INTO public.workouts (user_id, buddy_id, workout_type, workout_date, workout_time, planned_duration_minutes, status) VALUES (%L, %L, ''Strength'', current_date + 1, ''07:00'', 30, ''scheduled'')', s, x));
  r := r || pg_temp.is('M3 inviting them to a workout is refused', n || '/' || pg_temp.sees(10, 1), 'ERR:P0001 not_buddies/0');
  n := left(pg_temp.u(s, format('INSERT INTO public.notification_inbox (user_id, notification_type, title, body, quiet, sender_id) VALUES (%L, ''n'', ''t'', ''b'', false, %L)', s, x)), 9)
       || '/' || left(pg_temp.u(s, format('INSERT INTO public.team_members (team_id, user_id) VALUES (%L, %L)', t, s)), 9);
  r := r || pg_temp.is('M4 writing a bell row or joining a team is refused', n || '/' || pg_temp.sees(10, 1), 'ERR:42501/ERR:42501/0');
  PERFORM pg_temp.u(s, format('SELECT public.block_buddy(%L)::text', x));
  r := r || pg_temp.is('M5 by decision (owner, 2027-01-02): the blocked list stays in the rule, so a person I blocked is readable', pg_temp.sees(10, 1), '1');

  -- 4 asked the viewer: the viewer, as receiver, points the request at the victim instead, alone and while accepting it.
  n := pg_temp.u(v, format('UPDATE public.friendships SET user_id = %L WHERE user_id = %L AND friend_id = %L RETURNING status', x, pg_temp.f(4), v))
       || '/' || pg_temp.u(v, format('UPDATE public.friendships SET user_id = %L, status = ''accepted'' WHERE user_id = %L AND friend_id = %L RETURNING status', x, pg_temp.f(4), v));
  r := r || pg_temp.is('M6 the receiver of a request cannot change its user_id to a stranger', n || '/' || pg_temp.sees(0, 1),
                       'ERR:P0001 friendship parties are immutable/ERR:P0001 friendship parties are immutable/0');
  -- The viewer asked 5: accepting it as the sender matches no row. Then 5 accepts the same way, to show the statement works.
  n := format('UPDATE public.friendships SET status = ''accepted'' WHERE user_id = %L AND friend_id = %L RETURNING status', v, pg_temp.f(5));
  n := coalesce(pg_temp.u(v, n), 'no row') || '/' || (SELECT status FROM friendships WHERE user_id = v AND friend_id = pg_temp.f(5)) || '/' || pg_temp.sees(0, 5)
       || ', receiver: ' || coalesce(pg_temp.u(pg_temp.f(5), n), 'no row') || '/' || pg_temp.sees(0, 5);
  r := r || pg_temp.is('M7 the sender cannot accept their own request; the receiver can', n, 'no row/pending/0, receiver: accepted/1');

  -- ── U: username check and the lowercase rule ──
  IF to_regprocedure('public.is_username_available(text)') IS NULL THEN
    r := r || 'FAIL U is_username_available does not exist'::text;
  ELSE
    DELETE FROM username_search_attempts WHERE user_id = s;
    FOREACH n IN ARRAY ARRAY['zzvis_1', ' ZZVIS_1 ', 'zzvis_10', 'zzvis_free', 'zz'] LOOP
      r := r || pg_temp.is('U1 available: ' || quote_literal(n), pg_temp.u(s, format('SELECT public.is_username_available(%L)::text', n)),
                           CASE WHEN n IN ('zzvis_10', 'zzvis_free') THEN 'true' ELSE 'false' END);
    END LOOP;
    FOR k IN 1..56 LOOP PERFORM pg_temp.u(s, $q$SELECT public.is_username_available('zzvis_free')::text$q$); END LOOP;
    r := r || pg_temp.is('U2 after 60 calls the answer is NULL, never "free"', pg_temp.u(s, $q$SELECT public.is_username_available('zzvis_free')::text$q$), NULL);
    r := r || pg_temp.is('U3 search shares the limit', pg_temp.u(s, $q$SELECT count(*)::text FROM public.search_usernames('zzvis_1')$q$), '0');
    r := r || pg_temp.is('U4 authenticated may call it, anon may not (read from the grants)',
      has_function_privilege('authenticated', 'public.is_username_available(text)', 'EXECUTE') || '/' || has_function_privilege('anon', 'public.is_username_available(text)', 'EXECUTE'), 'true/false');
  END IF;
  r := r || pg_temp.is('U5 a username with a capital is refused', left(pg_temp.u(s, 'UPDATE public.user_profiles SET username = ''ZZvis_cap'' WHERE id = auth.uid() RETURNING username'), 9), 'ERR:23514');

  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END $suite$;
ROLLBACK;
