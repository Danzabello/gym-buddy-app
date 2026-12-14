-- Test for supabase/migrations/20261214130000_chat_push_respects_mute.sql.
-- Without the migration the lines marked [fix] FAIL (the muted message still pushes); with it every line is PASS.
-- Run ONLY on a local Supabase loaded with a live schema dump (recipe: dev/chat/chat_v1_test.sql header):
--   docker exec -i <db container> psql -U postgres -d postgres < dev/chat/chat_mute_push_test.sql
-- The output must also hold no "chat push failed" warning: send_chat_message swallows push errors, so a broken mute
-- lookup would look like a skipped push. The cases that expect a push catch that too.
-- The first statement refuses a database with more than 10 profiles. Nothing persists: the last block ends in a RAISE
-- that carries the results. _send_push is stubbed to log its arguments, so no push is sent.
-- A+B and C+B are buddies with a team, streak, check-ins, workouts, workout history and streak events.
BEGIN;

DO $$ BEGIN
  IF (SELECT count(*) FROM public.user_profiles) > 10 THEN
    RAISE EXCEPTION 'refusing to run: this is not an empty local database';
  END IF;
END $$;

CREATE TEMP TABLE push_log (recipient uuid, key text, vars jsonb, kind text, channel text, type text, ref text, tag text, urgent boolean, sender uuid);
CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                             p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  INSERT INTO pg_temp.push_log VALUES (p_user, p_key, p_vars, p_kind, p_channel, p_type, p_ref, p_tag, p_urgent, p_sender);
  RETURN true;
END $f$;

CREATE TEMP TABLE fx (n text PRIMARY KEY, id uuid NOT NULL DEFAULT gen_random_uuid());
INSERT INTO fx (n) SELECT unnest(ARRAY['a', 'b', 'c']);
CREATE FUNCTION pg_temp.f(p_n text) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.fx WHERE n = p_n $$;
INSERT INTO auth.users (id, email) SELECT id, 'zzmute_' || n || '@example.invalid' FROM fx;
INSERT INTO public.user_profiles (id, age, username, display_name)
SELECT id, 30, 'zzmute_' || n || '_' || left(replace(id::text, '-', ''), 8), 'Mute Test ' || n FROM fx;

-- A buddy pair with everything a real one has (fixtures as in dev/chat/team_delete_fk_test.sql).
CREATE FUNCTION pg_temp.pair(p_x uuid, p_y uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE t uuid; s uuid;
BEGIN
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (p_x, p_y, 'accepted');
  INSERT INTO public.buddy_teams (team_name, is_coach_max_team, max_members, created_by) VALUES ('zz mute', false, 2, p_x) RETURNING id INTO t;
  INSERT INTO public.team_members (team_id, user_id, role) VALUES (t, p_x, 'member'), (t, p_y, 'member');
  INSERT INTO public.team_streaks (team_id, current_streak, longest_streak, is_active, last_workout_date)
  VALUES (t, 2, 2, true, current_date) RETURNING id INTO s;
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time)
  SELECT s, u, d, now() FROM unnest(ARRAY[p_x, p_y]) u, unnest(ARRAY[current_date - 2, current_date - 1]) d;
  INSERT INTO public.workout_logs (user_id, workout_date, workout_time, workout_name, workout_category, actual_duration_minutes,
                                   buddy_id, team_id, notes, intensity_rating)
  SELECT u, current_date - d, now() - make_interval(days => d), 'zz log', 'Strength', 45, CASE u WHEN p_x THEN p_y ELSE p_x END, t, 'zz', 3
  FROM unnest(ARRAY[p_x, p_y]) u, unnest(ARRAY[1, 3]) d;
  INSERT INTO public.workouts (user_id, buddy_id, workout_type, workout_date, workout_time, status, buddy_status, planned_duration_minutes,
                               actual_duration_minutes, workout_started_at, workout_completed_at)
  VALUES (p_x, p_y, 'Strength', current_date - 1, '10:00', 'completed', 'accepted', 45, 45, now() - interval '25 hours', now() - interval '24 hours'),
         (p_x, p_y, 'Yoga',     current_date + 4, '10:00', 'scheduled', 'accepted', 60, NULL, NULL, NULL);
  INSERT INTO public.streak_events (user_id, team_id, kind, lost_streak, missed_user_id) VALUES (p_x, t, 'friend', 4, p_y), (p_y, t, 'friend', 4, p_x);
  RETURN t;
END $$;

-- Run SQL as a user (JWT claims + role), return its text result or 'ERR:<sqlstate> <message>'.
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
-- The app's own mute calls: p_for NULL is until turned off.
CREATE FUNCTION pg_temp.mute(p_by uuid, p_of uuid, p_for interval) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(p_by, format('SELECT public.set_chat_mute(%L, %L)::text', p_of, now() + p_for)) $$;
CREATE FUNCTION pg_temp.unmute(p_by uuid, p_of uuid) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(p_by, format('SELECT public.clear_chat_mute(%L)::text', p_of)) $$;

