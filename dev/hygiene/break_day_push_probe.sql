-- Probe for 20261229210000: the REAL _send_push (the suite stubs it), counted by the requests it queues. One
-- transaction that ends in RAISE EXCEPTION, so nothing is sent or kept. Test accounts only.
-- Before it is applied: (printf 'BEGIN;\n'; cat supabase/migrations/20261229210000_no_turn_push_on_break.sql; sed 1,/^BEGIN/d dev/hygiene/break_day_push_probe.sql) > <file>
-- After:  supabase db query --linked -f dev/hygiene/break_day_push_probe.sql
-- 1 = sent. Expected: each key 1 | 0 | 1 | 1, no "NOT SENT" line, and 0 for all three callers in the far zone.
BEGIN;
DO $probe$
DECLARE
  C constant uuid := 'cf4946f5-f921-4e81-bbf4-88d574e8baf5';  -- testtest1, the recipient
  A constant uuid := '5e67f64d-16e3-4b09-9b00-ddc49df8c3f6';  -- rokitest1, the sender
  STR constant uuid := gen_random_uuid();                      -- a caller with no link to the recipient
  res text := ''; k text; d date; far date;
  t_far constant text := 'Pacific/Kiritimati';
BEGIN
  CREATE TEMP TABLE said (l text) ON COMMIT DROP;
  CREATE FUNCTION pg_temp.sent(u uuid, key text, s uuid) RETURNS int LANGUAGE plpgsql AS $f$
  DECLARE m bigint; n int; BEGIN
    SELECT coalesce(max(id),0) INTO m FROM net.http_request_queue;
    PERFORM public._send_push(u, key, '{"n":3,"next":4}'::jsonb, 'emerald', 'streaks', 'probe', 'brk', 'brk', false, s);
    SELECT count(*) INTO n FROM net.http_request_queue WHERE id > m; RETURN n; END $f$;
  PERFORM set_config('request.jwt.claims', '', true);
  UPDATE user_profiles SET timezone = 'Europe/Dublin' WHERE id = C;
  DELETE FROM break_day_usage WHERE user_id = C;
  d := (now() AT TIME ZONE 'Europe/Dublin')::date;
  FOREACH k IN ARRAY ARRAY['buddy_checked_in','coach_max_day1','coach_max_daily','coach_max_strong','coach_max_legend'] LOOP
    res := res || format(E'\n%s | no break: %s', k, pg_temp.sent(C, k, A));
    INSERT INTO break_day_usage (user_id, break_date, declared_at) VALUES (C, d, now());
    res := res || format(' | on a break: %s', pg_temp.sent(C, k, A));
    UPDATE break_day_usage SET cancelled_at = now() WHERE user_id = C;
    res := res || format(' | cancelled: %s', pg_temp.sent(C, k, A));
    UPDATE break_day_usage SET cancelled_at = NULL, break_date = d - 1 WHERE user_id = C;
    res := res || format(' | yesterday: %s', pg_temp.sent(C, k, A));
    DELETE FROM break_day_usage WHERE user_id = C;
  END LOOP;
  INSERT INTO break_day_usage (user_id, break_date, declared_at) VALUES (C, d, now());
  FOR k IN SELECT DISTINCT key FROM push_templates WHERE key NOT IN ('buddy_checked_in','coach_max_day1','coach_max_daily','coach_max_strong','coach_max_legend') ORDER BY 1 LOOP
    IF pg_temp.sent(C, k, A) <> 1 THEN res := res || E'\nNOT SENT on a break: ' || k; END IF;
  END LOOP;
  res := res || E'\nevery other template key checked on a break';
  -- Far from UTC: whichever of the two has another date than Dublin now.
  DELETE FROM break_day_usage WHERE user_id = C;
  UPDATE user_profiles SET timezone = t_far WHERE id = C;
  far := (now() AT TIME ZONE t_far)::date;
  INSERT INTO break_day_usage (user_id, break_date, declared_at) VALUES (C, far, now());
  res := res || format(E'\nfar zone, local day %s, Dublin day %s', far, d);
  res := res || format(E'\n  caller cron: %s', pg_temp.sent(C, 'buddy_checked_in', A));
  PERFORM set_config('request.jwt.claims', json_build_object('sub', C, 'role', 'authenticated')::text, true);
  res := res || format(' | caller linked: %s', pg_temp.sent(C, 'buddy_checked_in', A));
  PERFORM set_config('request.jwt.claims', json_build_object('sub', STR, 'role', 'authenticated')::text, true);
  res := res || format(' | caller not linked: %s', pg_temp.sent(C, 'buddy_checked_in', A));
  RAISE EXCEPTION 'PROBE_RESULTS%', res;
END $probe$;
ROLLBACK;
