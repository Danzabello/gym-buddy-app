-- Check-in coin preview (step 3.2e, check-in sheet). Route B, owner decision 2026-12-01.
-- 1. _checkin_reward_rules: the check-in amounts, the co-op bonus, the milestones and both caps, as one pure function
--    (no table reads). _apply_checkin_rewards and preview_checkin_coins both call it, so the money rules live once.
-- 2. _apply_checkin_rewards: replaced, mechanically. Diffed against the live body (md5 0dc2d55695f6e98cc0fa7f9026f9dd30,
--    read 2026-12-01, equal to 20261117110000 and the G0.2 pin). Every change:
--      the literal amounts (20/10 base, 10/5 co-op, 300/100 caps, 300 milestone ceiling) and the co-op, milestone and
--      cap IF blocks are gone; their values come from _checkin_reward_rules into the same locals;
--      the streak_milestone sum is read before the base awards instead of inside the milestone branch (the base awards
--      write only daily_checkin rows, so it is the same sum);
--      the teammate base takes v_base_xp / v_base_coins instead of the literals 20 / 10.
--    Unchanged: the L4 advisory lock first, the early return on an existing XP row, every query, every award call and
--    its order, the teammate loop, the return. No lock is added or reordered. ACL restated (G0.1).
-- 3. preview_checkin_coins(): read-only, no arguments, the caller from auth.uid(). What finish_checkin_session() with
--    no workout id would pay the caller in coins now. Copies (kept in step by suite G13, which compares it with a real
--    Finish on every case): the AND-gate and new-streak branch of _recompute_team_streak, and the invitee bonus
--    condition of _fulfil_invite_reward. Both functions get a COMMENT pointing back here; their bodies are not touched.
-- Rollback: dev/rollback_20261201120000.sql.