-- Send one message and report every effect: the answer and its fields, the stored row, the recipient's thread, the
-- broadcast, and the pushes this send made. Only "push" may differ between a muted and an unmuted send.
CREATE FUNCTION pg_temp.send(p_from uuid, p_to uuid, p_id uuid DEFAULT gen_random_uuid()) RETURNS text LANGUAGE plpgsql AS $$
DECLARE n0 int; j jsonb; t text;
BEGIN
  SELECT count(*) INTO n0 FROM pg_temp.push_log;
  t := pg_temp.u(p_from, format('SELECT public.send_chat_message(%L, %L, %L)::text', p_id, p_to, 'zz hello'));
  IF t LIKE 'ERR:%' THEN RETURN t; END IF;
  j := t::jsonb;
  RETURN CASE WHEN (j ->> 'ok')::boolean THEN 'ok' || CASE WHEN (j ->> 'duplicate')::boolean THEN ' duplicate' ELSE '' END
                || ' fields ' || (SELECT count(*) FROM jsonb_object_keys(j)) || '+' || (SELECT count(*) FROM jsonb_object_keys(j -> 'message'))
              ELSE j ->> 'reason' END
    || ', stored '    || (SELECT count(*) FROM public.chat_messages WHERE id = p_id)
    || ', in thread ' || (SELECT count(*) FROM jsonb_array_elements(pg_temp.u(p_to, format('SELECT public.get_chat_messages(%L)::text', p_from))::jsonb -> 'messages') m
                          WHERE m ->> 'id' = p_id::text)
    || ', broadcast ' || (SELECT count(*) FROM realtime.messages WHERE payload ->> 'message_id' = p_id::text)
    || ', push '      || (SELECT count(*) FROM pg_temp.push_log) - n0;
END $$;

DO $suite$
DECLARE
  r text[] := ARRAY[]::text[];
  a uuid := pg_temp.f('a'); b uuid := pg_temp.f('b'); c uuid := pg_temp.f('c');
  ab uuid; m1 uuid := gen_random_uuid(); m4 uuid := gen_random_uuid();
  t text; i int;
  pushed   text := 'ok fields 4+6, stored 1, in thread 1, broadcast 1, push 1';
  silent   text := 'ok fields 4+6, stored 1, in thread 1, broadcast 1, push 0';
