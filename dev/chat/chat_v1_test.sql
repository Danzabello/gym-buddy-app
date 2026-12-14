-- Tests for supabase/migrations/20261208230000_chat_v1.sql (P7 phase 4), tests 1 to 9 of the phase brief.
-- Run ONLY on a Supabase development branch or another non-production copy where the migration is already applied:
--   psql "<branch connection string>" -f dev/chat/chat_v1_test.sql
-- or paste the whole file into the MCP execute_sql tool with the BRANCH project id. Never the linked project.
-- On a local `supabase start` stack, load a live schema dump first (the repo migrations cannot replay from scratch)
-- and skip 9b, which the local image cannot survive (see 9b):
--   psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" \
--     -c "SET chat_test.skip_anon_fncall = 'on'" -f dev/chat/chat_v1_test.sql     # -c and -f share one session
-- The first statement refuses a database that holds more than 50 profiles (production does).
-- Nothing persists: everything runs in one transaction that ends in a RAISE carrying the PASS/FAIL lines.
-- Role checks use dynamic SQL run as the role (pg_temp.u, from dev/audits/prepared/C1_chat_probe.sql), so no cached
-- plan from a privileged call can make them pass. For extra certainty, re-run 1d, 1f and 9b alone in a new session.
-- _send_push is stubbed for the transaction, so no push is sent.
BEGIN;
SET LOCAL lock_timeout = '5s';

DO $$ BEGIN
  IF (SELECT count(*) FROM public.user_profiles) > 50 THEN
    RAISE EXCEPTION 'refusing to run: this looks like production (more than 50 profiles)';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                             p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$ BEGIN RETURN true; END $f$;

-- Fixtures: 0 = A, 1 = B (A's buddy, with a shared team and streak), 2 = C (a stranger).
CREATE TEMP TABLE fx (n int PRIMARY KEY, id uuid NOT NULL DEFAULT gen_random_uuid());
INSERT INTO fx (n) SELECT generate_series(0, 2);
GRANT SELECT ON fx TO PUBLIC;
CREATE FUNCTION pg_temp.f(p_n int) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.fx WHERE n = p_n $$;
INSERT INTO public.user_profiles (id, age, username, display_name)
SELECT id, 30, 'zzchatv1_' || n || '_' || left(replace(id::text, '-', ''), 8), 'Chat Test ' || n FROM fx;
INSERT INTO public.friendships (user_id, friend_id, status) VALUES (pg_temp.f(0), pg_temp.f(1), 'accepted');
WITH t AS (
  INSERT INTO public.buddy_teams (team_name, is_coach_max_team, max_members, created_by)
  VALUES ('zz chat v1 test', false, 2, pg_temp.f(0)) RETURNING id
), m AS (
  INSERT INTO public.team_members (team_id, user_id, role)
  SELECT t.id, u, 'member' FROM t, unnest(ARRAY[pg_temp.f(0), pg_temp.f(1)]) u
)
INSERT INTO public.team_streaks (team_id, current_streak, longest_streak, is_active) SELECT id, 3, 3, true FROM t;

-- Run SQL as a user (JWT claims + role), return its text result or 'ERR:<sqlstate> <message>'.
CREATE FUNCTION pg_temp.u(p_uid uuid, p_sql text, p_role text DEFAULT 'authenticated')
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text;
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN p_uid IS NULL THEN json_build_object('role', p_role)::text
         ELSE json_build_object('sub', p_uid, 'role', p_role)::text END, true);
  BEGIN
    EXECUTE format('SET LOCAL ROLE %I', p_role);
    -- Only a SELECT returns a row. An INSERT probe carries no RETURNING (it would need a column grant), and
    -- EXECUTE ... INTO on it raises 42601, which would read as the policy allowing the write. Such a probe
    -- returns NULL when it succeeds.
    IF btrim(p_sql) ILIKE 'SELECT%' THEN
      EXECUTE p_sql INTO r;
    ELSE
      EXECUTE p_sql;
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
  SELECT CASE WHEN coalesce(p_ok, false) THEN 'PASS ' ELSE 'FAIL ' END || p_t
         || CASE WHEN coalesce(p_info, '') <> '' THEN ' -> ' || p_info ELSE '' END $$;
