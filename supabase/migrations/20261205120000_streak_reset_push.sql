-- Streak reset push names the team and who missed (p2e-streak-push, Bug A). NOT APPLIED: the owner applies it
-- (CLAUDE.md, Migrations). Report: dev/p2e_streak_push_report.md. Rollback: dev/rollback_20261205120000.sql.
-- Before: trigger on_streak_update pushed streak_broken ("{n} days with {team}. Start the next one today.") to every
-- member on any drop of current_streak to 0. It sees only the row, so it could not say who missed, and it reached a
-- member whose running session the grace window still covered (2026-12-05: the buddy missed, the covered user was told
-- "Streak ended").
--  1. _notify_streak_reset(streak, team, missers): new. Sends streak_broken to each member with {team} and {who}:
--     "you" for a misser reading their own push, else the misser's first name; two missers joined by " and ".
--     Same type, ref (streak id), tag, colour and channel as the trigger used, so send-notification, the app's
--     routing and the inbox are unchanged. No missers, no push. The only builder of this text.
--  2. push_templates streak_broken: title "Streak reset", body "{team}: {who} did not check in yesterday, your
--     streak reset." The only copy of the words.
--  3. notify_streak_update: the zero branch removed; the milestone branch is unchanged. Built from live
--     (md5 of pg_get_functiondef b82ad216cc8e712d4bf240e0583ad326 on 2026-12-05); no other line changes.
--  4. reconcile_stale_streaks: one line added after _record_streak_loss, calling (1) with the missers its grace
--     check produced, so a member the grace window or a running session covers is never named. Built from live
--     (md5 a629e06c27e763ddf1ef71d9eb8f0ca8 on 2026-12-05); no other line changes. The unjudged reset of an
--     inconsistent row (NULL last_workout_date) now sends nothing: nobody missed.
-- 1-day losses are still pushed (as before; streak_events still records only 2+). No coin, xp or reward logic changes.
-- Lock order unchanged: the push is an L5 write after the L2 streak lock. Grants restated; no table or policy changes.
-- Safe to rerun.

CREATE OR REPLACE FUNCTION public._notify_streak_reset(p_streak_id uuid, p_team_id uuid, p_missers uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE
  v_team text;
  v_member uuid;
  v_who text;
BEGIN
  IF COALESCE(cardinality(p_missers), 0) = 0 THEN
    RETURN;
  END IF;
  SELECT COALESCE(NULLIF(btrim(team_name), ''), 'Your team') INTO v_team FROM buddy_teams WHERE id = p_team_id;
  FOR v_member IN SELECT user_id FROM team_members WHERE team_id = p_team_id ORDER BY user_id LOOP
    SELECT string_agg(CASE WHEN m.id = v_member THEN 'you'
                           ELSE COALESCE(NULLIF(split_part(btrim(COALESCE(up.display_name, up.username, '')), ' ', 1), ''),
                                         'your buddy') END,
                      ' and ' ORDER BY m.id <> v_member, m.id)
    INTO v_who
    FROM unnest(p_missers) AS m(id) LEFT JOIN user_profiles up ON up.id = m.id;
    -- _send_push skips Coach Max.
    PERFORM public._send_push(v_member, 'streak_broken', jsonb_build_object('team', v_team, 'who', v_who),
      'red', 'streaks', 'streak_broken', p_streak_id::text, 'streak_' || p_team_id, false, NULL);
  END LOOP;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public._notify_streak_reset(uuid, uuid, uuid[]) FROM PUBLIC, anon, authenticated;

UPDATE public.push_templates
SET title = 'Streak reset', body = '{team}: {who} did not check in yesterday, your streak reset.'
WHERE key = 'streak_broken';

CREATE OR REPLACE FUNCTION public.notify_streak_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_member uuid;
  v_team_name text;
BEGIN
  SELECT COALESCE(team_name, 'your buddy') INTO v_team_name FROM buddy_teams WHERE id = NEW.team_id;

  IF NEW.current_streak != OLD.current_streak AND NEW.current_streak IN (7, 14, 30, 50, 100) THEN
    FOR v_member IN SELECT user_id FROM team_members WHERE team_id = NEW.team_id LOOP
      PERFORM public._send_push(v_member, 'streak_milestone',
        jsonb_build_object('n', NEW.current_streak, 'team', v_team_name), 'emerald', 'streaks',
        'streak_milestone', NEW.id::text, 'streak_' || NEW.team_id, false, NULL);
    END LOOP;
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.notify_streak_update() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reconcile_stale_streaks()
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
    ORDER BY id
    FOR NO KEY UPDATE  -- L2: ascending; a streak credited meanwhile is re-checked and skipped
  LOOP
    SELECT array_agg(user_id) INTO v_member_ids
    FROM team_members
    WHERE team_id = v_streak.team_id
      AND user_id <> '00000000-0000-0000-0000-000000000001';

    IF v_streak.last_workout_date IS NULL THEN
      -- Active streak count with no completed day on record: inconsistent,
      -- reset (unchanged from the current function).
      UPDATE team_streaks SET current_streak = 0, updated_at = now() WHERE id = v_streak.id;
      v_reset_count := v_reset_count + 1;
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

    IF v_broken THEN
      UPDATE team_streaks SET current_streak = 0, updated_at = now() WHERE id = v_streak.id;
      v_reset_count := v_reset_count + 1;
      PERFORM public._record_streak_loss(v_streak.team_id, v_streak.current_streak, v_missers);
      PERFORM public._notify_streak_reset(v_streak.id, v_streak.team_id, v_missers);  -- L5: push queued, sent at commit
    END IF;
  END LOOP;

  RETURN jsonb_build_object('reset_count', v_reset_count);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.reconcile_stale_streaks() FROM PUBLIC, anon, authenticated;
