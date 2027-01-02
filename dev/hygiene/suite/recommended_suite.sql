-- Recommended buddies suite. One transaction, fixture accounts only, ends in RAISE: nothing persists.
BEGIN;
-- @@MIGRATION@@
CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text, p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid) RETURNS boolean LANGUAGE sql AS 'SELECT true';
CREATE TEMP TABLE fx (n int PRIMARY KEY, id uuid NOT NULL DEFAULT gen_random_uuid());
INSERT INTO fx (n) SELECT generate_series(0, 40);
GRANT SELECT ON fx TO PUBLIC;
INSERT INTO user_profiles (id, age, username, display_name, onboarding_completed) SELECT id, 30, 'zzrec_'||n, 'r'||n, true FROM fx;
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
CREATE FUNCTION pg_temp.fr(a int, b int, s text DEFAULT 'accepted') RETURNS void LANGUAGE sql AS $$
  INSERT INTO friendships(user_id, friend_id, status) VALUES (pg_temp.f(a), pg_temp.f(b), s) $$;
CREATE FUNCTION pg_temp.rec(a int) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(pg_temp.f(a), 'SELECT string_agg(substr(username,7)||'':''||buddies_in_common, '','' ORDER BY username) FROM public.recommended_buddies()') $$;
CREATE TEMP TABLE o (i serial, t text);
CREATE FUNCTION pg_temp.chk(lbl text, got text, want text) RETURNS void LANGUAGE sql AS $$ INSERT INTO pg_temp.o(t) SELECT pg_temp.is(lbl, got, want) $$;
SELECT pg_temp.fr(0,1), pg_temp.fr(2,0), pg_temp.fr(0,3);
SELECT pg_temp.fr(10,1), pg_temp.fr(2,10);                       -- two in common, both directions
SELECT pg_temp.fr(11,1);                                         -- one in common
SELECT pg_temp.chk('two in common yes, one no', pg_temp.rec(0), '10:2');
SELECT pg_temp.chk('other side too', pg_temp.rec(10), '0:2');
CREATE FUNCTION pg_temp.tryit(lbl text, sql text, want text, who int DEFAULT 0) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r text; BEGIN
  BEGIN EXECUTE sql; r := pg_temp.rec(who); RAISE EXCEPTION 'undo' ; EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'undo' THEN r := SQLERRM; END IF; END;
  PERFORM pg_temp.chk(lbl, r, want); END $$;
SELECT pg_temp.tryit('pending I sent', 'SELECT pg_temp.fr(0,10,''pending'')', NULL);
SELECT pg_temp.tryit('pending they sent', 'SELECT pg_temp.fr(10,0,''pending'')', NULL);
SELECT pg_temp.tryit('I blocked', 'INSERT INTO chat_blocks(blocker_id,blocked_id) VALUES (pg_temp.f(0),pg_temp.f(10))', NULL);
SELECT pg_temp.tryit('they blocked', 'INSERT INTO chat_blocks(blocker_id,blocked_id) VALUES (pg_temp.f(10),pg_temp.f(0))', NULL);
SELECT pg_temp.tryit('no username', 'UPDATE user_profiles SET username=NULL WHERE id=pg_temp.f(10)', NULL);
SELECT pg_temp.tryit('unfinished', 'UPDATE user_profiles SET onboarding_completed=false WHERE id=pg_temp.f(10)', NULL);
SELECT pg_temp.tryit('bot', 'UPDATE user_profiles SET is_bot=true WHERE id=pg_temp.f(10)', NULL);
SELECT pg_temp.tryit('switched off', 'UPDATE user_profiles SET suggest_me=false WHERE id=pg_temp.f(10)', NULL);
SELECT pg_temp.tryit('my switch off, I still see', 'UPDATE user_profiles SET suggest_me=false WHERE id=pg_temp.f(0)', '10:2');
-- age matrix: viewer age/joined, candidate age/joined, candidate switch
DO $$ DECLARE v record; c record; w text; r text; BEGIN
  FOR v IN SELECT * FROM (VALUES (30,0,'adult'),(18,0,'adult'),(17,0,NULL),(16,0,'minor'),(16,13,NULL)) x(a,m,g) LOOP
   FOR c IN SELECT x.*, s FROM (VALUES (30,0,'adult'),(18,0,'adult'),(17,0,NULL),(16,0,'minor'),(16,13,NULL)) x(a,m,g), (VALUES (NULL::bool),(true),(false)) y(s) LOOP
    UPDATE user_profiles SET age=v.a, created_at=now()-make_interval(months=>v.m) WHERE id=pg_temp.f(0);
    UPDATE user_profiles SET age=c.a, created_at=now()-make_interval(months=>c.m), suggest_me=c.s WHERE id=pg_temp.f(10);
    w := CASE WHEN v.g=c.g AND coalesce(c.s, c.g='adult') THEN '10:2' END;
    r := pg_temp.rec(0);
    IF r IS DISTINCT FROM w THEN PERFORM pg_temp.chk(format('age %s/%s -> %s/%s sw %s',v.a,v.m,c.a,c.m,c.s), r, w); END IF;
    DELETE FROM buddy_suggestion_attempts WHERE user_id IN (SELECT id FROM pg_temp.fx);
   END LOOP; END LOOP;
  PERFORM pg_temp.chk('age matrix, 75 combinations', 'done', 'done'); END $$;
