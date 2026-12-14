-- Test for supabase/migrations/20261214140000_end_invites_on_removal.sql.
-- Without the migration the lines marked [fix] FAIL: the person who accepted an invite rebuilds a removed pair alone.
-- With it every line is PASS.
-- Run ONLY on a local Supabase loaded with a live schema dump (recipe: dev/chat/chat_v1_test.sql header):
--   docker exec -i <db container> psql -U postgres -d postgres < dev/chat/repair_hole_test.sql
-- The bypass lines (G) need the table grants of live: on a local stack, clear the default anon/authenticated grants
-- and replay the GRANT lines of the dump first. G0 fails when that was not done.
-- The first statement refuses a database with more than 10 profiles. Nothing persists: the last block ends in a RAISE
-- that carries the results. _send_push is stubbed, so no push is sent.
-- Every pair is made the way the app does it (create_invite, accept_invite, create_invite_team), then given workouts,
-- workout history, check-ins, streak events and messages. The two-session races are not here: they need commits.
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
DECLARE v uuid := gen_random_uuid(); n text := 'zzrep_' || left(replace(v::text, '-', ''), 12);
BEGIN
  INSERT INTO auth.users (id, email, created_at) VALUES (v, n || '@example.invalid', now());
  INSERT INTO public.user_profiles (id, age, username, display_name) VALUES (v, 30, n, 'Repair Test');
  RETURN v;
END $$;
-- Run SQL as a user. A SELECT returns its value, a write 'ok <rows>', a refusal 'ERR:<sqlstate> <message>'.
CREATE FUNCTION pg_temp.u(p_uid uuid, p_sql text, p_role text DEFAULT 'authenticated') RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text; k bigint;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', p_role)::text, true);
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
CREATE FUNCTION pg_temp.removes(x uuid, y uuid) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.u(x, format('SELECT public.remove_friend(%L)::text', y)) $$;
CREATE FUNCTION pg_temp.blocks(x uuid, y uuid) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.u(x, format('SELECT public.block_buddy(%L)::text', y)) $$;
CREATE FUNCTION pg_temp.unblocks(x uuid, y uuid) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.u(x, format('SELECT public.unblock_user(%L)::text', y)) $$;
CREATE FUNCTION pg_temp.asks(x uuid, y uuid) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(x, format('INSERT INTO public.friendships (user_id, friend_id, status) VALUES (%L, %L, ''pending'')', x, y)) $$;
-- y accepts x's request, then makes the team, as acceptFriendRequest does.
CREATE FUNCTION pg_temp.agrees(y uuid, x uuid) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(y, format('UPDATE public.friendships SET status = ''accepted'' WHERE user_id = %L AND friend_id = %L', x, y))
         || ', created ' || coalesce((pg_temp.u(y, format('SELECT public.create_buddy_team(%L)::text', x))::jsonb)->>'created', 'NULL') $$;

-- What the pair has: friendships / shared teams / streak number / check-ins / streak events / messages y can read.
CREATE FUNCTION pg_temp.has(x uuid, y uuid) RETURNS text LANGUAGE sql AS $$
  WITH t AS (SELECT p.team_id FROM public.team_members p JOIN public.team_members q ON q.team_id = p.team_id WHERE p.user_id = x AND q.user_id = y)
  SELECT concat_ws('/',
    (SELECT count(*) FROM public.friendships WHERE status = 'accepted' AND ((user_id = x AND friend_id = y) OR (user_id = y AND friend_id = x))),
    (SELECT count(*) FROM t), coalesce((SELECT sum(current_streak) FROM public.team_streaks WHERE team_id IN (SELECT team_id FROM t)), 0),
    (SELECT count(*) FROM public.daily_team_checkins c JOIN public.team_streaks s ON s.id = c.team_streak_id WHERE s.team_id IN (SELECT team_id FROM t)),
    (SELECT count(*) FROM public.streak_events WHERE team_id IN (SELECT team_id FROM t)),
    jsonb_array_length(pg_temp.u(y, format('SELECT public.get_chat_messages(%L)::text', x))::jsonb->'messages')) $$;

