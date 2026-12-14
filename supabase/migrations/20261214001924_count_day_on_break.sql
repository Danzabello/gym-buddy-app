-- Count the day when a break completes it. NOT APPLIED: the owner applies it (CLAUDE.md, Migrations).
-- Before: only a check-in recounted the day. A checks in, then B declares a break: the day was complete but never
-- counted, and the next day both checked in the streak fell to 1. Break first, then check-in, always worked.
-- After: declare_break_day recounts today for the caller's streaks and pays the teammate, so both orders match.
-- Body is the live one (md5 32ccacb6a38f51962da450192c0e25e0) plus the lock, the loop and its variable.
-- Rollback: re-run the function and grants in 20260703192417_server_enforced_weekly_break_limit.sql (lines 6 to 69).
CREATE OR REPLACE FUNCTION public.declare_break_day()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid        uuid := auth.uid();
  v_today      date;
  v_week_start date;
  v_max        integer;
  v_used       integer;
  v_row_id     uuid;
  r            record;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_authenticated');
  END IF;

  -- One declare at a time per user: closes the count-then-insert race.
  PERFORM pg_advisory_xact_lock(hashtext('break_day:' || v_uid::text));

  -- Server-computed, user's own local frame (same as all streak RPCs).
  v_today      := (now() AT TIME ZONE safe_user_tz(v_uid))::date;
  v_week_start := date_trunc('week', v_today)::date;  -- ISO Monday

  SELECT max_break_days INTO v_max
  FROM weekly_break_plans
  WHERE user_id = v_uid AND week_start_date = v_week_start;

  IF v_max IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'no_plan');
  END IF;

  SELECT count(*) INTO v_used
  FROM break_day_usage
  WHERE user_id = v_uid
    AND break_date BETWEEN v_week_start AND v_week_start + 6
    AND cancelled_at IS NULL;

  IF v_used >= v_max THEN
    RETURN jsonb_build_object('success', false, 'reason', 'limit_reached',
                              'used', v_used, 'max', v_max);
  END IF;

  PERFORM public._lock_credit(ARRAY[v_uid], true);  -- L2+L3: before any write, as _credit_checkin does

  -- Today only, date computed here -- the client never supplies one.
  -- Conflict with an ACTIVE row is a no-op (WHERE fails -> v_row_id NULL).
  INSERT INTO break_day_usage (user_id, break_date, declared_at, cancelled_at)
  VALUES (v_uid, v_today, now(), null)
  ON CONFLICT (user_id, break_date)
    DO UPDATE SET cancelled_at = null, declared_at = now()
    WHERE break_day_usage.cancelled_at IS NOT NULL
  RETURNING id INTO v_row_id;

  IF v_row_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'already_declared',
                              'used', v_used, 'max', v_max);
  END IF;

  -- A break can be the last thing today was waiting for (a teammate already checked in), so count the day now, as a
  -- check-in would. Any checked-in teammate will do as payee: _apply_checkin_rewards pays everyone with a row that day.
  FOR r IN
    SELECT ts.id, (SELECT d.user_id FROM daily_team_checkins d
                   WHERE d.team_streak_id = ts.id AND d.check_in_date = v_today
                     AND d.user_id NOT IN (v_uid, '00000000-0000-0000-0000-000000000001')
                   ORDER BY d.check_in_time LIMIT 1) AS payee
    FROM team_streaks ts JOIN team_members tm ON tm.team_id = ts.team_id
    WHERE tm.user_id = v_uid AND ts.is_active = true
    ORDER BY ts.id
  LOOP
    IF (public._recompute_team_streak(r.id, v_today)->>'updated')::boolean THEN
      PERFORM public._apply_checkin_rewards(r.payee, r.id, v_today);
    END IF;
  END LOOP;

  RETURN jsonb_build_object('success', true, 'break_date', v_today,
                            'used', v_used + 1, 'max', v_max);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.declare_break_day() FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.declare_break_day() TO authenticated;