UPDATE user_profiles SET age=30, created_at=now(), suggest_me=NULL WHERE id IN (pg_temp.f(0), pg_temp.f(10));
-- at most five, most in common first
SELECT pg_temp.fr(n,1), pg_temp.fr(n,2) FROM generate_series(20,27) n; SELECT pg_temp.fr(25,3);
SELECT pg_temp.chk('at most 5', pg_temp.u(pg_temp.f(0),'SELECT count(*)::text FROM public.recommended_buddies()'), '5');
SELECT pg_temp.chk('most in common first', pg_temp.u(pg_temp.f(0),'SELECT username FROM public.recommended_buddies() LIMIT 1'), 'zzrec_25');
-- hide: one way, permanent, silent on unknown ids
SELECT pg_temp.chk('hide', pg_temp.u(pg_temp.f(0), format('SELECT ''ok'' FROM (SELECT public.hide_recommended_buddy(%L)) x', pg_temp.f(25))), 'ok');
SELECT pg_temp.chk('hidden from me', (pg_temp.rec(0) LIKE '%25:%')::text, 'false');
SELECT pg_temp.chk('not hidden from them', (pg_temp.rec(25) LIKE '%0:3%')::text, 'true');
SELECT pg_temp.chk('the record is closed to the app', left(pg_temp.u(pg_temp.f(25), 'SELECT count(*)::text FROM public.buddy_suggestion_exclusions'), 9), 'ERR:42501');
SELECT pg_temp.chk('one row only', (SELECT count(*)::text FROM buddy_suggestion_exclusions WHERE user_id IN (SELECT id FROM pg_temp.fx)), '1');
SELECT pg_temp.chk('hide unknown id is silent', pg_temp.u(pg_temp.f(0), 'SELECT ''ok'' FROM (SELECT public.hide_recommended_buddy(gen_random_uuid())) x'), 'ok');
-- removal by remove_friend, decline by direct delete, block then unblock
SELECT pg_temp.chk('remove_friend', pg_temp.u(pg_temp.f(0), format('SELECT public.remove_friend(%L)::text', pg_temp.f(3))), 'true');
SELECT pg_temp.chk('removal both ways', (SELECT count(*)::text FROM buddy_suggestion_exclusions WHERE pg_temp.f(3) IN (user_id,other_id)), '2');
SELECT pg_temp.fr(30,0,'pending');
SELECT pg_temp.chk('decline', pg_temp.u(pg_temp.f(0), format('WITH d AS (DELETE FROM public.friendships WHERE user_id=%L RETURNING 1) SELECT count(*)::text FROM d', pg_temp.f(30))), '1');
SELECT pg_temp.chk('decline both ways', (SELECT count(*)::text FROM buddy_suggestion_exclusions WHERE pg_temp.f(30) IN (user_id,other_id)), '2');
SELECT pg_temp.chk('block a buddy', pg_temp.u(pg_temp.f(1), format('SELECT public.block_buddy(%L)::text', pg_temp.f(0))), 'true');
SELECT pg_temp.chk('unblock', pg_temp.u(pg_temp.f(1), format('SELECT public.unblock_user(%L)::text', pg_temp.f(0))), 'true');
SELECT pg_temp.chk('still excluded after unblock', (SELECT count(*)::text FROM buddy_suggestion_exclusions WHERE pg_temp.f(1) IN (user_id,other_id) AND pg_temp.f(0) IN (user_id,other_id)), '2');
-- age lock
SELECT pg_temp.chk('age write runs', pg_temp.u(pg_temp.f(0), format('WITH d AS (UPDATE public.user_profiles SET age=16, onboarding_completed=false WHERE id=%L RETURNING id) SELECT count(*)::text FROM d', pg_temp.f(0))), '1');
SELECT pg_temp.chk('age and flag kept', (SELECT age||' '||onboarding_completed FROM user_profiles WHERE id=pg_temp.f(0)), '30 true');
UPDATE user_profiles SET onboarding_completed=false WHERE id=pg_temp.f(40);
SELECT pg_temp.chk('unfinished may correct age', pg_temp.u(pg_temp.f(40), format('WITH d AS (UPDATE public.user_profiles SET age=17, onboarding_completed=true WHERE id=%L RETURNING id) SELECT count(*)::text FROM d', pg_temp.f(40))), '1');
SELECT pg_temp.chk('corrected', (SELECT age||' '||onboarding_completed FROM user_profiles WHERE id=pg_temp.f(40)), '17 true');
-- switch
SELECT pg_temp.chk('own switch writes', pg_temp.u(pg_temp.f(0), format('WITH d AS (UPDATE public.user_profiles SET suggest_me=false WHERE id=%L RETURNING id) SELECT count(*)::text FROM d', pg_temp.f(0))), '1');
SELECT pg_temp.chk('someone else''s does not', pg_temp.u(pg_temp.f(0), format('WITH d AS (UPDATE public.user_profiles SET suggest_me=false WHERE id=%L RETURNING id) SELECT count(*)::text FROM d', pg_temp.f(2))), '0');
SELECT pg_temp.chk('own switch via get_my_profile', pg_temp.u(pg_temp.f(0), 'SELECT suggest_me::text FROM public.get_my_profile()'), 'false');
SELECT pg_temp.chk('nobody selects it', left(pg_temp.u(pg_temp.f(0), 'SELECT suggest_me::text FROM public.user_profiles LIMIT 1'),9), 'ERR:42501');
-- grants
SELECT pg_temp.chk('anon has nothing', (has_function_privilege('anon','recommended_buddies()','EXECUTE') OR has_function_privilege('anon','hide_recommended_buddy(uuid)','EXECUTE') OR has_table_privilege('anon','buddy_suggestion_exclusions','SELECT,INSERT,UPDATE,DELETE,TRUNCATE') OR has_table_privilege('authenticated','buddy_suggestion_exclusions','SELECT,INSERT,UPDATE,DELETE,TRUNCATE'))::text, 'false');
-- limits: its own, apart from search
DELETE FROM buddy_suggestion_attempts WHERE user_id = pg_temp.f(10); DELETE FROM username_search_attempts WHERE user_id = pg_temp.f(10);
UPDATE user_profiles SET suggest_me = true WHERE id = pg_temp.f(0);
SELECT pg_temp.fr(33,34); SELECT pg_temp.fr(33,35); SELECT pg_temp.fr(36,34); SELECT pg_temp.fr(36,35);   -- 33 and 36 share 34 and 35
INSERT INTO username_search_attempts(user_id) SELECT pg_temp.f(33) FROM generate_series(1,60);
SELECT pg_temp.chk('search is used up', pg_temp.u(pg_temp.f(33), 'SELECT count(*)::text FROM public.search_usernames(''zzrec_36'')'), '0');
SELECT pg_temp.chk('suggestions still work then', pg_temp.rec(33), '36:2');
SELECT pg_temp.chk('one call, one row', (SELECT count(*)::text FROM buddy_suggestion_attempts WHERE user_id=pg_temp.f(33)), '1');
SELECT count(pg_temp.rec(33)) FROM generate_series(1,28);
SELECT pg_temp.chk('call 30 answers', pg_temp.rec(33), '36:2');
SELECT pg_temp.chk('call 31 is empty', pg_temp.rec(33), NULL);
SELECT pg_temp.chk('the limit is per person', pg_temp.rec(36), '33:2');
DELETE FROM username_search_attempts WHERE user_id=pg_temp.f(33);
SELECT pg_temp.chk('search still works then', pg_temp.u(pg_temp.f(33), 'SELECT count(*)::text FROM public.search_usernames(''zzrec_36'')'), '1');
UPDATE buddy_suggestion_attempts SET attempted_at = now() - interval '11 minutes' WHERE user_id=pg_temp.f(33);
SELECT pg_temp.chk('free again after 10 minutes', pg_temp.rec(33), '36:2');
SELECT pg_temp.chk('the meter is closed to the app', left(pg_temp.u(pg_temp.f(33), 'SELECT count(*)::text FROM public.buddy_suggestion_attempts'),9)||left(pg_temp.u(pg_temp.f(33), format('INSERT INTO public.buddy_suggestion_attempts(user_id) VALUES (%L) RETURNING ''x''', pg_temp.f(33))),9), 'ERR:42501ERR:42501');
INSERT INTO buddy_suggestion_exclusions(user_id, other_id) SELECT pg_temp.f(33), id FROM fx WHERE n NOT IN (33,34,35,36);
INSERT INTO user_profiles (id, age, display_name) SELECT gen_random_uuid(), 30, 'zzrec_filler' FROM generate_series(1,20);
INSERT INTO buddy_suggestion_exclusions(user_id, other_id) SELECT pg_temp.f(33), id FROM user_profiles WHERE display_name='zzrec_filler' ;
SELECT pg_temp.chk('over 50 hides a day is refused', pg_temp.u(pg_temp.f(33), format('SELECT public.hide_recommended_buddy(%L)::text', pg_temp.f(36))), 'ERR:P0001 too_many_hides');
-- account deletion, with buddies, hides and removals
SELECT pg_temp.chk('before delete, 2 has buddies', (SELECT (count(*)>2)::text FROM friendships WHERE pg_temp.f(2) IN (user_id,friend_id)), 'true');
SET LOCAL ROLE service_role; DELETE FROM user_profiles WHERE id IN (pg_temp.f(2)); RESET ROLE;
SELECT pg_temp.chk('account deletion works, leaves no row', (SELECT count(*)::text FROM (SELECT user_id x FROM buddy_suggestion_exclusions UNION ALL SELECT other_id FROM buddy_suggestion_exclusions UNION ALL SELECT user_id FROM friendships UNION ALL SELECT friend_id FROM friendships) q WHERE x=pg_temp.f(2)), '0');
DELETE FROM user_profiles WHERE id IN (SELECT id FROM fx);
SELECT pg_temp.chk('deleting everyone at once', ((SELECT count(*) FROM user_profiles WHERE username LIKE 'zzrec%') + (SELECT count(*) FROM buddy_suggestion_attempts a WHERE NOT EXISTS (SELECT 1 FROM user_profiles p WHERE p.id=a.user_id)) + (SELECT count(*) FROM buddy_suggestion_exclusions e WHERE NOT EXISTS (SELECT 1 FROM user_profiles p WHERE p.id=e.user_id)))::text, '0');
DO $$ BEGIN RAISE EXCEPTION E'SUITE_RESULTS\n%', (SELECT string_agg(t, E'\n' ORDER BY i) FROM pg_temp.o); END $$;
ROLLBACK;