-- A pair made by link, with everything a real one has. has() is then 1/1/3/4/2/2.
CREATE FUNCTION pg_temp.pair(x uuid, y uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE t uuid; s uuid; f uuid;
BEGIN
  IF pg_temp.accept(y, pg_temp.link(x)) IS DISTINCT FROM x::text THEN RAISE EXCEPTION 'fixture: accept'; END IF;
  t := pg_temp.team(x, y)::uuid;
  UPDATE public.team_streaks SET current_streak = 3, longest_streak = 3, last_workout_date = current_date - 1 WHERE team_id = t RETURNING id INTO s;
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time)
  SELECT s, u, d, now() FROM unnest(ARRAY[x, y]) u, unnest(ARRAY[current_date - 2, current_date - 1]) d;
  INSERT INTO public.streak_events (user_id, team_id, kind, lost_streak, missed_user_id) VALUES (x, t, 'friend', 4, y), (y, t, 'friend', 4, x);
  INSERT INTO public.workouts (user_id, buddy_id, workout_type, workout_date, workout_time, status, buddy_status, planned_duration_minutes, actual_duration_minutes)
  VALUES (x, y, 'Strength', current_date - 1, '10:00', 'completed', 'accepted', 45, 45), (y, x, 'Cardio', current_date + 2, '10:00', 'scheduled', 'pending', 60, NULL);
  INSERT INTO public.workout_logs (user_id, workout_date, workout_time, workout_name, workout_category, actual_duration_minutes, buddy_id, team_id)
  VALUES (x, current_date - 1, now(), 'zz log', 'Strength', 45, y, t), (y, current_date - 1, now(), 'zz log', 'Strength', 45, x, t);
  SELECT id INTO f FROM public.friendships WHERE user_id = x AND friend_id = y;
  INSERT INTO public.chat_messages (id, friendship_id, sender_id, recipient_id, body)
  VALUES (gen_random_uuid(), f, x, y, 'zz one'), (gen_random_uuid(), f, y, x, 'zz two');
  RETURN t;
END $$;

DO $suite$
DECLARE
  r text[] := ARRAY[]::text[];
  no CONSTANT text := 'ERR:P0001 no_accepted_invite';
  full_pair CONSTANT text := '1/1/3/4/2/2'; fresh CONSTANT text := '1/1/0/0/0/0'; gone CONSTANT text := '0/0/0/0/0/0';
  coach CONSTANT uuid := '00000000-0000-0000-0000-000000000001';
  a uuid; b uuid; c uuid; d uuid; t text; t2 text; code text; old_code text; before text; team uuid; s uuid;
