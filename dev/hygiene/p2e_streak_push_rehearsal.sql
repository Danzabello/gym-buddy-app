-- Rehearsal for 20261205120000 (streak reset push) and 20261205121000 (reconcile on cancel). Run with
-- dev/hygiene/p2e_streak_push_rehearse.sh, which inlines both migrations at @@MIGRATION@@. One transaction that ends in
-- RAISE, so it aborts and nothing persists. _send_push is replaced by a stub that renders the template into a temp
-- log (no HTTP). Test accounts only (the suite's onboard_check1-4, matched by id).
-- Phase 0 runs case A0 on the live bodies (before the migrations), phase 1 runs every case after them.
BEGIN;

CREATE TEMP TABLE acct (k text PRIMARY KEY, id uuid NOT NULL);
INSERT INTO acct VALUES
  ('o1', '81f83cdb-e09b-4f1f-8045-afa0d3d2181e'),  -- onboard_check1, display name "Check Tester"
  ('o2', 'bc85514c-02f2-4340-90f2-d95e3f62af26'),  -- onboard_check2, "Resume Tester"
  ('o3', 'f0f43430-80aa-4c38-8f87-c11226bef86f'),  -- onboard_check3, "Scale Tester"
  ('o4', 'ae240bb6-e629-401e-9fb6-feb1ed21cee9');  -- onboard_check4, "Motion Tester"
GRANT SELECT ON acct TO PUBLIC;

-- Local time 01:xx for these accounts (this transaction only), so a session that started 90 minutes ago is on their
-- yesterday and inside the 220-minute grace, and one that started 20 minutes ago is today.
UPDATE user_profiles
SET timezone = (SELECT CASE WHEN o = 0 THEN 'Etc/GMT' ELSE 'Etc/GMT' || CASE WHEN o > 0 THEN '-' ELSE '+' END || abs(o) END
                FROM (SELECT CASE WHEN h <= 13 THEN 1 - h ELSE 25 - h END AS o
                      FROM (SELECT extract(hour FROM now() AT TIME ZONE 'UTC')::integer AS h) a) b)
WHERE id IN (SELECT id FROM acct);
-- Clean slate: the accounts leave their real test teams (memberless streaks are skipped by the judge).
DELETE FROM team_members WHERE user_id IN (SELECT id FROM acct);
DELETE FROM active_checkin_sessions WHERE user_id IN (SELECT id FROM acct);

CREATE TEMP TABLE push_log (n serial, recipient uuid, key text, ref text, txt text);
GRANT ALL ON push_log TO PUBLIC;
GRANT ALL ON SEQUENCE push_log_n_seq TO PUBLIC;
CREATE TEMP TABLE res (n serial, line text);

CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text,
                                             p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE t record; k text; v text;
BEGIN
  IF p_user IS NULL OR p_user = '00000000-0000-0000-0000-000000000001'::uuid THEN RETURN false; END IF;
  SELECT title, body INTO t FROM push_templates WHERE key = p_key ORDER BY variant LIMIT 1;
  FOR k, v IN SELECT * FROM jsonb_each_text(COALESCE(p_vars, '{}')) LOOP
    t.title := replace(t.title, '{' || k || '}', v); t.body := replace(t.body, '{' || k || '}', v);
  END LOOP;
  INSERT INTO pg_temp.push_log (recipient, key, ref, txt) VALUES (p_user, p_key, p_ref, t.title || ' / ' || t.body);
  RETURN true;
END $f$;

CREATE FUNCTION pg_temp.id(p_k text) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.acct WHERE k = p_k $$;
CREATE FUNCTION pg_temp.nm(p uuid) RETURNS text LANGUAGE sql AS $$ SELECT coalesce((SELECT k FROM pg_temp.acct WHERE id = p), left(p::text, 8)) $$;
CREATE FUNCTION pg_temp.day(p_u uuid) RETURNS date LANGUAGE sql AS $$
  SELECT (now() AT TIME ZONE (SELECT timezone FROM user_profiles WHERE id = p_u))::date $$;
-- A team for a (and b, or Coach Max when b is NULL) at streak p_streak, last counted day p_last; returns the streak id.
CREATE FUNCTION pg_temp.tm(p_name text, a uuid, b uuid, p_streak integer, p_last date) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE t uuid; s uuid;
BEGIN
  INSERT INTO buddy_teams (team_name, team_emoji, is_coach_max_team, max_members, created_by)
  VALUES (p_name, 'x', b IS NULL, 2, a) RETURNING id INTO t;
  INSERT INTO team_members (team_id, user_id, role)
  VALUES (t, a, 'member'), (t, COALESCE(b, '00000000-0000-0000-0000-000000000001'::uuid), 'member');
  INSERT INTO team_streaks (team_id, current_streak, longest_streak, best_streak, is_active, last_workout_date)
  VALUES (t, p_streak, p_streak, p_streak, true, p_last) RETURNING id INTO s;
  RETURN s;
END $f$;
CREATE FUNCTION pg_temp.sess(p_u uuid, p_ago interval) RETURNS void LANGUAGE sql AS $$
  INSERT INTO active_checkin_sessions (user_id, started_at, workout_type, planned_duration) VALUES (p_u, now() - p_ago, 'Strength', 30) $$;
CREATE FUNCTION pg_temp.cancel(p_u uuid) RETURNS void LANGUAGE sql AS $$ DELETE FROM active_checkin_sessions WHERE user_id = p_u $$;
CREATE FUNCTION pg_temp.st(p_s uuid) RETURNS integer LANGUAGE sql AS $$ SELECT current_streak FROM team_streaks WHERE id = p_s $$;
CREATE FUNCTION pg_temp.pushes(p_s uuid) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(pg_temp.nm(recipient) || ' <- ' || key || ': ' || txt, E'\n       ' ORDER BY pg_temp.nm(recipient), n), '(none)')
  FROM pg_temp.push_log WHERE ref = p_s::text $$;
