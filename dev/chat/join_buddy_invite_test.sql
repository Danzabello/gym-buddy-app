-- Test for supabase/migrations/20261217120000_join_buddy_invite.sql (preview_buddy_invite, join_buddy_invite).
-- Runs on the linked project in ONE transaction that ends in ROLLBACK: nothing persists. _send_push is stubbed into
-- pg_temp.push_log, so no push is sent. Fixture accounts are the suite's test accounts (dev/hygiene/suite), matched
-- by id; it refuses to run if any of them has a friendship, an invite or a block with another.
-- Before the migration is applied, inline it at the marker:
--   sed '/^-- @@MIGRATION@@$/r supabase/migrations/20261217120000_join_buddy_invite.sql' \
--     dev/chat/join_buddy_invite_test.sql > "$TMPDIR/jbi.sql" && supabase db query --linked -f "$TMPDIR/jbi.sql"
-- After it is applied: supabase db query --linked -f dev/chat/join_buddy_invite_test.sql
-- The results come back as the error message of the last RAISE (SUITE_RESULTS); every line should be PASS.
-- Not here: two-session races (they need commits; see the plan, test 9).
BEGIN;

CREATE TEMP TABLE acct (k text PRIMARY KEY, id uuid NOT NULL, note text);
INSERT INTO acct VALUES
  ('a', '81f83cdb-e09b-4f1f-8045-afa0d3d2181e', 'onboard_check1'),
  ('b', 'bc85514c-02f2-4340-90f2-d95e3f62af26', 'onboard_check2'),
  ('c', 'f0f43430-80aa-4c38-8f87-c11226bef86f', 'onboard_check3'),
  ('d', 'ae240bb6-e629-401e-9fb6-feb1ed21cee9', 'onboard_check4'),
  ('e', '30d543f1-bb06-41c4-8522-396ed948ba35', 'onboard_check6');
GRANT SELECT ON acct TO PUBLIC;

DO $pre$
BEGIN
  IF EXISTS (SELECT 1 FROM friendships WHERE user_id IN (SELECT id FROM pg_temp.acct) AND friend_id IN (SELECT id FROM pg_temp.acct))
     OR EXISTS (SELECT 1 FROM invites WHERE inviter_id IN (SELECT id FROM pg_temp.acct) OR accepted_by IN (SELECT id FROM pg_temp.acct))
     OR EXISTS (SELECT 1 FROM chat_blocks WHERE blocker_id IN (SELECT id FROM pg_temp.acct) OR blocked_id IN (SELECT id FROM pg_temp.acct))
     OR (SELECT count(*) FROM user_profiles WHERE id IN (SELECT id FROM pg_temp.acct) AND onboarding_completed IS TRUE) <> 5
     OR EXISTS (SELECT 1 FROM pg_temp.acct WHERE id IN ('19c3b618-ae18-4b2e-be52-cbe1de8cacbe', '6dfac56a-74a1-4a60-b7fa-e200338350f3')) THEN
    RAISE EXCEPTION 'fixture precondition failed';
  END IF;
END
$pre$;

-- ═════════ migration under test (inlined by sed), else nothing ═════════
-- @@MIGRATION@@

CREATE TEMP TABLE push_log (ts timestamptz DEFAULT clock_timestamp(), recipient uuid, key text, ref text, sender uuid);
GRANT ALL ON push_log TO PUBLIC;
CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                             p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  INSERT INTO pg_temp.push_log (recipient, key, ref, sender) VALUES (p_user, p_key, p_ref, p_sender);
  RETURN true;
END $f$;

CREATE FUNCTION pg_temp.id(p_k text) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.acct WHERE k = p_k $$;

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
    EXECUTE p_sql INTO r;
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
CREATE FUNCTION pg_temp.before(p_body text, a text, b text) RETURNS boolean LANGUAGE sql AS $$
  SELECT strpos(p_body, a) > 0 AND strpos(p_body, b) > 0 AND strpos(p_body, a) < strpos(p_body, b) $$;