BEGIN
  -- 1 to 3. What must keep working.
  a := pg_temp.usr(); b := pg_temp.usr();
  r := r || pg_temp.is('1a first pairing: B accepts A''s link', pg_temp.accept(b, pg_temp.link(a)), a::text);
  t := pg_temp.team(a, b);
  r := r || pg_temp.ok('1b first pairing: B makes the team', t NOT LIKE 'ERR%', t);
  r := r || pg_temp.is('1c first pairing: one buddy, one team, streak 0', pg_temp.has(a, b), fresh);
  r := r || pg_temp.is('2 a retry while paired returns the same team', pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), t || ' ' || fresh);
  a := pg_temp.usr(); b := pg_temp.usr();
  t := pg_temp.accept(b, pg_temp.link(a));
  t := pg_temp.team(a, b);   -- the launch retry, after a team creation that never reached the server
  r := r || pg_temp.is('3 accepted but no team yet: a later retry still pairs', pg_temp.has(a, b), fresh);

  -- 4, 5. Removal, then the old accepter tries alone.
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  r := r || pg_temp.is('4a fixture has the full history', pg_temp.has(a, b), full_pair);
  r := r || pg_temp.is('4b A removes B', pg_temp.removes(a, b) || ' ' || pg_temp.has(a, b), 'true ' || gone);
  r := r || pg_temp.is('4c [fix] A removed B: B cannot rebuild alone', pg_temp.team(a, b), no);
  r := r || pg_temp.is('4d [fix] nothing came back', pg_temp.has(a, b), gone);
  r := r || pg_temp.is('4e workout history is kept', (SELECT count(*)::text FROM public.workout_logs WHERE user_id IN (a, b)), '2');
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.removes(b, a);
  r := r || pg_temp.is('5 [fix] B removed A: B cannot rebuild alone', pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), no || ' ' || gone);

  -- 6. More than one accepted invite between the two.
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  r := r || pg_temp.is('6a B accepts a second link from A while paired', pg_temp.accept(b, pg_temp.link(a)), a::text);
  r := r || pg_temp.is('6b A accepts a link from B while paired', pg_temp.accept(a, pg_temp.link(b)), b::text);
  t := pg_temp.removes(a, b);
  r := r || pg_temp.is('6c [fix] B cannot use either old invite', pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), no || ' ' || gone);
  BEGIN   -- undone, so 6d does not see a team 6c's hole made
    DELETE FROM public.buddy_teams WHERE id IN (SELECT team_id FROM public.team_members WHERE user_id = a);
    t := pg_temp.team(b, a);
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL;
  END;
  r := r || pg_temp.is('6d [fix] nor can A use the one from B', t, no);

  -- 7, 8. Block, unblock, then the old accepter tries alone.
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.blocks(a, b); t := pg_temp.unblocks(a, b);
  r := r || pg_temp.is('7a [fix] A blocked and unblocked B: B cannot rebuild alone', t || ' ' || pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), 'true ' || no || ' ' || gone);
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.blocks(b, a); t := pg_temp.unblocks(b, a);
  r := r || pg_temp.is('7b [fix] B blocked and unblocked A: B cannot rebuild alone', t || ' ' || pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), 'true ' || no || ' ' || gone);
  a := pg_temp.usr(); b := pg_temp.usr();
  t := pg_temp.accept(b, pg_temp.link(a));
  t := pg_temp.blocks(a, b); t := pg_temp.unblocks(a, b);
  r := r || pg_temp.is('8 [fix] accepted but no team, then block and unblock: B cannot pair alone', t || ' ' || pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), 'true ' || no || ' ' || gone);

  -- 9. Removal, then a new link from the other side. It starts fresh, and a second removal ends that one too.
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.removes(a, b);
  r := r || pg_temp.is('9a after a removal B can accept a new link from A', pg_temp.accept(b, pg_temp.link(a)), a::text);
  t := pg_temp.team(a, b);
  r := r || pg_temp.ok('9b and gets a new team', t NOT LIKE 'ERR%' AND t <> team::text, t);
  r := r || pg_temp.is('9c fresh: streak 0, no old check-ins, events or messages', pg_temp.has(a, b), fresh);
  t := pg_temp.removes(a, b);
  r := r || pg_temp.is('9d [fix] removed again: the second invite has ended too', pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), no || ' ' || gone);

  -- 10. Removal or block and unblock, then a buddy request the other accepts.
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.removes(a, b);
  r := r || pg_temp.is('10a after a removal B asks, A accepts', pg_temp.asks(b, a) || ', ' || pg_temp.agrees(a, b) || ' ' || pg_temp.has(a, b), 'ok 1, ok 1, created true ' || fresh);
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.blocks(a, b); t := pg_temp.unblocks(a, b);
  r := r || pg_temp.is('10b after block and unblock B asks, A accepts', pg_temp.asks(b, a) || ', ' || pg_temp.agrees(a, b) || ' ' || pg_temp.has(a, b), 'ok 1, ok 1, created true ' || fresh);

  -- 11. While the block is on: no link, no request, no team, both ways.
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.accept(a, pg_temp.link(b));
  t := pg_temp.blocks(a, b);
  r := r || pg_temp.is('11a links refused (NULL) both ways', coalesce(pg_temp.accept(b, pg_temp.link(a)), 'NULL') || '/' || coalesce(pg_temp.accept(a, pg_temp.link(b)), 'NULL'), 'NULL/NULL');
  r := r || pg_temp.is('11b requests refused both ways', pg_temp.asks(b, a) || '/' || pg_temp.asks(a, b), 'ERR:P0001 invite_unavailable/ERR:P0001 invite_unavailable');
  t := pg_temp.team(a, b); t2 := pg_temp.team(b, a);
  r := r || pg_temp.ok('11c team refused both ways', t LIKE 'ERR:P0001%' AND t2 LIKE 'ERR:P0001%' AND pg_temp.has(a, b) = gone, t || '/' || t2);

  -- 12. A's Coach Max team and A's other buddy are untouched by a removal and a block.
  INSERT INTO public.user_profiles (id, age, username, display_name, is_bot) VALUES (coach, 30, 'zzrep_coach', 'Coach Max', true) ON CONFLICT (id) DO NOTHING;
  a := pg_temp.usr(); b := pg_temp.usr(); c := pg_temp.usr(); d := pg_temp.usr();
  t := pg_temp.u(a, 'SELECT public.ensure_coach_max_team()::text');
  r := r || pg_temp.ok('12a A has a Coach Max team', t NOT LIKE 'ERR%', t);
  team := pg_temp.pair(a, d);
  SELECT md5(string_agg(x::text, '|' ORDER BY x::text)) INTO before FROM (
    SELECT to_jsonb(m) || to_jsonb(q) || to_jsonb(k) x FROM public.team_members m JOIN public.buddy_teams q ON q.id = m.team_id JOIN public.team_streaks k ON k.team_id = q.id
    WHERE m.team_id IN (SELECT team_id FROM public.team_members WHERE user_id = a)
    UNION ALL SELECT to_jsonb(i) FROM public.invites i WHERE inviter_id = a) z;
  PERFORM pg_temp.pair(a, b), pg_temp.pair(a, c);
  t := pg_temp.removes(a, b) || pg_temp.blocks(a, c);
  DELETE FROM public.invites WHERE inviter_id = a AND accepted_by IN (b, c);   -- leaves D's, which must be unchanged
  SELECT md5(string_agg(x::text, '|' ORDER BY x::text)) INTO t2 FROM (
    SELECT to_jsonb(m) || to_jsonb(q) || to_jsonb(k) x FROM public.team_members m JOIN public.buddy_teams q ON q.id = m.team_id JOIN public.team_streaks k ON k.team_id = q.id
    WHERE m.team_id IN (SELECT team_id FROM public.team_members WHERE user_id = a)
    UNION ALL SELECT to_jsonb(i) FROM public.invites i WHERE inviter_id = a) z;
  r := r || pg_temp.is('12b Coach Max team, the other pair and its invite unchanged', t || ' ' || t2, 'truetrue ' || before);
  r := r || pg_temp.is('12c the other buddy''s retry still returns their team', pg_temp.team(a, d) || ' ' || pg_temp.has(a, d), team || ' ' || full_pair);

  -- 13. Coins: B joined through A's link, was removed, then checks in on two days with someone else. The welcome bonus
  -- (B, 20) and the inviter reward (A, 20) are still paid once each.
  a := pg_temp.usr(); b := pg_temp.usr(); c := pg_temp.usr();
  code := pg_temp.link(a);
  UPDATE public.invites SET created_at = now() - interval '1 day' WHERE inviter_id = a;   -- older than B's account
  t := pg_temp.accept(b, code); t := pg_temp.team(a, b); t := pg_temp.removes(a, b);
  t := pg_temp.asks(c, b); t := pg_temp.agrees(b, c);
  SELECT k.id INTO s FROM public.team_streaks k JOIN public.team_members m ON m.team_id = k.team_id WHERE m.user_id = c;
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time) VALUES (s, b, current_date - 1, now());
  INSERT INTO public.daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time) VALUES (s, b, current_date, now());
  SELECT string_agg(transaction_type || ' ' || amount || ' ' || CASE user_id WHEN a THEN 'A' ELSE 'B' END, ', ' ORDER BY transaction_type) INTO t
  FROM public.coin_transactions WHERE user_id IN (a, b) AND transaction_type LIKE 'invite%';
  r := r || pg_temp.is('13 welcome bonus and inviter reward are unchanged by a removal', t, 'invite_bonus 20 B, invite_reward 20 A');

  -- G. Bypass: after a removal B tries to make or reopen an invite from A by writing to the table.
  r := r || pg_temp.is('G0 no client role may update, delete or truncate invites, not even one column',
    coalesce((SELECT string_agg(x || ' ' || p, ', ') FROM unnest(ARRAY['anon', 'authenticated']) x, unnest(ARRAY['UPDATE', 'DELETE', 'TRUNCATE']) p WHERE has_table_privilege(x, 'public.invites', p)), 'none')
    || '/' || coalesce((SELECT string_agg(x, ', ') FROM unnest(ARRAY['anon', 'authenticated']) x WHERE has_any_column_privilege(x, 'public.invites', 'UPDATE')), 'none'), 'none/none');
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  t := pg_temp.removes(a, b);
  old_code := pg_temp.link(a);   -- A's own unused link; B does not have the code
  t := pg_temp.u(b, format('INSERT INTO public.invites (code, inviter_id, accepted_by, status, accepted_at) VALUES (''ZZFORGE1'', %L, %L, ''accepted'', now())', a, b));
  r := r || pg_temp.ok('G1 B inserts an accepted invite from A', t LIKE 'ERR:42501%', t);
  t := pg_temp.u(b, format('INSERT INTO public.invites (code, inviter_id) VALUES (''ZZFORGE2'', %L)', a));
  r := r || pg_temp.ok('G2 B inserts a pending invite from A', t LIKE 'ERR:42501%', t);
  t := pg_temp.u(b, format('INSERT INTO public.invites (code, inviter_id, accepted_by, status) VALUES (''ZZFORGE3'', %L, %L, ''accepted'')', a, b), 'anon');
  r := r || pg_temp.ok('G3 the same as anon', t LIKE 'ERR:42501%', t);
  r := r || pg_temp.is('G4 B asks create_invite for a link from A', pg_temp.u(b, format('SELECT public.create_invite(%L)', a)), 'ERR:P0001 not_authorized');
  -- Rows where B is the inviter must never pair B with A.
  t := pg_temp.u(b, format('INSERT INTO public.invites (code, inviter_id, accepted_by, status, accepted_at) VALUES (''ZZFORGE4'', %L, %L, ''accepted'', now())', b, a))
    || pg_temp.u(b, format('INSERT INTO public.invites (code, inviter_id, accepted_by, status, accepted_at) VALUES (''ZZFORGE5'', %L, %L, ''accepted'', now())', b, b));
  r := r || pg_temp.is('G5 [fix] after trying rows with B as the inviter, B still cannot pair', pg_temp.team(a, b), no);
  r := r || pg_temp.is('G6 nor in A''s name', pg_temp.u(b, format('SELECT public.create_invite_team(%L, %L)::text', b, a)), 'ERR:P0001 not_authorized');
  t := pg_temp.u(b, format('UPDATE public.invites SET inviter_id = %L, accepted_by = %L WHERE code = ''ZZFORGE5''', a, b));
  r := r || pg_temp.ok('G7 B turns the own row into one from A', t LIKE 'ERR:42501%', t);
  t := pg_temp.u(b, format('UPDATE public.invites SET status = ''accepted'', accepted_by = %L WHERE code = %L', b, old_code));
  r := r || pg_temp.ok('G8 B updates the status of A''s link', t LIKE 'ERR:42501%', t);
  t := pg_temp.u(b, format('UPDATE public.invites SET ended_at = NULL WHERE accepted_by = %L', b));
  r := r || pg_temp.ok('G9 [fix] B clears ended_at (without the migration there is no such column)', t LIKE 'ERR:42501%', t);
  t := pg_temp.u(b, format('INSERT INTO public.invites (code, inviter_id, accepted_by, status) VALUES (%L, %L, %L, ''accepted'') ON CONFLICT (code) DO UPDATE SET status = ''accepted'', accepted_by = EXCLUDED.accepted_by', old_code, b, b));
  r := r || pg_temp.ok('G10 B upserts over A''s link', t LIKE 'ERR:42501%', t);
  t := pg_temp.u(b, format('DELETE FROM public.invites WHERE accepted_by = %L', b));
  r := r || pg_temp.ok('G11 B deletes the ended invite', t LIKE 'ERR:42501%', t);
  r := r || pg_temp.is('G12 B cannot read the code of A''s unused link', pg_temp.u(b, format('SELECT count(*)::text FROM public.invites WHERE inviter_id = %L AND status = ''pending''', a)), '0');
  r := r || pg_temp.is('G13 [fix] after all of it there is no pair', pg_temp.team(a, b) || ' ' || pg_temp.has(a, b), no || ' ' || gone);

  -- L. Known leftover (owner, 2026-12-14): a link A made before the removal and B had not used still works for 7 days.
  a := pg_temp.usr(); b := pg_temp.usr(); team := pg_temp.pair(a, b);
  old_code := pg_temp.link(a);
  t := pg_temp.removes(a, b);
  t := pg_temp.accept(b, old_code); t2 := pg_temp.team(a, b);
  r := r || pg_temp.is('L1 known leftover: an older unused link still pairs, and starts fresh', (t = a::text)::text || ' ' || pg_temp.has(a, b), 'true ' || fresh);

  -- S. Security of the three functions.
  SELECT string_agg(p.proname || ' secdef=' || p.prosecdef || ' ' || p.proconfig::text || ' anon=' || has_function_privilege('anon', p.oid, 'EXECUTE')
                    || ' public=' || has_function_privilege('public', p.oid, 'EXECUTE') || ' auth=' || has_function_privilege('authenticated', p.oid, 'EXECUTE'), '; ' ORDER BY p.proname) INTO t
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('block_buddy', 'create_invite_team', 'remove_friend');
  r := r || pg_temp.is('S1 SECURITY DEFINER, search_path and grants', t,
    'block_buddy secdef=true {"search_path=\"\""} anon=false public=false auth=true; create_invite_team secdef=true {search_path=public} anon=false public=false auth=true; remove_friend secdef=true {search_path=public} anon=false public=false auth=true');

  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$suite$;
ROLLBACK;