CREATE FUNCTION pg_temp.npush(p_s uuid) RETURNS integer LANGUAGE sql AS $$ SELECT count(*)::int FROM pg_temp.push_log WHERE ref = p_s::text $$;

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
CREATE FUNCTION pg_temp.my(p_u uuid) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.u(p_u, 'SELECT public.reconcile_my_streaks()::text') $$;
CREATE FUNCTION pg_temp.ok(p_t text, p_ok boolean, p_info text DEFAULT '') RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN coalesce(p_ok, false) THEN 'PASS ' ELSE 'FAIL ' END || p_t
         || CASE WHEN coalesce(p_info, '') <> '' THEN E'\n       ' || p_info ELSE '' END $$;

-- ═════════ phase 0: live bodies ═════════
-- A0, the 2026-12-05 shape: buddy team at 1 (last day the day before yesterday). o1 has a session from 90 minutes ago
-- (yesterday, inside grace); o2 did nothing yesterday. o1's own Coach Max streak is in the same state.
DO $p0$
DECLARE s uuid; c uuid; o1 uuid := pg_temp.id('o1'); o2 uuid := pg_temp.id('o2'); d date := pg_temp.day(pg_temp.id('o1'));
BEGIN
  s := pg_temp.tm('Check & Resume', o1, o2, 1, d - 2);
  c := pg_temp.tm('Coach Max', o1, NULL, 1, d - 2);
  PERFORM pg_temp.sess(o1, interval '90 minutes');
  PERFORM public.reconcile_stale_streaks();
  INSERT INTO pg_temp.res (line) VALUES (pg_temp.ok('A0 BEFORE (live bodies): team reset, o1''s Coach Max kept by grace; old push to both, nobody named',
    pg_temp.st(s) = 0 AND pg_temp.st(c) = 1, 'team ' || pg_temp.st(s) || ', o1 CM ' || pg_temp.st(c) || E'\n       ' || pg_temp.pushes(s)
    || E'\n       CM: ' || pg_temp.pushes(c)));
  -- Undo by hand (a rolled-back sub-block would take the result row with it).
  DELETE FROM team_members WHERE user_id IN (o1, o2);
  PERFORM pg_temp.cancel(o1);
  DELETE FROM pg_temp.push_log;
END
$p0$;

-- @@MIGRATION@@

-- ═════════ phase 1: after 20261205120000 + 20261205121000 ═════════
DO $p1$
DECLARE
  r text[] := ARRAY(SELECT line FROM pg_temp.res ORDER BY n);
  o1 uuid := pg_temp.id('o1'); o2 uuid := pg_temp.id('o2'); o3 uuid := pg_temp.id('o3'); o4 uuid := pg_temp.id('o4');
  d date := pg_temp.day(pg_temp.id('o1'));
  s uuid; c uuid; x uuid; j text; j2 text; n integer;