-- A new invite row (postgres), returns its code.
CREATE FUNCTION pg_temp.inv(p_inviter uuid, p_created timestamptz DEFAULT now(), p_status text DEFAULT 'pending',
                            p_by uuid DEFAULT NULL) RETURNS text LANGUAGE sql AS $$
  INSERT INTO invites (code, inviter_id, status, created_at, accepted_by, accepted_at)
  VALUES (upper('JB' || left(md5(random()::text || clock_timestamp()::text), 6)), p_inviter, p_status, p_created, p_by,
          CASE WHEN p_by IS NULL THEN NULL ELSE now() END)
  RETURNING code $$;
CREATE FUNCTION pg_temp.prev(p_u uuid, p_code text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(p_u, format('SELECT public.preview_buddy_invite(%L)::text', p_code)) $$;
CREATE FUNCTION pg_temp.join(p_u uuid, p_code text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.u(p_u, format('SELECT public.join_buddy_invite(%L)::text', p_code)) $$;
CREATE FUNCTION pg_temp.st(p_code text) RETURNS text LANGUAGE sql AS $$
  SELECT status || coalesce(':' || left(accepted_by::text, 8), '') FROM invites WHERE code = p_code $$;
-- Shared non-Coach-Max teams of a pair, and their active streak rows.
CREATE FUNCTION pg_temp.teams(a uuid, b uuid) RETURNS text LANGUAGE sql AS $$
  SELECT count(DISTINCT x.team_id) || '/' || count(DISTINCT ts.id)
  FROM team_members x JOIN team_members y ON y.team_id = x.team_id AND y.user_id = b
  JOIN buddy_teams bt ON bt.id = x.team_id AND NOT bt.is_coach_max_team
  LEFT JOIN team_streaks ts ON ts.team_id = x.team_id AND ts.is_active
  WHERE x.user_id = a $$;
-- The pair's friendship rows: 'status:sender' for each.
CREATE FUNCTION pg_temp.fr(a uuid, b uuid) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(status || ':' || CASE WHEN user_id = a THEN 'a' ELSE 'b' END, ','), 'none')
  FROM friendships WHERE (user_id = a AND friend_id = b) OR (user_id = b AND friend_id = a) $$;
CREATE FUNCTION pg_temp.npush(p_to uuid, p_key text DEFAULT 'friend_accepted') RETURNS int LANGUAGE sql AS $$
  SELECT count(*)::int FROM pg_temp.push_log WHERE recipient = p_to AND key = p_key $$;
CREATE FUNCTION pg_temp.nmeter(p_u uuid) RETURNS int LANGUAGE sql AS $$
  SELECT count(*)::int FROM invite_accept_attempts WHERE user_id = p_u $$;
-- Fixture buddy team (postgres), returns the team id.
CREATE FUNCTION pg_temp.team(a uuid, b uuid) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE t uuid;
BEGIN
  INSERT INTO buddy_teams (team_name, team_emoji, is_coach_max_team, max_members, created_by)
  VALUES ('probe', '💪', false, 2, a) RETURNING id INTO t;
  INSERT INTO team_members (team_id, user_id, role) VALUES (t, a, 'member'), (t, b, 'member');
  INSERT INTO team_streaks (team_id, current_streak, longest_streak, is_active) VALUES (t, 0, 0, true);
  RETURN t;
END $f$;
-- invite_bonus count/sum of a user, and invite_reward rows of an inviter.
CREATE FUNCTION pg_temp.nbonus(p_u uuid) RETURNS text LANGUAGE sql AS $$
  SELECT count(*) || '/' || coalesce(sum(amount), 0) FROM coin_transactions WHERE user_id = p_u AND transaction_type = 'invite_bonus' $$;
CREATE FUNCTION pg_temp.nreward(p_u uuid) RETURNS int LANGUAGE sql AS $$
  SELECT count(*)::int FROM coin_transactions WHERE user_id = p_u AND transaction_type = 'invite_reward' $$;
-- Two check-in rows (yesterday, today) for p_u on the streak of the team in a join answer: fires _fulfil_invite_reward.
CREATE FUNCTION pg_temp.two_days(p_u uuid, p_streak uuid) RETURNS void LANGUAGE sql AS $$
  INSERT INTO daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time)
  VALUES (p_streak, p_u, current_date - 1, now() - interval '1 day'), (p_streak, p_u, current_date, now()) $$;