CREATE FUNCTION pg_temp.is(p_t text, p_got text, p_want text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.ok(p_t, p_got IS NOT DISTINCT FROM p_want,
                    'got ' || coalesce(p_got, 'NULL') || CASE WHEN p_got IS DISTINCT FROM p_want THEN ', want ' || coalesce(p_want, 'NULL') ELSE '' END) $$;
CREATE FUNCTION pg_temp.j(p_t text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT CASE WHEN p_t IS NULL OR p_t LIKE 'ERR:%' THEN jsonb_build_object('err', p_t) ELSE p_t::jsonb END $$;
CREATE FUNCTION pg_temp.send(p_from uuid, p_to uuid, p_body text, p_id uuid DEFAULT gen_random_uuid()) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.j(pg_temp.u(p_from, format('SELECT public.send_chat_message(%L, %L, %L)::text', p_id, p_to, p_body))) $$;
CREATE FUNCTION pg_temp.got(p_as uuid, p_buddy uuid) RETURNS int LANGUAGE sql AS $$
  SELECT coalesce(jsonb_array_length(pg_temp.j(pg_temp.u(p_as, format('SELECT public.get_chat_messages(%L)::text', p_buddy)))->'messages'), -1) $$;
CREATE FUNCTION pg_temp.cnt(p_from_where text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE n text; BEGIN EXECUTE 'SELECT count(*)::text FROM ' || p_from_where INTO n; RETURN n; END $$;
CREATE FUNCTION pg_temp.pair(a uuid, b uuid) RETURNS text LANGUAGE sql AS $$
  SELECT format('public.friendships WHERE (user_id = %L AND friend_id = %L) OR (user_id = %L AND friend_id = %L)', a, b, b, a) $$;

DO $suite$
DECLARE
  r    text[] := ARRAY[]::text[];
  a    uuid := pg_temp.f(0); b uuid := pg_temp.f(1); c uuid := pg_temp.f(2);
  fid  uuid; fid2 uuid; team uuid; m1 uuid := gen_random_uuid();
  j    jsonb; t text; t1 text; t2 text; code text; i int; topic text;
BEGIN
  SELECT id INTO fid FROM public.friendships WHERE user_id = a AND friend_id = b;
  SELECT team_id INTO team FROM public.team_members WHERE user_id = a;
  topic := 'chat:' || fid::text;

  -- 1. A sends to B; C (not a buddy) can't send or read.
  j := pg_temp.send(a, b, 'hello there', m1);
  r := r || pg_temp.ok('1a A sends to B', (j->>'ok')::boolean, j::text);
  r := r || pg_temp.is('1b B loads it', pg_temp.got(b, a)::text, '1');
  r := r || pg_temp.is('1c C cannot send to B', pg_temp.send(c, b, 'hi')->>'reason', 'not_buddies');
  r := r || pg_temp.is('1d C reads no chat_messages rows', pg_temp.u(c, 'SELECT count(*)::text FROM public.chat_messages'), '0');
  r := r || pg_temp.is('1e C gets nothing from get_chat_messages(A)', pg_temp.got(c, a)::text, '0');
  t := pg_temp.u(c, format('INSERT INTO public.chat_messages (id, friendship_id, sender_id, recipient_id, body) VALUES (gen_random_uuid(), %L, %L, %L, %L)', fid, c, b, 'x'));
  r := r || pg_temp.ok('1f C cannot insert into chat_messages directly', t LIKE 'ERR:42501%', t);
  PERFORM set_config('realtime.topic', topic, true);
  t := 'SELECT count(*)::text FROM realtime.messages WHERE topic = ' || quote_literal(topic) || ' AND event = ''message''';
  r := r || pg_temp.is('1g conversation topic readable by A / B / C', pg_temp.u(a, t) || '/' || pg_temp.u(b, t) || '/' || pg_temp.u(c, t), '1/1/0');
  r := r || pg_temp.is('1h no broadcast carries message text',
                       pg_temp.cnt(format('realtime.messages WHERE topic = %L AND payload::text LIKE %L', topic, '%hello there%')), '0');
  r := r || pg_temp.is('1i conversation_id returned to A', pg_temp.j(pg_temp.u(a, format('SELECT public.get_chat_messages(%L)::text', b)))->>'conversation_id', fid::text);

  -- 2. Read state.
  t1 := pg_temp.u(b, format('SELECT public.mark_read(%L)::text', fid));
  r := r || pg_temp.ok('2a B mark_read', t1 IS NOT NULL AND t1 NOT LIKE 'ERR:%', t1);
  r := r || pg_temp.is('2b A sees B''s last_read_at',
                       pg_temp.u(a, format('SELECT last_read_at::text FROM public.chat_reads WHERE friendship_id = %L AND user_id = %L', fid, b)), t1);
  r := r || pg_temp.is('2c C sees no chat_reads rows', pg_temp.u(c, 'SELECT count(*)::text FROM public.chat_reads'), '0');
  t := pg_temp.u(c, format('SELECT public.mark_read(%L)::text', fid));
  r := r || pg_temp.ok('2d C cannot mark_read the conversation', t LIKE 'ERR:%not_a_member%', t);
  UPDATE public.chat_reads SET last_read_at = now() + interval '1 hour' WHERE friendship_id = fid AND user_id = b;
  t2 := pg_temp.u(b, format('SELECT public.mark_read(%L)::text', fid));
  r := r || pg_temp.ok('2e last_read_at never goes backwards', t2 NOT LIKE 'ERR:%' AND t2::timestamptz = now() + interval '1 hour', t2);
  r := r || pg_temp.ok('2f get_chat_messages gives A the buddy read time',
                       (pg_temp.j(pg_temp.u(a, format('SELECT public.get_chat_messages(%L)::text', b)))->>'buddy_last_read_at')::timestamptz = now() + interval '1 hour');
  t := 'SELECT count(*)::text FROM realtime.messages WHERE topic = ' || quote_literal(topic) || ' AND event = ''read''';
  -- 2a wrote and broadcast; 2e had nothing new to mark, so it did neither.
  r := r || pg_temp.is('2g one read broadcast, readable by A and B, not C', pg_temp.u(a, t) || '/' || pg_temp.u(b, t) || '/' || pg_temp.u(c, t), '1/1/0');
  j := pg_temp.send(a, b, 'after the read');
  UPDATE public.chat_reads SET last_read_at = now() - interval '1 hour' WHERE friendship_id = fid AND user_id = b;
  t2 := pg_temp.u(b, format('SELECT public.mark_read(%L)::text', fid));
  r := r || pg_temp.ok('2i a new incoming message makes mark_read move the time forward and broadcast',
                       t2 NOT LIKE 'ERR:%' AND t2::timestamptz > now() AND pg_temp.u(a, t) = '2', t2);
  t := pg_temp.u(c, format('INSERT INTO public.chat_reads (friendship_id, user_id, last_read_at) VALUES (%L, %L, now())', fid, c));
  r := r || pg_temp.ok('2h nobody writes chat_reads directly', t LIKE 'ERR:42501%', t);

  -- 3. Length and rate limit. A has sent 2 so far (1a, 2i); 3b is the 3rd, the loop brings it to 20.
  r := r || pg_temp.is('3a 501 chars refused', pg_temp.send(a, b, repeat('x', 501))->>'reason', 'too_long');
  r := r || pg_temp.is('3b 500 chars accepted', pg_temp.send(a, b, repeat('x', 500))->>'ok', 'true');
  FOR i IN 1..17 LOOP j := pg_temp.send(a, b, 'n' || i); END LOOP;
  r := r || pg_temp.ok('3c the 20th message in the minute is accepted', (j->>'ok')::boolean, j::text);
  j := pg_temp.send(a, b, 'twenty-first');
  r := r || pg_temp.ok('3d the 21st message in a minute is refused',
                       j->>'reason' = 'rate_limited' AND (j->>'retry_after_seconds')::int BETWEEN 1 AND 60, j::text);

  -- 4. Mute.
  t := pg_temp.u(a, format('SELECT public.set_chat_mute(%L, now() + interval ''8 hours'')::text', b));
  r := r || pg_temp.ok('4a A mutes B for 8 hours', t IS NOT NULL AND t NOT LIKE 'ERR:%', t);
  r := r || pg_temp.is('4b A reads the own mute row', pg_temp.u(a, 'SELECT count(*)::text FROM public.chat_mutes'), '1');
  r := r || pg_temp.is('4c B cannot see A''s mute row', pg_temp.u(b, 'SELECT count(*)::text FROM public.chat_mutes'), '0');
  t := pg_temp.u(a, format('SELECT public.set_chat_mute(%L, NULL)::text', b));
  r := r || pg_temp.is('4d until turned off stores NULL',
                       pg_temp.cnt(format('public.chat_mutes WHERE user_id = %L AND buddy_id = %L AND muted_until IS NULL', a, b)), '1');
  t := pg_temp.u(a, format('SELECT public.clear_chat_mute(%L)::text', b));
  r := r || pg_temp.is('4e clear removes it', pg_temp.cnt(format('public.chat_mutes WHERE user_id = %L', a)), '0');
  t := pg_temp.u(a, format('SELECT public.set_chat_mute(%L, NULL)::text', c));
  r := r || pg_temp.ok('4f muting a non-buddy fails', t LIKE 'ERR:%not_buddies%', t);
  t := pg_temp.u(a, format('SELECT public.set_chat_mute(%L, now() - interval ''1 minute'')::text', b));
  r := r || pg_temp.ok('4g a mute in the past is refused', t LIKE 'ERR:%invalid_until%', t);
  t := pg_temp.u(a, format('INSERT INTO public.chat_mutes (user_id, buddy_id) VALUES (%L, %L)', a, c));
  r := r || pg_temp.ok('4h no direct insert into chat_mutes', t LIKE 'ERR:42501%', t);

  -- 5. A blocks B. Open workout invites both ways, plus an A-to-C invite that must not change.
  INSERT INTO public.workouts (user_id, buddy_id, workout_type, workout_date, workout_time, status, buddy_status, planned_duration_minutes)
  VALUES (a, b, 'Strength', current_date + 2, '10:00', 'scheduled', 'pending', 60),
         (b, a, 'Cardio',   current_date + 3, '10:00', 'scheduled', 'pending', 60),
         (a, c, 'Yoga',     current_date + 4, '10:00', 'scheduled', 'pending', 60);
  -- The invite B joined A through, accepted before the block as in real use. 7x tries it again.
  INSERT INTO public.invites (inviter_id, code, status, accepted_by, accepted_at) VALUES (a, 'ZZJOINAB', 'accepted', b, now() - interval '1 day');
  r := r || pg_temp.is('5a block_buddy', pg_temp.u(a, format('SELECT public.block_buddy(%L)::text', b)), 'true');
  r := r || pg_temp.is('5l both open invites between A and B closed as declined, the A-to-C invite untouched',
                       pg_temp.cnt(format('public.workouts WHERE ((user_id = %L AND buddy_id = %L) OR (user_id = %L AND buddy_id = %L)) AND status = %L AND buddy_status = %L AND closed_reason = %L', a, b, b, a, 'cancelled', 'declined', 'declined'))
                       || '/' || pg_temp.cnt(format('public.workouts WHERE user_id = %L AND buddy_id = %L AND status = %L AND buddy_status = %L', a, c, 'scheduled', 'pending')),
                       '2/1');
  t := pg_temp.u(b, format('SELECT public.accept_workout_invite(id)::text FROM public.workouts WHERE user_id = %L AND buddy_id = %L', a, b));
  r := r || pg_temp.ok('5m B can no longer accept A''s workout invite', t LIKE 'ERR:%wrong_state%', t);
  r := r || pg_temp.is('5b friendship gone', pg_temp.cnt(pg_temp.pair(a, b)), '0');
  r := r || pg_temp.is('5c streak / members / team gone, as remove_friend does',
                       pg_temp.cnt(format('public.team_streaks WHERE team_id = %L', team)) || '/'
                       || pg_temp.cnt(format('public.team_members WHERE team_id = %L', team)) || '/'
                       || pg_temp.cnt(format('public.buddy_teams WHERE id = %L', team)), '0/0/0');
  r := r || pg_temp.is('5d chat_blocks row present', pg_temp.cnt(format('public.chat_blocks WHERE blocker_id = %L AND blocked_id = %L', a, b)), '1');
  r := r || pg_temp.is('5e A cannot send', pg_temp.send(a, b, 'x')->>'reason', 'not_buddies');
  r := r || pg_temp.is('5f B cannot send', pg_temp.send(b, a, 'x')->>'reason', 'not_buddies');
  r := r || pg_temp.is('5g old messages hidden from A / B', pg_temp.got(a, b) || '/' || pg_temp.got(b, a), '0/0');
  r := r || pg_temp.is('5h read state went with the friendship', pg_temp.cnt(format('public.chat_reads WHERE friendship_id = %L', fid)), '0');
  r := r || pg_temp.is('5i B cannot read that A blocked them', pg_temp.u(b, 'SELECT count(*)::text FROM public.chat_blocks'), '0');
  r := r || pg_temp.is('5j a repeat block is idempotent', pg_temp.u(a, format('SELECT public.block_buddy(%L)::text', b)), 'true');
  t := 'SELECT count(*)::text FROM realtime.messages WHERE topic = ' || quote_literal(topic);
  r := r || pg_temp.is('5k the old topic is closed to A / B', pg_temp.u(a, t) || '/' || pg_temp.u(b, t), '0/0');

  -- 6. While blocked: no buddy request, no invite accept, no team invite, both directions; one generic error.
  t := pg_temp.u(b, format('INSERT INTO public.friendships (user_id, friend_id, status) VALUES (%L, %L, %L)', b, a, 'pending'));
  r := r || pg_temp.is('6a B cannot send A a buddy request', t, 'ERR:P0001 invite_unavailable');
  t := pg_temp.u(a, format('INSERT INTO public.friendships (user_id, friend_id, status) VALUES (%L, %L, %L)', a, b, 'pending'));
  r := r || pg_temp.is('6b A cannot send B a buddy request', t, 'ERR:P0001 invite_unavailable');
  code := pg_temp.u(a, format('SELECT public.create_invite(%L)', a));
  t := pg_temp.u(b, format('SELECT public.accept_invite(%L)::text', code));
  r := r || pg_temp.ok('6c B accepting A''s invite link gets the dead-code answer (NULL)', t IS NULL, t);
  r := r || pg_temp.is('6d A''s invite stays pending', pg_temp.cnt(format('public.invites WHERE code = %L AND status = %L', code, 'pending')), '1');
  r := r || pg_temp.is('6e the same code works for C, so the NULL came from the block',
                       pg_temp.u(c, format('SELECT public.accept_invite(%L)::text', code)), a::text);
  code := pg_temp.u(b, format('SELECT public.create_invite(%L)', b));
  t := pg_temp.u(a, format('SELECT public.accept_invite(%L)::text', code));
  r := r || pg_temp.ok('6f A accepting B''s invite link gets NULL', t IS NULL, t);
  INSERT INTO public.invites (inviter_id, code, status, accepted_by, accepted_at)
  VALUES (a, 'ZZCV1AB' || left(md5(random()::text), 1), 'accepted', b, now()),
         (b, 'ZZCV1BA' || left(md5(random()::text), 1), 'accepted', a, now());
  r := r || pg_temp.is('6g B cannot create a team invite with A',
                       pg_temp.u(b, format('SELECT public.create_invite_team(%L, %L)::text', a, b)), 'ERR:P0001 invite_unavailable');
  r := r || pg_temp.is('6h A cannot create a team invite with B',
                       pg_temp.u(a, format('SELECT public.create_invite_team(%L, %L)::text', b, a)), 'ERR:P0001 invite_unavailable');
  DELETE FROM public.invites i WHERE i.code LIKE 'ZZCV1%';   -- accepted during a block: only a fixture for 6g and 6h can do that

  -- 7. Unblock deletes the block only.
  r := r || pg_temp.is('7a B cannot lift A''s block', pg_temp.u(b, format('SELECT public.unblock_user(%L)::text', a)), 'false');
  r := r || pg_temp.is('7b A unblocks B', pg_temp.u(a, format('SELECT public.unblock_user(%L)::text', b)), 'true');
  r := r || pg_temp.is('7c block row gone', pg_temp.cnt(format('public.chat_blocks WHERE blocker_id = %L AND blocked_id = %L', a, b)), '0');
  r := r || pg_temp.is('7d friendship still gone', pg_temp.cnt(pg_temp.pair(a, b)), '0');
  -- Needs 20261214140000_end_invites_on_removal.sql; before it, B got a team back (was INFO 7x).
  BEGIN   -- undone, so a team made by the old function does not change the tests below
    t := pg_temp.u(b, format('SELECT public.create_invite_team(%L, %L)::text', a, b));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL;
  END;
  r := r || pg_temp.is('7x B cannot re-pair alone through the old accepted invite', t, 'ERR:P0001 no_accepted_invite');
  t := pg_temp.u(b, format('INSERT INTO public.friendships (user_id, friend_id, status) VALUES (%L, %L, %L)', b, a, 'pending'));
  r := r || pg_temp.ok('7e a fresh buddy request now works', t IS NULL, t);

  -- 8. The 24-hour purge, run as the text stored in cron.job.
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (a, c, 'accepted') RETURNING id INTO fid2;
  INSERT INTO public.chat_messages (id, friendship_id, sender_id, recipient_id, body, created_at)
  VALUES (gen_random_uuid(), fid2, a, c, 'zz old', now() - interval '25 hours'),
         (gen_random_uuid(), fid2, a, c, 'zz young', now() - interval '23 hours');
  i := pg_temp.cnt('public.chat_messages WHERE created_at >= now() - interval ''24 hours''')::int;
  EXECUTE (SELECT command FROM cron.job WHERE jobname = 'purge-chat-messages');
  r := r || pg_temp.is('8a the 25-hour-old row is deleted', pg_temp.cnt('public.chat_messages WHERE body = ''zz old'''), '0');
  r := r || pg_temp.is('8b the 23-hour-old row stays', pg_temp.cnt('public.chat_messages WHERE body = ''zz young'''), '1');
  r := r || pg_temp.is('8c every row under 24 hours stays',
                       pg_temp.cnt('public.chat_messages WHERE created_at >= now() - interval ''24 hours'''), i::text);

  -- 9. anon executes nothing; every new or replaced function pins search_path = ''.
  SELECT string_agg(s, ', ') INTO t
  FROM unnest(ARRAY['public.send_chat_message(uuid,uuid,text)', 'public.get_chat_messages(uuid)', 'public.mark_read(uuid)',
                    'public.set_chat_mute(uuid,timestamptz)', 'public.clear_chat_mute(uuid)', 'public.block_buddy(uuid)',
                    'public.unblock_user(uuid)', 'public.report_chat_message(uuid,text,text)', 'public.accept_invite(text)',
                    'public.create_invite_team(uuid,uuid)', 'public._chat_message_guard()', 'public._friendship_block_guard()']) s
  WHERE has_function_privilege('anon', s, 'EXECUTE') OR has_function_privilege('public', s, 'EXECUTE')
     OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = s::regprocedure
                    AND p.proconfig = CASE WHEN s IN ('public.accept_invite(text)', 'public.create_invite_team(uuid,uuid)')
                                           THEN ARRAY['search_path=public'] ELSE ARRAY['search_path=""'] END);
  r := r || pg_temp.is('9a anon/PUBLIC execute none; new functions pin search_path '''', the two replaced keep public',
                       coalesce(t, 'none'), 'none');
  -- 9b makes the call itself. The local supabase/postgres 17.6.1.006 image segfaults the backend on any
  -- function-level permission denial (reproduced on an empty database with a plain one-line function, so it is the
  -- image, not this migration), which would take the whole suite down with it. Set chat_test.skip_anon_fncall to
  -- 'on' to skip it there; 9a already proves the grant itself.
  IF coalesce(current_setting('chat_test.skip_anon_fncall', true), '') = 'on' THEN
    r := r || 'SKIP 9b an anon call is refused -> skipped: this server crashes on a function permission denial'::text;
  ELSE
    t := pg_temp.u(NULL, format('SELECT public.send_chat_message(gen_random_uuid(), %L, %L)::text', b, 'x'), 'anon');
    r := r || pg_temp.ok('9b an anon call is refused', t LIKE 'ERR:42501%', t);
  END IF;
  t := pg_temp.u(NULL, 'SELECT count(*)::text FROM public.chat_reads', 'anon');
  r := r || pg_temp.ok('9c anon reads no chat table', t LIKE 'ERR:42501%', t);

  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$suite$;
ROLLBACK;