CREATE OR REPLACE FUNCTION public._checkin_reward_rules(
  p_streak integer, p_partner boolean, p_paid_xp integer, p_paid_coins integer, p_paid_ms_coins integer)
 RETURNS TABLE (base_xp integer, base_coins integer, coop_xp integer, coop_coins integer,
                cap_xp integer, cap_coins integer, ms_cap_coins integer,
                ms_xp integer, ms_coins integer, reasons jsonb,
                xp integer, coins integer, capped boolean, ms_pay integer)
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
-- One check-in payout for one streak and credit day. p_streak is the streak after the day was counted, p_partner
-- whether another human member already has a row for that streak and day, p_paid_* what the user was already paid on
-- that credit day (daily_checkin + partner_bonus XP and coins, and streak_milestone coins). xp and coins are the capped
-- check-in award; ms_pay the milestone coins under their own ceiling (ms_xp is never capped).
BEGIN
  base_xp := 20; base_coins := 10;
  coop_xp := 10; coop_coins := 5;
  cap_xp := 300; cap_coins := 100; ms_cap_coins := 300;
  ms_xp := 0; ms_coins := 0; reasons := '[]'::jsonb; capped := false;
  xp := base_xp; coins := base_coins;

  IF p_partner THEN
    xp := xp + coop_xp;
    coins := coins + coop_coins;
    reasons := reasons || jsonb_build_array('coop_bonus');
  END IF;

  IF p_streak = 7 THEN
    ms_xp := 50; ms_coins := 50;
    reasons := reasons || jsonb_build_array('milestone_7');
  ELSIF p_streak = 30 THEN
    ms_xp := 50; ms_coins := 100;
    reasons := reasons || jsonb_build_array('milestone_30');
  ELSIF p_streak = 100 THEN
    ms_xp := 50; ms_coins := 250;
    reasons := reasons || jsonb_build_array('milestone_100');
  END IF;

  IF p_paid_xp + xp > cap_xp THEN
    xp := GREATEST(0, cap_xp - p_paid_xp);
    capped := true;
  END IF;
  IF p_paid_coins + coins > cap_coins THEN
    coins := GREATEST(0, cap_coins - p_paid_coins);
    capped := true;
  END IF;

  ms_pay := CASE WHEN ms_xp > 0 THEN LEAST(ms_coins, GREATEST(0, ms_cap_coins - p_paid_ms_coins)) ELSE 0 END;
  RETURN NEXT;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public._checkin_reward_rules(integer, boolean, integer, integer, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._checkin_reward_rules(integer, boolean, integer, integer, integer) TO service_role;

CREATE OR REPLACE FUNCTION public._apply_checkin_rewards(p_user_id uuid, p_streak_id uuid, p_check_in_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_ref text := p_streak_id::text || ':' || p_check_in_date::text;
  v_current_streak integer;
  v_rule record;
  v_base_xp integer;
  v_base_coins integer;
  v_xp integer;
  v_coins integer;
  v_coop_xp integer;
  v_coop_coins integer;
  v_milestone_xp integer;
  v_milestone_coins integer;
  v_reasons jsonb;
  v_partner_checked_in boolean := false;
  v_teammate record;
  v_coach_max_id uuid := '00000000-0000-0000-0000-000000000001';
  v_old_level integer;
  v_new_level integer;
  v_daily_cap_xp integer;
  v_daily_cap_coins integer;
  v_milestone_cap_coins integer;
  v_already_xp integer;
  v_already_coins integer;
  v_already_ms_coins integer;
  v_ms_pay integer := 0;
  v_capped boolean := false;
BEGIN
  -- One payout run per (streak, day) at a time, so the existence checks
  -- below cannot race a concurrent run for a teammate.
  PERFORM pg_advisory_xact_lock(hashtext('checkin_rewards:' || v_ref));

  IF EXISTS (
    SELECT 1 FROM xp_transactions
    WHERE user_id = p_user_id AND reference_id = v_ref
  ) THEN
    RETURN jsonb_build_object('already_awarded', true);
  END IF;

  SELECT level INTO v_old_level FROM user_profiles WHERE id = p_user_id;
  v_old_level := COALESCE(v_old_level, 1);

  SELECT current_streak INTO v_current_streak FROM team_streaks WHERE id = p_streak_id;
  v_current_streak := COALESCE(v_current_streak, 1);

  SELECT EXISTS (
    SELECT 1 FROM daily_team_checkins
    WHERE team_streak_id = p_streak_id
      AND check_in_date = p_check_in_date
      AND user_id <> p_user_id
      AND user_id <> v_coach_max_id
  ) INTO v_partner_checked_in;

  -- Daily cap for the primary user, counted by credit day: the date after the
  -- last colon of reference_id (streak:day), not the day the row was created (CAP-2).
  SELECT COALESCE(SUM(amount), 0) INTO v_already_xp
  FROM xp_transactions
  WHERE user_id = p_user_id
    AND transaction_type = 'xp_award' AND description IN ('daily_checkin', 'partner_bonus')
    AND substring(reference_id from '[^:]*$') = p_check_in_date::text;

  SELECT COALESCE(SUM(amount), 0) INTO v_already_coins
  FROM coin_transactions
  WHERE user_id = p_user_id
    AND transaction_type IN ('daily_checkin', 'partner_bonus')
    AND substring(reference_id from '[^:]*$') = p_check_in_date::text;

  -- Milestone coins already paid on the credit day. Read here, before the base awards below, which never write
  -- this type, so the sum is the one the milestone branch used to read after them.
  SELECT COALESCE(SUM(amount), 0) INTO v_already_ms_coins
  FROM coin_transactions
  WHERE user_id = p_user_id
    AND transaction_type = 'streak_milestone'
    AND substring(reference_id from '[^:]*$') = p_check_in_date::text;

  -- The amounts, the co-op bonus, the milestones and both caps live in _checkin_reward_rules, which
  -- preview_checkin_coins() calls too. Milestone and co-op amounts stay in locals so the retro teammate loop
  -- reuses them (same v_current_streak, same call -> symmetric by construction).
  SELECT * INTO v_rule FROM public._checkin_reward_rules(
    v_current_streak, v_partner_checked_in, v_already_xp, v_already_coins, v_already_ms_coins);
  v_base_xp := v_rule.base_xp;           v_base_coins := v_rule.base_coins;
  v_coop_xp := v_rule.coop_xp;           v_coop_coins := v_rule.coop_coins;
  v_milestone_xp := v_rule.ms_xp;        v_milestone_coins := v_rule.ms_coins;
  v_daily_cap_xp := v_rule.cap_xp;       v_daily_cap_coins := v_rule.cap_coins;
  v_milestone_cap_coins := v_rule.ms_cap_coins;
  v_xp := v_rule.xp;                     v_coins := v_rule.coins;
  v_capped := v_rule.capped;             v_reasons := v_rule.reasons;

  PERFORM award_xp(p_user_id, v_xp, 'daily_checkin', v_ref);
  PERFORM award_coins(p_user_id, v_coins, 'daily_checkin', 'Daily check-in rewards', v_ref);

  -- Milestone, outside the daily caps, under its own coin ceiling for the credit day. Paid before the level read below.
  IF v_milestone_xp > 0 THEN
    v_ms_pay := v_rule.ms_pay;
    PERFORM award_xp(p_user_id, v_milestone_xp, 'streak_milestone', v_ref);
    PERFORM award_coins(p_user_id, v_ms_pay, 'streak_milestone', 'Streak milestone', v_ref);
  END IF;

  SELECT level INTO v_new_level FROM user_profiles WHERE id = p_user_id;

  IF v_partner_checked_in THEN
    FOR v_teammate IN
      SELECT DISTINCT dtc.user_id
      FROM daily_team_checkins dtc
      WHERE dtc.team_streak_id = p_streak_id
        AND dtc.check_in_date = p_check_in_date
        AND dtc.user_id <> p_user_id
        AND dtc.user_id <> v_coach_max_id
    LOOP
      DECLARE
        -- Owed-checks: each entitlement deduped by its own kind + reference_id
        -- (XP rows carry the kind in description, coin rows in transaction_type).
        v_t_owed_base boolean;
        v_t_owed_coop boolean;
        v_t_owed_ms boolean;
        v_t_already_xp integer;
        v_t_already_coins integer;
        v_t_already_ms_coins integer;
        v_t_base_xp integer := 0;
        v_t_base_coins integer := 0;
        v_t_coop_xp integer := 0;
        v_t_coop_coins integer := 0;
        v_t_room_xp integer;
        v_t_room_coins integer;
        v_t_ms_pay integer;
      BEGIN
        v_t_owed_base := NOT EXISTS (
          SELECT 1 FROM xp_transactions
          WHERE user_id = v_teammate.user_id
            AND transaction_type = 'xp_award' AND description = 'daily_checkin'
            AND reference_id = v_ref
        );
        v_t_owed_coop := NOT EXISTS (
          SELECT 1 FROM coin_transactions
          WHERE user_id = v_teammate.user_id
            AND transaction_type = 'partner_bonus'
            AND reference_id = v_ref
        );
        v_t_owed_ms := v_milestone_xp > 0 AND NOT EXISTS (
          SELECT 1 FROM xp_transactions
          WHERE user_id = v_teammate.user_id
            AND transaction_type = 'xp_award' AND description = 'streak_milestone'
            AND reference_id = v_ref
        );

        IF v_t_owed_base OR v_t_owed_coop OR v_t_owed_ms THEN
          -- The base is the primary's, from _checkin_reward_rules (20 XP / 10 coins);
          -- the milestone is paid by its own branch below, not folded into base.
          IF v_t_owed_base THEN
            v_t_base_xp := v_base_xp;
            v_t_base_coins := v_base_coins;
          END IF;
          IF v_t_owed_coop THEN
            v_t_coop_xp := v_coop_xp;
            v_t_coop_coins := v_coop_coins;
          END IF;

          -- Teammate's cap window: the same credit day (CAP-2).
          SELECT COALESCE(SUM(amount), 0) INTO v_t_already_xp
          FROM xp_transactions
          WHERE user_id = v_teammate.user_id
            AND transaction_type = 'xp_award' AND description IN ('daily_checkin', 'partner_bonus')
            AND substring(reference_id from '[^:]*$') = p_check_in_date::text;

          SELECT COALESCE(SUM(amount), 0) INTO v_t_already_coins
          FROM coin_transactions
          WHERE user_id = v_teammate.user_id
            AND transaction_type IN ('daily_checkin', 'partner_bonus')
            AND substring(reference_id from '[^:]*$') = p_check_in_date::text;

          -- Cap the combined owed amount: base takes the remaining room
          -- first, co-op whatever is left after that.
          v_t_room_xp := GREATEST(0, v_daily_cap_xp - v_t_already_xp);
          v_t_room_coins := GREATEST(0, v_daily_cap_coins - v_t_already_coins);
          v_t_base_xp := LEAST(v_t_base_xp, v_t_room_xp);
          v_t_base_coins := LEAST(v_t_base_coins, v_t_room_coins);
          v_t_coop_xp := LEAST(v_t_coop_xp, v_t_room_xp - v_t_base_xp);
          v_t_coop_coins := LEAST(v_t_coop_coins, v_t_room_coins - v_t_base_coins);

          -- Award each owed part even when capped to 0: the ref-tagged txn
          -- is what marks the entitlement as covered for future dedup.
          IF v_t_owed_base THEN
            PERFORM award_xp(v_teammate.user_id, v_t_base_xp, 'daily_checkin', v_ref);
            PERFORM award_coins(v_teammate.user_id, v_t_base_coins, 'daily_checkin', 'Daily check-in rewards', v_ref);
          END IF;
          IF v_t_owed_coop THEN
            PERFORM award_xp(v_teammate.user_id, v_t_coop_xp, 'partner_bonus', v_ref);
            PERFORM award_coins(v_teammate.user_id, v_t_coop_coins, 'partner_bonus', 'Partner checked in too!', v_ref);
          END IF;
          IF v_t_owed_ms THEN
            SELECT COALESCE(SUM(amount), 0) INTO v_t_already_ms_coins
            FROM coin_transactions
            WHERE user_id = v_teammate.user_id
              AND transaction_type = 'streak_milestone'
              AND substring(reference_id from '[^:]*$') = p_check_in_date::text;
            v_t_ms_pay := LEAST(v_milestone_coins, GREATEST(0, v_milestone_cap_coins - v_t_already_ms_coins));
            PERFORM award_xp(v_teammate.user_id, v_milestone_xp, 'streak_milestone', v_ref);
            PERFORM award_coins(v_teammate.user_id, v_t_ms_pay, 'streak_milestone', 'Streak milestone', v_ref);
          END IF;
        END IF;
      END;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'xp_awarded', v_xp + v_milestone_xp,
    'coins_awarded', v_coins + v_ms_pay,
    'current_streak', v_current_streak,
    'reasons', v_reasons,
    'old_level', v_old_level,
    'new_level', v_new_level,
    'did_level_up', v_new_level > v_old_level,
    'daily_cap_reached', v_capped
  );
END;
$function$;
REVOKE EXECUTE ON FUNCTION public._apply_checkin_rewards(uuid, uuid, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._apply_checkin_rewards(uuid, uuid, date) TO service_role;

CREATE OR REPLACE FUNCTION public.preview_checkin_coins()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- What finish_checkin_session() with no workout id would pay the caller in coins if it ran now. Read-only (STABLE:
-- no writes, no row or advisory locks). Amounts, co-op, milestones and both caps come from _checkin_reward_rules, as
-- in _apply_checkin_rewards. Two copies, kept in step by suite G13 (preview against a real Finish on every case):
--   the AND-gate and new-streak branch of _recompute_team_streak, evaluated as if the caller's row were in and the
--   caller's break for the day cancelled, as _credit_checkin does first;
--   the invitee bonus condition of the _fulfil_invite_reward trigger (20 coins, once per account).
-- Not counted: achievement coins (the client's achievement checks pay them after the Finish) and the M6a partner
-- credit (a Finish with a workout id only; the check-in sheet never sends one).
DECLARE
  v_uid uuid := auth.uid();
  v_coach_max_id constant uuid := '00000000-0000-0000-0000-000000000001';
  v_start timestamptz;
  v_ok boolean;
  v_day date;
  t record;
  q record;
  v_members uuid[];
  v_cur integer;
  v_new integer;
  v_gap_ok boolean;
  v_partner boolean;
  v_paid_xp integer;
  v_paid_coins integer;
  v_paid_ms integer;
  v_teams integer := 0;
  v_in integer := 0;      -- teams where the day is already mine or already counted: nothing to pay
  v_closes integer := 0;  -- teams my check-in closes and that pay (perhaps 0 under the cap)
  v_rows integer := 0;    -- teams where a check-in row would be written
  v_base integer := 0;
  v_coop integer := 0;
  v_ms integer := 0;
  v_invite integer := 0;
  v_capped boolean := false;
  v_total integer;
  v_reason text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;

  -- The session finish_checkin_session (a) credits, read without its FOR UPDATE: started at most 3h30 ago and not
  -- tied to a workout the caller left. Its 15-minute floor is left out: the sheet locks Finish until its goal, which
  -- is never under 15 minutes.
  SELECT COALESCE(w.workout_started_at, s.started_at),
         COALESCE(w.workout_started_at, s.started_at) BETWEEN now() - interval '210 minutes' AND now()
           AND NOT COALESCE(CASE WHEN v_uid = w.user_id THEN w.creator_cancelled ELSE w.buddy_cancelled END, false)
  INTO v_start, v_ok
  FROM active_checkin_sessions s
  LEFT JOIN workouts w ON w.id = s.workout_id AND v_uid IN (w.user_id, w.buddy_id)
  WHERE s.user_id = v_uid;
  v_day := public._credit_day(v_uid, COALESCE(v_start, now()));

  IF NOT COALESCE(v_ok, false) THEN
    v_reason := 'not_eligible';
  ELSE
    -- Payouts already on this credit day: the rows _apply_checkin_rewards counts.
    SELECT COALESCE(SUM(amount), 0) INTO v_paid_xp FROM xp_transactions
    WHERE user_id = v_uid AND transaction_type = 'xp_award' AND description IN ('daily_checkin', 'partner_bonus')
      AND substring(reference_id from '[^:]*$') = v_day::text;
    SELECT COALESCE(SUM(amount), 0) INTO v_paid_coins FROM coin_transactions
    WHERE user_id = v_uid AND transaction_type IN ('daily_checkin', 'partner_bonus')
      AND substring(reference_id from '[^:]*$') = v_day::text;
    SELECT COALESCE(SUM(amount), 0) INTO v_paid_ms FROM coin_transactions
    WHERE user_id = v_uid AND transaction_type = 'streak_milestone'
      AND substring(reference_id from '[^:]*$') = v_day::text;

    FOR t IN
      SELECT ts.id, ts.team_id, ts.current_streak, ts.last_workout_date
      FROM team_streaks ts JOIN team_members tm ON tm.team_id = ts.team_id
      WHERE tm.user_id = v_uid AND ts.is_active = true
      ORDER BY ts.id
    LOOP
      v_teams := v_teams + 1;
      -- _credit_checkin: a team I already have today's row on gets no row and pays nothing.
      IF EXISTS (SELECT 1 FROM daily_team_checkins
                 WHERE team_streak_id = t.id AND user_id = v_uid AND check_in_date = v_day) THEN
        v_in := v_in + 1;
        CONTINUE;
      END IF;
      v_rows := v_rows + 1;

      -- Copy of _recompute_team_streak's AND-gate, my row in and my break cancelled: every other human member has a
      -- row or an uncancelled break for the day. Its part (2), a genuine workout, is my own row.
      SELECT array_agg(user_id) INTO v_members
      FROM team_members WHERE team_id = t.team_id AND user_id <> v_coach_max_id;
      CONTINUE WHEN EXISTS (
        SELECT 1 FROM unnest(v_members) AS uid
        WHERE uid <> v_uid
          AND NOT EXISTS (SELECT 1 FROM daily_team_checkins d
                          WHERE d.team_streak_id = t.id AND d.user_id = uid AND d.check_in_date = v_day)
          AND NOT EXISTS (SELECT 1 FROM break_day_usage b
                          WHERE b.user_id = uid AND b.break_date = v_day AND b.cancelled_at IS NULL));

      -- Copy of its branch: the streak after the recompute, or no payout.
      v_cur := COALESCE(t.current_streak, 0);
      IF t.last_workout_date IS NULL OR t.last_workout_date = v_day THEN
        IF t.last_workout_date = v_day AND v_cur > 0 THEN  -- already_today
          v_in := v_in + 1;
          CONTINUE;
        END IF;
        v_new := 1;
      ELSIF v_day - t.last_workout_date = 1 THEN
        v_new := v_cur + 1;
      ELSIF v_day - t.last_workout_date > 1 THEN
        IF v_cur = 0 THEN
          v_new := 1;
        ELSE
          -- The gap keeps the streak only when every member was on break on every day of it.
          SELECT NOT EXISTS (
            SELECT 1
            FROM generate_series((t.last_workout_date + 1)::timestamp, (v_day - 1)::timestamp, interval '1 day') AS g(day)
            CROSS JOIN unnest(v_members) AS uid
            WHERE NOT EXISTS (SELECT 1 FROM break_day_usage b
                              WHERE b.user_id = uid AND b.break_date = g.day::date AND b.cancelled_at IS NULL))
          INTO v_gap_ok;
          v_new := CASE WHEN v_gap_ok THEN v_cur + 1 ELSE 1 END;
        END IF;
      ELSE  -- same_day_or_past: a later day is already counted
        v_in := v_in + 1;
        CONTINUE;
      END IF;

      -- _apply_checkin_rewards pays a streak and day once.
      IF EXISTS (SELECT 1 FROM xp_transactions
                 WHERE user_id = v_uid AND reference_id = t.id::text || ':' || v_day::text) THEN
        v_in := v_in + 1;
        CONTINUE;
      END IF;

      v_closes := v_closes + 1;
      v_partner := EXISTS (SELECT 1 FROM daily_team_checkins
                           WHERE team_streak_id = t.id AND check_in_date = v_day
                             AND user_id <> v_uid AND user_id <> v_coach_max_id);
      SELECT * INTO q FROM public._checkin_reward_rules(v_new, v_partner, v_paid_xp, v_paid_coins, v_paid_ms);
      v_base := v_base + LEAST(q.coins, q.base_coins);
      v_coop := v_coop + q.coins - LEAST(q.coins, q.base_coins);
      v_ms := v_ms + q.ms_pay;
      v_capped := v_capped OR q.coins < q.base_coins + CASE WHEN v_partner THEN q.coop_coins ELSE 0 END
                           OR q.ms_pay < q.ms_coins;
      -- The rows this payout writes, which the next team's caps count.
      v_paid_xp := v_paid_xp + q.xp;
      v_paid_coins := v_paid_coins + q.coins;
      v_paid_ms := v_paid_ms + q.ms_pay;
    END LOOP;

    -- Copy of the _fulfil_invite_reward condition: an account that joined through an accepted invite gets 20 coins,
    -- once, on the first check-in row written for it.
    IF v_rows > 0
       AND NOT EXISTS (SELECT 1 FROM coin_transactions WHERE user_id = v_uid AND transaction_type = 'invite_bonus')
       AND EXISTS (SELECT 1 FROM invites i JOIN auth.users u ON u.id = v_uid
                   WHERE i.accepted_by = v_uid AND i.status = 'accepted' AND u.created_at > i.created_at) THEN
      v_invite := 20;
    END IF;
  END IF;

  v_total := v_base + v_coop + v_ms + v_invite;
  v_reason := COALESCE(v_reason, CASE
    WHEN v_teams = 0 THEN 'no_teams'
    WHEN v_total > 0 THEN 'ok'
    WHEN v_in = v_teams THEN 'already_checked_in'
    WHEN v_closes > 0 THEN 'daily_limit'
    ELSE 'day_not_closed' END);

  RETURN jsonb_build_object(
    'total', v_total, 'base', v_base, 'coop', v_coop, 'milestone', v_ms, 'invite_bonus', v_invite,
    'capped', v_capped, 'reason', v_reason, 'credit_date', v_day);
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.preview_checkin_coins() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preview_checkin_coins() TO authenticated;

COMMENT ON FUNCTION public._recompute_team_streak(uuid, date) IS
  'Its AND-gate and new-streak branch are copied, read-only, into preview_checkin_coins() (20261201120000). Change both together; suite G13 compares the preview with a real Finish.';
COMMENT ON FUNCTION public._fulfil_invite_reward() IS
  'Its invitee bonus condition (20 coins, once per account) is copied into preview_checkin_coins() (20261201120000). Change both together; suite G13 checks it.';