BEGIN
  -- ── Bug A: the hourly run ──
  BEGIN  -- A1 the 2026-12-05 shape again
    s := pg_temp.tm('Check & Resume', o1, o2, 1, d - 2);
    c := pg_temp.tm('Coach Max', o1, NULL, 1, d - 2);
    PERFORM pg_temp.sess(o1, interval '90 minutes');
    PERFORM public.reconcile_stale_streaks();
    r := r || pg_temp.ok('A1 AFTER: team reset; o1 (covered) told o2 missed, o2 told "you"; o1''s Coach Max kept, no push',
      pg_temp.st(s) = 0 AND pg_temp.st(c) = 1 AND pg_temp.npush(c) = 0
      AND (SELECT count(*) FROM pg_temp.push_log WHERE ref = s::text AND recipient = o1 AND txt LIKE '%Resume did not%') = 1
      AND (SELECT count(*) FROM pg_temp.push_log WHERE ref = s::text AND recipient = o2 AND txt LIKE '%: you did not%') = 1
      AND NOT EXISTS (SELECT 1 FROM pg_temp.push_log WHERE ref = s::text AND (txt LIKE '%: Check did not%' OR txt LIKE '%and Check did not%')),
      'team ' || pg_temp.st(s) || ', o1 CM ' || pg_temp.st(c) || E'\n       ' || pg_temp.pushes(s) || E'\n       CM: ' || pg_temp.pushes(c));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL A1 crashed: ' || SQLERRM);
  END;

  BEGIN  -- A2 solo miss, A3 both missed, A4 a running session covers the only member, A5 inconsistent row
    c := pg_temp.tm('Coach Max', o3, NULL, 4, d - 2);
    s := pg_temp.tm('Check & Resume', o1, o2, 2, d - 2);
    x := pg_temp.tm('Coach Max', o4, NULL, 3, d - 2);
    PERFORM pg_temp.sess(o4, interval '90 minutes');
    PERFORM public.reconcile_stale_streaks();
    r := r || pg_temp.ok('A2 solo miss: reset, "Coach Max: you did not check in yesterday"',
      pg_temp.st(c) = 0 AND pg_temp.npush(c) = 1, pg_temp.pushes(c));
    r := r || pg_temp.ok('A3 both missed: each told "you and <other>"',
      pg_temp.st(s) = 0 AND (SELECT count(*) FROM pg_temp.push_log WHERE ref = s::text AND txt LIKE '%: you and %') = 2, pg_temp.pushes(s));
    r := r || pg_temp.ok('A4 running session inside grace: no reset, no push', pg_temp.st(x) = 3 AND pg_temp.npush(x) = 0, pg_temp.pushes(x));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL A2-A4 crashed: ' || SQLERRM);
  END;

  BEGIN
    c := pg_temp.tm('Coach Max', o3, NULL, 2, NULL);
    PERFORM public.reconcile_stale_streaks();
    r := r || pg_temp.ok('A5 inconsistent row (NULL last day): still reset by the hourly run, no push (nobody missed)',
      pg_temp.st(c) = 0 AND pg_temp.npush(c) = 0, pg_temp.pushes(c));
    s := pg_temp.tm('Check & Resume', o1, o2, 6, d - 1);
    UPDATE team_streaks SET current_streak = 7 WHERE id = s;
    UPDATE team_streaks SET current_streak = 0 WHERE id = s;  -- a direct write to 0: the trigger no longer pushes
    r := r || pg_temp.ok('A6 trigger: milestone 7 still pushed to both; a drop to 0 outside the judge pushes nothing',
      (SELECT count(*) FROM pg_temp.push_log WHERE ref = s::text AND key = 'streak_milestone') = 2 AND pg_temp.npush(s) = 2, pg_temp.pushes(s));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL A5-A6 crashed: ' || SQLERRM);
  END;

  -- ── Bug B: cancel, then reconcile_my_streaks as that user ──
  BEGIN  -- B1 at risk; B4 the same cancel twice; others' broken streak untouched
    c := pg_temp.tm('Coach Max', o1, NULL, 1, d - 2);
    x := pg_temp.tm('Scale & Motion', o3, o4, 5, d - 2);  -- broken too, but not o1's
    PERFORM pg_temp.sess(o1, interval '90 minutes');
    PERFORM public.reconcile_stale_streaks();
    n := pg_temp.st(c);
    UPDATE team_streaks SET current_streak = 5 WHERE id = x;  -- the hourly run reset it; put it back to see o1's call leave it
    DELETE FROM pg_temp.push_log;
    PERFORM pg_temp.cancel(o1);
    j := pg_temp.my(o1);
    r := r || pg_temp.ok('B1 cancel with the streak at risk: kept by grace at :05, reset right after the cancel, push names "you"',
      n = 1 AND j = '{"reset_count": 1}' AND pg_temp.st(c) = 0 AND pg_temp.npush(c) = 1,
      'before cancel ' || n || ', reconcile_my_streaks ' || j || ', after ' || pg_temp.st(c) || E'\n       ' || pg_temp.pushes(c));
    r := r || pg_temp.ok('B1b another users'' broken streak is not touched by o1''s call',
      pg_temp.st(x) = 5 AND pg_temp.npush(x) = 0, 'Scale & Motion ' || pg_temp.st(x));
    j2 := pg_temp.my(o1);
    r := r || pg_temp.ok('B4 cancel twice: second call resets nothing and sends nothing',
      j2 = '{"reset_count": 0}' AND pg_temp.st(c) = 0 AND pg_temp.npush(c) = 1, 'second call ' || j2);
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL B1/B4 crashed: ' || SQLERRM);
  END;

  BEGIN  -- B2 not at risk: checked in yesterday, today's session cancelled
    c := pg_temp.tm('Coach Max', o1, NULL, 3, d - 1);
    PERFORM pg_temp.sess(o1, interval '20 minutes');
    PERFORM pg_temp.cancel(o1);
    j := pg_temp.my(o1);
    r := r || pg_temp.ok('B2 cancel with the streak not at risk: unchanged, no push',
      j = '{"reset_count": 0}' AND pg_temp.st(c) = 3 AND pg_temp.npush(c) = 0, 'reconcile_my_streaks ' || j || ', streak ' || pg_temp.st(c));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL B2 crashed: ' || SQLERRM);
  END;

  BEGIN  -- B3 the other member's session is still inside grace
    s := pg_temp.tm('Check & Resume', o1, o2, 4, d - 2);
    PERFORM pg_temp.sess(o1, interval '90 minutes');
    PERFORM pg_temp.sess(o2, interval '80 minutes');
    PERFORM public.reconcile_stale_streaks();
    n := pg_temp.st(s);
    PERFORM pg_temp.cancel(o1);
    j := pg_temp.my(o1);
    r := r || pg_temp.ok('B3 cancel while the buddy is still inside grace: o1 missed, so the shared streak resets; only o1 is named, o2''s session is untouched',
      n = 4 AND j = '{"reset_count": 1}' AND pg_temp.st(s) = 0
      AND EXISTS (SELECT 1 FROM active_checkin_sessions WHERE user_id = o2)
      AND (SELECT count(*) FROM pg_temp.push_log WHERE ref = s::text AND recipient = o2 AND txt LIKE '%Check did not%') = 1
      AND NOT EXISTS (SELECT 1 FROM pg_temp.push_log WHERE ref = s::text AND (txt LIKE '%: Resume did not%' OR txt LIKE '%and Resume did not%')),
      'before cancel ' || n || ', reconcile_my_streaks ' || j || E'\n       ' || pg_temp.pushes(s));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL B3 crashed: ' || SQLERRM);
  END;

  BEGIN  -- B3b own user only: o1 checked in yesterday, o2 missed; o1's call leaves o2's miss to the hourly run
    s := pg_temp.tm('Check & Resume', o1, o2, 4, d - 2);
    INSERT INTO daily_team_checkins (team_streak_id, user_id, check_in_date, check_in_time) VALUES (s, o1, d - 1, now() - interval '3 hours');
    PERFORM pg_temp.sess(o1, interval '20 minutes');
    PERFORM pg_temp.cancel(o1);
    j := pg_temp.my(o1);
    n := pg_temp.st(s);
    PERFORM public.reconcile_stale_streaks();
    r := r || pg_temp.ok('B3b teammate''s miss: o1''s call resets nothing; the hourly run still does, naming o2',
      j = '{"reset_count": 0}' AND n = 4 AND pg_temp.st(s) = 0
      AND (SELECT count(*) FROM pg_temp.push_log WHERE ref = s::text AND recipient = o1 AND txt LIKE '%Resume did not%') = 1,
      'after o1''s call ' || n || ', after the hourly run ' || pg_temp.st(s) || E'\n       ' || pg_temp.pushes(s));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL B3b crashed: ' || SQLERRM);
  END;

  BEGIN  -- B5 no team: o1 with no memberships; and an id with no profile at all
    j := pg_temp.my(o1);
    j2 := pg_temp.my(gen_random_uuid());
    r := r || pg_temp.ok('B5 cancel as a user with no team: nothing to judge, nothing written',
      j = '{"reset_count": 0}' AND j2 = '{"reset_count": 0}' AND (SELECT count(*) FROM pg_temp.push_log) = 0, j || ' / ' || j2);
    r := r || pg_temp.ok('B6 no auth.uid(): refused, never the all-users pass',
      pg_temp.u(NULL, 'SELECT public.reconcile_my_streaks()::text') LIKE 'ERR:P0001 unauthenticated%',
      pg_temp.u(NULL, 'SELECT public.reconcile_my_streaks()::text'));
    RAISE EXCEPTION 'undo' USING ERRCODE = 'P0098';
  EXCEPTION WHEN SQLSTATE 'P0098' THEN NULL; WHEN OTHERS THEN r := r || ('FAIL B5-B6 crashed: ' || SQLERRM);
  END;

  r := r || pg_temp.ok('T1 template: one streak_broken row with the new copy',
    (SELECT string_agg(title || ' / ' || body, ' | ') FROM push_templates WHERE key = 'streak_broken')
      = 'Streak reset / {team}: {who} did not check in yesterday, your streak reset.',
    (SELECT string_agg(title || ' / ' || body, ' | ') FROM push_templates WHERE key = 'streak_broken'));

  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END
$p1$;
ROLLBACK;