DO $t$
DECLARE
  r text[] := ARRAY[]::text[];
  a uuid := pg_temp.id('a'); b uuid := pg_temp.id('b'); c uuid := pg_temp.id('c');
  d uuid := pg_temp.id('d'); e uuid := pg_temp.id('e');
  k text; k2 text; k3 text; n text; m text; j jsonb; t uuid; f uuid; body text; codes text[];
  b0 text; w0 int;
BEGIN
  -- ── J1 dead answers: one NULL door for both RPCs, the meter counts every call, nothing changes ──
  BEGIN
    DELETE FROM invite_accept_attempts WHERE user_id = a;
    INSERT INTO chat_blocks (blocker_id, blocked_id) VALUES (d, a), (a, e);
    codes := ARRAY['ZZZZ9999',                                            -- unknown
                   pg_temp.inv(b, now(), 'accepted', c),                  -- used by someone else
                   pg_temp.inv(b, now(), 'accepted_existing', c),         -- used by someone else, existing account
                   pg_temp.inv(b, now() - interval '8 days'),             -- older than 7 days
                   pg_temp.inv(b, now(), 'expired'),                      -- expired status
                   pg_temp.inv(a),                                        -- own link
                   pg_temp.inv(d),                                        -- inviter blocked the caller
                   pg_temp.inv(e)];                                       -- caller blocked the inviter
    SELECT string_agg(coalesce(pg_temp.prev(a, x), 'null') || '/' || coalesce(pg_temp.join(a, x), 'null'), ' ' ORDER BY o)
      INTO n FROM unnest(codes) WITH ORDINALITY u(x, o);
    r := r || pg_temp.is('J1.1 unknown, used (x2), too old, expired, own, blocked either way: preview and join both NULL',
                         n, 'null/null null/null null/null null/null null/null null/null null/null null/null');
    r := r || pg_temp.is('J1.2 every call is metered (8 codes x 2 calls)', pg_temp.nmeter(a)::text, '16');
    SELECT string_agg(coalesce(pg_temp.st(x), 'none'), ' ' ORDER BY o) INTO n FROM unnest(codes[6:8]) WITH ORDINALITY u(x, o);
    r := r || pg_temp.is('J1.3 own and blocked invites are left pending; no team, no friendship, no push',
                         n || ' ' || pg_temp.teams(a, d) || ' ' || pg_temp.fr(a, d) || ' ' || (SELECT count(*) FROM pg_temp.push_log),
                         'pending pending pending 0/0 none 0');
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J1 crashed: ' || SQLERRM);
  END;

  -- ── J2 rate limit: the 21st call in 10 minutes raises, for either RPC, and writes no meter row ──
  BEGIN
    DELETE FROM invite_accept_attempts WHERE user_id = a;
    INSERT INTO invite_accept_attempts (user_id) SELECT a FROM generate_series(1, 19);
    k := pg_temp.inv(b);
    j := pg_temp.prev(a, k)::jsonb;
    r := r || pg_temp.is('J2.1 the 20th call still answers', j->>'state', 'invite');
    r := r || pg_temp.is('J2.2 the 21st: preview and join raise too_many_attempts; meter stays at 20; invite pending',
                         pg_temp.prev(a, k) || ' | ' || pg_temp.join(a, k) || ' | ' || pg_temp.nmeter(a) || ' ' || pg_temp.st(k),
                         'ERR:P0001 too_many_attempts | ERR:P0001 too_many_attempts | 20 pending');
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J2 crashed: ' || SQLERRM);
  END;

  -- ── J3 preview of a live invite: public fields only, writes nothing but the meter row ──
  BEGIN
    k := pg_temp.inv(b);
    j := pg_temp.prev(a, lower(k))::jsonb;
    r := r || pg_temp.is('J3.1 a lower-case code works; keys are exactly the four public fields and state',
                         (SELECT string_agg(x, ',' ORDER BY x) FROM jsonb_object_keys(j) x) || ' ' || (j->>'state'),
                         'avatar_border,avatar_id,inviter_id,name,state invite');
    r := r || pg_temp.ok('J3.2 inviter and name come from the server row',
                         (j->>'inviter_id')::uuid = b AND (j->>'name') IS NOT DISTINCT FROM (SELECT display_name FROM user_profiles WHERE id = b), j::text);
    r := r || pg_temp.is('J3.3 the preview leaves the invite pending, no team, no friendship, no push',
                         pg_temp.st(k) || ' ' || pg_temp.teams(a, b) || ' ' || pg_temp.fr(a, b) || ' ' || (SELECT count(*) FROM pg_temp.push_log),
                         'pending 0/0 none 0');
    r := r || pg_temp.is('J3.4 unauthenticated (role, no user): both raise', pg_temp.u(NULL, format('SELECT public.preview_buddy_invite(%L)::text', k))
                         || ' | ' || pg_temp.u(NULL, format('SELECT public.join_buddy_invite(%L)::text', k)),
                         'ERR:P0001 unauthenticated | ERR:P0001 unauthenticated');
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J3 crashed: ' || SQLERRM);
  END;

  -- ── J4 an existing account joins: done, marked accepted_existing, one team, one friendship, one push ──
  BEGIN
    k := pg_temp.inv(b);
    j := pg_temp.join(a, k)::jsonb;
    r := r || pg_temp.ok('J4.1 answer: done, the inviter, the new team and streak',
                         j->>'state' = 'done' AND (j->>'inviter_id')::uuid = b
                         AND EXISTS (SELECT 1 FROM team_streaks WHERE id = (j->>'streak_id')::uuid AND team_id = (j->>'team_id')::uuid AND is_active),
                         j::text);
    r := r || pg_temp.is('J4.2 invite accepted_existing by the caller; 1 team, 1 active streak; one accepted friendship from the inviter',
                         pg_temp.st(k) || ' ' || pg_temp.teams(a, b) || ' ' || pg_temp.fr(a, b),
                         'accepted_existing:' || left(a::text, 8) || ' 1/1 accepted:b');
    r := r || pg_temp.is('J4.3 the team has the two members only',
                         (SELECT count(*)::text FROM team_members WHERE team_id = (j->>'team_id')::uuid), '2');
    r := r || pg_temp.is('J4.4 one friend_accepted push, to the inviter, from the caller; none to the caller',
                         pg_temp.npush(b) || ' ' || (SELECT count(*) FROM pg_temp.push_log WHERE recipient = b AND sender = a) || ' ' || pg_temp.npush(a),
                         '1 1 0');
    r := r || pg_temp.is('J4.5 a re-tap of the used link: preview and join say already_buddies; no second push',
                         (pg_temp.prev(a, k)::jsonb->>'state') || ' ' || (pg_temp.join(a, k)::jsonb->>'state') || ' ' || pg_temp.npush(b),
                         'already_buddies already_buddies 1');
    k2 := pg_temp.inv(b);
    r := r || pg_temp.is('J4.6 a second live link from the same buddy: already_buddies, and it stays pending',
                         (pg_temp.prev(a, k2)::jsonb->>'state') || ' ' || (pg_temp.join(a, k2)::jsonb->>'state') || ' ' || pg_temp.st(k2) || ' ' || pg_temp.teams(a, b),
                         'already_buddies already_buddies pending 1/1');
    r := r || pg_temp.is('J4.7 someone else using the used link: NULL', coalesce(pg_temp.join(c, k), 'null'), 'null');
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J4 crashed: ' || SQLERRM);
  END;

  -- ── J5 an account still in onboarding: the invite is plain accepted ──
  BEGIN
    UPDATE user_profiles SET onboarding_completed = false WHERE id = a;
    k := pg_temp.inv(b);
    j := pg_temp.join(a, k)::jsonb;
    r := r || pg_temp.is('J5.1 onboarding_completed false: done, invite accepted (rewards may apply)',
                         (j->>'state') || ' ' || pg_temp.st(k), 'done accepted:' || left(a::text, 8));
    UPDATE user_profiles SET onboarding_completed = NULL WHERE id = c;
    k := pg_temp.inv(b);
    r := r || pg_temp.is('J5.2 onboarding_completed NULL counts as not onboarded: accepted',
                         (pg_temp.join(c, k)::jsonb->>'state') || ' ' || pg_temp.st(k), 'done accepted:' || left(c::text, 8));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J5 crashed: ' || SQLERRM);
  END;

  -- ── J6 a pending buddy request either way becomes one accepted friendship, with one push to the inviter ──
  BEGIN
    INSERT INTO friendships (user_id, friend_id, status) VALUES (b, a, 'pending');   -- the inviter had asked the caller
    INSERT INTO friendships (user_id, friend_id, status) VALUES (a, c, 'pending');   -- the caller had asked the inviter c
    k := pg_temp.inv(b);
    k2 := pg_temp.inv(c);
    n := (pg_temp.join(a, k)::jsonb->>'state') || ' ' || (pg_temp.join(a, k2)::jsonb->>'state');
    r := r || pg_temp.is('J6.1 both join', n, 'done done');
    r := r || pg_temp.is('J6.2 request from the inviter: one accepted row (inviter to caller), team made',
                         pg_temp.fr(a, b) || ' ' || pg_temp.teams(a, b), 'accepted:b 1/1');
    r := r || pg_temp.is('J6.3 request from the caller: one accepted row (inviter to caller), team made',
                         pg_temp.fr(a, c) || ' ' || pg_temp.teams(a, c), 'accepted:b 1/1');
    r := r || pg_temp.is('J6.4 one friend_accepted push to each inviter, none to the caller (no on_friend_accepted push)',
                         pg_temp.npush(b) || ' ' || pg_temp.npush(c) || ' ' || pg_temp.npush(a), '1 1 0');
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J6 crashed: ' || SQLERRM);
  END;

  -- ── J7 half states are completed; a complete pair is refused ──
  BEGIN
    INSERT INTO friendships (user_id, friend_id, status) VALUES (a, b, 'accepted') RETURNING id INTO f;  -- friendship, no team
    t := pg_temp.team(a, c);                                                                            -- team, pending friendship
    INSERT INTO friendships (user_id, friend_id, status) VALUES (c, a, 'pending');
    PERFORM pg_temp.team(a, d);                                                                         -- complete pair
    INSERT INTO friendships (user_id, friend_id, status) VALUES (d, a, 'accepted');
    k := pg_temp.inv(b); k2 := pg_temp.inv(c); k3 := pg_temp.inv(d);
    j := pg_temp.join(a, k)::jsonb;
    r := r || pg_temp.is('J7.1 accepted friendship, no team: done, team made, the friendship row kept (same id)',
                         (j->>'state') || ' ' || pg_temp.teams(a, b) || ' ' || pg_temp.fr(a, b) || ' '
                         || (SELECT count(*) FROM friendships WHERE id = f AND status = 'accepted'),
                         'done 1/1 accepted:a 1');
    j := pg_temp.join(a, k2)::jsonb;
    r := r || pg_temp.is('J7.2 team, pending friendship: done, the existing team returned, friendship accepted',
                         (j->>'state') || ' ' || ((j->>'team_id')::uuid = t) || ' ' || pg_temp.teams(a, c) || ' ' || pg_temp.fr(a, c),
                         'done true 1/1 accepted:b');
    r := r || pg_temp.is('J7.3 complete pair: already_buddies in preview and join, invite pending, no push to that inviter',
                         (pg_temp.prev(a, k3)::jsonb->>'state') || ' ' || (pg_temp.join(a, k3)::jsonb->>'state') || ' ' || pg_temp.st(k3) || ' ' || pg_temp.npush(d),
                         'already_buddies already_buddies pending 0');
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J7 crashed: ' || SQLERRM);
  END;

  -- ── J8 rewards: an existing account is never paid, even when it is newer than the link; onboarding still pays ──
  BEGIN
    -- Existing account a, link older than the account (the case the old created_at rule paid). The fixtures are months
    -- old, so a link that old is past the 7-day TTL: join a fresh link, then backdate it to just before the account,
    -- which is what _fulfil_invite_reward reads at check-in time.
    k := pg_temp.inv(b);
    b0 := pg_temp.nbonus(a); w0 := pg_temp.nreward(b);
    j := pg_temp.join(a, k)::jsonb;
    UPDATE invites SET created_at = (SELECT created_at FROM auth.users WHERE id = a) - interval '1 minute' WHERE code = k;
    PERFORM pg_temp.two_days(a, (j->>'streak_id')::uuid);
    r := r || pg_temp.is('J8.1 existing account newer than the link: accepted_existing, two check-in days, no invite_bonus, no invite_reward',
                         pg_temp.st(k) || ' ' || pg_temp.nbonus(a) || ' ' || (pg_temp.nreward(b) - w0),
                         'accepted_existing:' || left(a::text, 8) || ' ' || b0 || ' 0');
    -- Control: the same setup for an account still in onboarding pays both, so J8.1 is the marker's doing.
    UPDATE user_profiles SET onboarding_completed = false WHERE id = c;
    k2 := pg_temp.inv(d);
    b0 := pg_temp.nbonus(c); w0 := pg_temp.nreward(d);
    j := pg_temp.join(c, k2)::jsonb;
    UPDATE invites SET created_at = (SELECT created_at FROM auth.users WHERE id = c) - interval '1 minute' WHERE code = k2;
    PERFORM pg_temp.two_days(c, (j->>'streak_id')::uuid);
    r := r || pg_temp.ok('J8.2 control, onboarding account: accepted, invite_bonus paid once (20), inviter rewarded once',
                         pg_temp.st(k2) = 'accepted:' || left(c::text, 8)
                         AND split_part(pg_temp.nbonus(c), '/', 1)::int = split_part(b0, '/', 1)::int + 1
                         AND split_part(pg_temp.nbonus(c), '/', 2)::int = split_part(b0, '/', 2)::int + 20
                         AND pg_temp.nreward(d) - w0 = 1,
                         pg_temp.st(k2) || ' bonus ' || b0 || ' -> ' || pg_temp.nbonus(c) || ' reward +' || (pg_temp.nreward(d) - w0));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J8 crashed: ' || SQLERRM);
  END;

  -- ── J9 a failing push never undoes the pairing ──
  BEGIN
    CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                                 p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
     RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$ BEGIN RAISE EXCEPTION 'push down'; END $f$;
    k := pg_temp.inv(b);
    r := r || pg_temp.is('J9.1 push raises: still done, team and friendship made',
                         (pg_temp.join(a, k)::jsonb->>'state') || ' ' || pg_temp.teams(a, b) || ' ' || pg_temp.fr(a, b), 'done 1/1 accepted:b');
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL J9 crashed: ' || SQLERRM);
  END;

  -- ── J10 catalog: grants, DEFINER, search_path, old functions gone, constraint, pins, lock order in the body ──
  SELECT string_agg(x, ', ') INTO n FROM unnest(ARRAY[
    CASE WHEN has_function_privilege('anon', 'public.preview_buddy_invite(text)', 'EXECUTE') THEN 'anon preview' END,
    CASE WHEN has_function_privilege('anon', 'public.join_buddy_invite(text)', 'EXECUTE') THEN 'anon join' END,
    CASE WHEN NOT has_function_privilege('authenticated', 'public.preview_buddy_invite(text)', 'EXECUTE') THEN 'no authenticated preview' END,
    CASE WHEN NOT has_function_privilege('authenticated', 'public.join_buddy_invite(text)', 'EXECUTE') THEN 'no authenticated join' END,
    CASE WHEN has_function_privilege('anon', 'public._invite_attempt_ok(uuid)', 'EXECUTE') THEN 'anon helper' END,
    CASE WHEN has_function_privilege('authenticated', 'public._invite_attempt_ok(uuid)', 'EXECUTE') THEN 'authenticated helper' END,
    CASE WHEN EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) x WHERE p.pronamespace = 'public'::regnamespace
                      AND p.proname IN ('preview_buddy_invite', 'join_buddy_invite', '_invite_attempt_ok') AND x.grantee = 0) THEN 'PUBLIC execute' END]) x;
  r := r || pg_temp.is('J10.1 grants: both RPCs authenticated only; the helper no client role; nothing for PUBLIC', coalesce(n, 'ok'), 'ok');
  r := r || pg_temp.is('J10.2 anon calls are refused',
                       left(pg_temp.u(NULL, 'SELECT public.join_buddy_invite(''ZZZZ9999'')::text', 'anon'), 9) || ' '
                       || left(pg_temp.u(NULL, 'SELECT public.preview_buddy_invite(''ZZZZ9999'')::text', 'anon'), 9),
                       'ERR:42501 ERR:42501');
  SELECT string_agg(p.proname || ':' || p.prosecdef || ':' || coalesce(p.proconfig::text, '-'), ' ' ORDER BY p.proname) INTO n
    FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('preview_buddy_invite', 'join_buddy_invite', '_invite_attempt_ok');
  r := r || pg_temp.is('J10.3 SECURITY DEFINER on the RPCs only; search_path public on all three', n,
                       '_invite_attempt_ok:false:{search_path=public} join_buddy_invite:true:{search_path=public} preview_buddy_invite:true:{search_path=public}');
  r := r || pg_temp.is('J10.4 accept_invite and create_invite_team are gone',
                       coalesce(to_regprocedure('public.accept_invite(text)')::text, 'gone') || ' '
                       || coalesce(to_regprocedure('public.create_invite_team(uuid,uuid)')::text, 'gone'), 'gone gone');
  r := r || pg_temp.is('J10.5 invites_status_check allows accepted_existing',
                       (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'invites_status_check' AND conrelid = 'public.invites'::regclass),
                       'CHECK ((status = ANY (ARRAY[''pending''::text, ''accepted''::text, ''accepted_existing''::text, ''expired''::text])))');
  r := r || pg_temp.is('J10.6 unchanged: create_buddy_team, _fulfil_invite_reward, preview_checkin_coins (md5 of 2026-12-17)',
                       md5(pg_get_functiondef('public.create_buddy_team(uuid)'::regprocedure)) || ' '
                       || md5(pg_get_functiondef('public._fulfil_invite_reward()'::regprocedure)) || ' '
                       || md5(pg_get_functiondef('public.preview_checkin_coins()'::regprocedure)),
                       '38eeb62edbc474385c6b07ec16bfb244 48de02bfc586b8a1fd89d2d904d5d49a a303ac3a61f7fa939a54b5af280a2cfb');
  body := pg_get_functiondef('public.join_buddy_invite(text)'::regprocedure);
  r := r || pg_temp.ok('J10.7 lock order in join_buddy_invite: unlocked read, chat_pair, the create_buddy_team key, then the invites row (L5), then writes',
                       pg_temp.before(body, 'SELECT id, inviter_id INTO v_id, v_inviter FROM invites', 'pg_advisory_xact_lock(hashtext(''chat_pair''), hashtext(v_pair))')
                       AND pg_temp.before(body, 'pg_advisory_xact_lock(hashtext(''chat_pair''), hashtext(v_pair))', 'pg_advisory_xact_lock(hashtext(v_pair))')
                       AND pg_temp.before(body, 'pg_advisory_xact_lock(hashtext(v_pair))', 'FOR UPDATE;  -- L5')
                       AND pg_temp.before(body, 'FOR UPDATE;  -- L5', 'UPDATE invites'));
  r := r || pg_temp.ok('J10.8 the one-key lock is the same key as create_buddy_team''s (LEAST || GREATEST of the two ids, as text)',
                       strpos(body, 'v_pair := LEAST(v_caller, v_inviter)::text || GREATEST(v_caller, v_inviter)::text;') > 0
                       AND strpos(pg_get_functiondef('public.create_buddy_team(uuid)'::regprocedure),
                                  'pg_advisory_xact_lock(hashtext(LEAST(v_caller, p_friend_id)::text || GREATEST(v_caller, p_friend_id)::text))') > 0);
  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$t$;
ROLLBACK;