BEGIN
  ab := pg_temp.pair(a, b); PERFORM pg_temp.pair(c, b);
  SET CONSTRAINTS ALL IMMEDIATE;
  DELETE FROM pg_temp.push_log;   -- the fixtures' own check-in and workout pushes

  r := r || pg_temp.is('1a no mute: A''s message pushes to B', pg_temp.send(a, b, m1), pushed);
  SELECT to_jsonb(p)::text INTO t FROM pg_temp.push_log p;
  r := r || pg_temp.is('1b the push has the arguments it always had', t, (SELECT jsonb_build_object('recipient', b, 'key', 'chat_message', 'vars', '{}'::jsonb,
         'kind', 'lavender', 'channel', 'friends', 'type', 'chat_message', 'ref', a || ':' || floor(extract(epoch FROM created_at) / 300)::bigint,
         'tag', 'chat_' || a, 'urgent', false, 'sender', a)::text FROM public.chat_messages WHERE id = m1));
  INSERT INTO public.friend_nicknames (user_id, friend_id, nickname) VALUES (b, a, 'zznick');
  DELETE FROM pg_temp.push_log;
  r := r || pg_temp.is('1c B''s nickname for A: still pushes', pg_temp.send(a, b), pushed);
  r := r || pg_temp.is('1d and the nickname is the title', (SELECT vars::text FROM pg_temp.push_log), '{"name": "zznick"}');

  PERFORM pg_temp.mute(b, a, interval '8 hours');
  r := r || pg_temp.is('2a B''s 8 hour mute on A is stored', (SELECT muted_until::text FROM public.chat_mutes WHERE user_id = b AND buddy_id = a), (now() + interval '8 hours')::text);
  r := r || pg_temp.is('2b [fix] active 8 hour mute: no push', pg_temp.send(a, b), silent);
  r := r || pg_temp.is('9 B muted A, B sends to A: pushes', pg_temp.send(b, a), pushed);
  DELETE FROM pg_temp.push_log;
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time)
  SELECT id, a, current_date, now() FROM public.team_streaks WHERE team_id = ab;
  r := r || pg_temp.is('13 B muted A, A checks in: B still gets the check-in push',
              (SELECT count(*)::text FROM pg_temp.push_log WHERE recipient = b AND key = 'buddy_checked_in' AND sender = a), '1');

  -- set_chat_mute refuses a past time, so the end time is moved directly.
  UPDATE public.chat_mutes SET muted_until = now() - interval '1 minute' WHERE user_id = b AND buddy_id = a;
  r := r || pg_temp.is('3a expired mute: pushes', pg_temp.send(a, b), pushed);
  UPDATE public.chat_mutes SET muted_until = clock_timestamp() WHERE user_id = b AND buddy_id = a;
  r := r || pg_temp.is('3b mute that ran out a moment before the message was stored: pushes', pg_temp.send(a, b), pushed);

  PERFORM pg_temp.mute(b, a, NULL);
  r := r || pg_temp.is('4a "until turned off" is stored as NULL', (SELECT count(*)::text FROM public.chat_mutes WHERE user_id = b AND buddy_id = a AND muted_until IS NULL), '1');
  r := r || pg_temp.is('4b [fix] mute until turned off: no push', pg_temp.send(a, b, m4), silent);
  PERFORM pg_temp.u(b, format('SELECT public.mark_read(%L)::text', (SELECT friendship_id FROM public.chat_messages WHERE id = m4)));
  r := r || pg_temp.is('4c B can read the muted message: read state moves past it', (SELECT (cr.last_read_at >= m.created_at)::text FROM public.chat_reads cr
              JOIN public.chat_messages m ON m.friendship_id = cr.friendship_id WHERE cr.user_id = b AND m.id = m4), 'true');
  PERFORM pg_temp.unmute(b, a);
  r := r || pg_temp.is('10 a retry of a stored message, muted then unmuted: no late push', pg_temp.send(a, b, m4),
              'ok duplicate fields 4+6, stored 1, in thread 1, broadcast 1, push 0');

  PERFORM pg_temp.mute(b, a, interval '8 hours');
  r := r || pg_temp.is('8a [fix] B mutes A: no push', pg_temp.send(a, b), silent);
  PERFORM pg_temp.unmute(b, a);
  r := r || pg_temp.is('8b B unmutes A: pushes again', pg_temp.send(a, b), pushed);

  PERFORM pg_temp.mute(a, b, NULL);
  r := r || pg_temp.is('5 only the sender A muted B: B still gets the push', pg_temp.send(a, b), pushed);
  PERFORM pg_temp.unmute(a, b);

  PERFORM pg_temp.mute(b, c, NULL);
  r := r || pg_temp.is('6 B muted C, A sends: pushes', pg_temp.send(a, b), pushed);
  r := r || pg_temp.is('7a [fix] B muted C, C sends: no push', pg_temp.send(c, b), silent);
  DELETE FROM pg_temp.push_log;
  FOR i IN 2..20 LOOP t := pg_temp.send(c, b); END LOOP;
  r := r || pg_temp.is('7b [fix] C''s 20th message in the minute is accepted, still no push', t, silent);
  r := r || pg_temp.is('7c [fix] none of those 19 pushed', (SELECT count(*)::text FROM pg_temp.push_log), '0');
  r := r || pg_temp.is('7d muted messages count for the rate limit: the 21st is refused', pg_temp.send(c, b),
              'rate_limited, stored 0, in thread 0, broadcast 0, push 0');

  -- Blocked, with no mute between A and B, so the mute cannot be what stops the push.
  r := r || pg_temp.is('11a no mute left between A and B', (SELECT count(*)::text FROM public.chat_mutes WHERE a IN (user_id, buddy_id)), '0');
  INSERT INTO public.chat_blocks (blocker_id, blocked_id) VALUES (b, a);
  r := r || pg_temp.is('11b block row while still buddies', pg_temp.send(a, b), 'blocked, stored 0, in thread 0, broadcast 0, push 0');
  DELETE FROM public.chat_blocks WHERE blocker_id = b;
  r := r || pg_temp.is('12a B blocks A, a pair with full history', pg_temp.u(b, format('SELECT public.block_buddy(%L)::text', a)), 'true');
  r := r || pg_temp.is('12b A sends after the block', pg_temp.send(a, b), 'not_buddies, stored 0, in thread 0, broadcast 0, push 0');
  r := r || pg_temp.is('12c B sends after the block', pg_temp.send(b, a), 'not_buddies, stored 0, in thread 0, broadcast 0, push 0');

  SELECT concat_ws(' ', 'definer ' || prosecdef, proconfig::text, 'authenticated ' || has_function_privilege('authenticated', oid, 'EXECUTE'),
                   'anon ' || has_function_privilege('anon', oid, 'EXECUTE'), 'public ' || has_function_privilege('public', oid, 'EXECUTE'))
    INTO t FROM pg_proc WHERE oid = 'public.send_chat_message(uuid,uuid,text)'::regprocedure;
  r := r || pg_temp.is('14 definer, search_path and grants', t, 'definer true {"search_path=\"\""} authenticated true anon false public false');

  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$suite$;
ROLLBACK;
