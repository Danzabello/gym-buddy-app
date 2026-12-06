-- Re-check the caller's streaks right after a cancelled check-in (p2e-streak-push, Bug B). NOT APPLIED: the owner
-- applies it after 20261205120000 (CLAUDE.md, Migrations). Report: dev/p2e_streak_push_report.md.
-- Rollback: dev/rollback_20261205121000.sql.
-- Before: at :05 a session started on the user's yesterday (under 220 minutes old) exempts them from the hourly
-- reset. Cancelling deletes that row, but nothing re-judged the streak until the next :05, so Home kept the old count.
--  1. _reconcile_streaks(p_user uuid): the judge of reconcile_stale_streaks as 20261205120000 leaves it, moved here
--     with three changes, all inert when p_user is NULL: the loop takes only streaks of teams p_user is in; the
--     unjudged reset of an inconsistent row (NULL last_workout_date) runs only for NULL; a broken streak is reset only
--     when p_user is among its missers (a teammate's miss is left to the hourly run). Same L2 lock, same text G0.9 pins.
--  2. reconcile_stale_streaks(): calls (1) with NULL. Cron and its grants unchanged.
--  3. reconcile_my_streaks(): new RPC for the app, authenticated only. Calls (1) with auth.uid(); refuses without one,
--     so it can never run the all-users pass. Returns {reset_count}.
-- The app calls (3) best-effort after a cancel (its own session row delete, or leave_workout), so a build that runs
-- before this migration still cancels normally. Not a delete trigger: finish_checkin_session and process_stale_sessions
-- delete session rows after taking L2 to L5, and a trigger there would take L2 again out of order.
-- Lock order: (3) takes only L2 (streak rows, ascending id) and then L5 writes, like the hourly run.
-- No coin, xp or reward logic changes. No table or policy changes. Safe to rerun.

CREATE OR REPLACE FUNCTION public._reconcile_streaks(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_streak record;
  v_utc_today date := (now() AT TIME ZONE 'utc')::date;
  v_member_ids uuid[];
  v_member uuid;
  v_m_yesterday date;
  v_broken boolean;
  v_missers uuid[];
  v_reset_count integer := 0;
BEGIN
  FOR v_streak IN
    SELECT id, team_id, current_streak, last_workout_date
    FROM team_streaks
    WHERE is_active = true AND current_streak > 0
      AND (last_workout_date IS NULL OR last_workout_date < v_utc_today)
      AND (p_user IS NULL OR team_id IN (SELECT tm.team_id FROM team_members tm WHERE tm.user_id = p_user))
    ORDER BY id
    FOR NO KEY UPDATE  -- L2: ascending; a streak credited meanwhile is re-checked and skipped
  LOOP
    SELECT array_agg(user_id) INTO v_member_ids
    FROM team_members
    WHERE team_id = v_streak.team_id
      AND user_id <> '00000000-0000-0000-0000-000000000001';

    IF v_streak.last_workout_date IS NULL THEN
      -- Active streak count with no completed day on record: inconsistent,
      -- reset (unchanged from the current function). Hourly run only: nobody missed.
      IF p_user IS NULL THEN
        UPDATE team_streaks SET current_streak = 0, updated_at = now() WHERE id = v_streak.id;
        v_reset_count := v_reset_count + 1;
      END IF;
      CONTINUE;
    END IF;

    IF v_member_ids IS NULL THEN
      CONTINUE; -- memberless: nothing to judge (matches current behavior)
    END IF;

    v_broken := false;
    v_missers := '{}';

    FOREACH v_member IN ARRAY v_member_ids LOOP
      -- This member's own fully-elapsed yesterday.
      v_m_yesterday := (now() AT TIME ZONE public.safe_user_tz(v_member))::date - 1;

      IF v_streak.last_workout_date + 1 <= v_m_yesterday THEN
        IF EXISTS (
          SELECT 1
          FROM generate_series(
                 (v_streak.last_workout_date + 1)::timestamp,
                 v_m_yesterday::timestamp,
                 interval '1 day') AS g(day)
          WHERE NOT EXISTS (
              SELECT 1 FROM daily_team_checkins dtc
              WHERE dtc.team_streak_id = v_streak.id
                AND dtc.user_id = v_member
                AND dtc.check_in_date = g.day::date
            )
            AND NOT EXISTS (
              SELECT 1 FROM break_day_usage bdu
              WHERE bdu.user_id = v_member
                AND bdu.break_date = g.day::date
                AND bdu.cancelled_at IS NULL
            )
            -- Grace (Rule 1): a workout that started on this member's
            -- yesterday and is still running will be credited to that day.
            AND NOT (g.day::date = v_m_yesterday AND (
              EXISTS (
                SELECT 1 FROM active_checkin_sessions s
                WHERE s.user_id = v_member
                  AND s.started_at >= now() - interval '220 minutes'
                  AND (s.started_at AT TIME ZONE public.safe_user_tz(v_member))::date = g.day::date
              )
              OR EXISTS (
                SELECT 1 FROM workouts w
                WHERE w.status = 'in_progress'
                  AND w.workout_started_at >= now() - interval '220 minutes'
                  AND (w.workout_started_at AT TIME ZONE public.safe_user_tz(v_member))::date = g.day::date
                  AND ((w.user_id = v_member AND w.creator_ready AND NOT w.creator_cancelled)
                    OR (w.buddy_id = v_member AND w.buddy_ready AND NOT w.buddy_cancelled))
              )
            ))
        ) THEN
          v_broken := true;  -- STRICT: one member's definitive miss is enough
          v_missers := v_missers || v_member;  -- keep going: record every misser
        END IF;
      END IF;
    END LOOP;

    -- One user's run (reconcile_my_streaks) resets only on that user's own miss; a teammate's is the hourly run's.
    IF v_broken AND (p_user IS NULL OR p_user = ANY(v_missers)) THEN
      UPDATE team_streaks SET current_streak = 0, updated_at = now() WHERE id = v_streak.id;
      v_reset_count := v_reset_count + 1;
      PERFORM public._record_streak_loss(v_streak.team_id, v_streak.current_streak, v_missers);
      PERFORM public._notify_streak_reset(v_streak.id, v_streak.team_id, v_missers);  -- L5: push queued, sent at commit
    END IF;
  END LOOP;

  RETURN jsonb_build_object('reset_count', v_reset_count);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public._reconcile_streaks(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reconcile_stale_streaks()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  RETURN public._reconcile_streaks(NULL);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.reconcile_stale_streaks() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reconcile_my_streaks()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;
  RETURN public._reconcile_streaks(v_uid);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.reconcile_my_streaks() FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.reconcile_my_streaks() TO authenticated;
