-- Removing or blocking a buddy cancels the workouts of the two that have not started, and only buddies can invite.
-- Applied to live on 2026-12-30.
-- Rollback: dev/rollback_20261230180000.sql. Test: dev/chat/pair_workouts_test.sql.
-- Before: remove_friend left every workout; block_buddy closed only pending ones, as declined, which pushed
-- "declined"; and anybody could send a workout invite, with its push, to anybody.
-- After: scheduled ones, pending or accepted, either direction, become cancelled with no push. Running and finished
-- ones stay. A client can plan a workout alone, with Coach Max, or with an accepted buddy: else not_buddies.
-- The bodies are the live ones of 2026-12-30 plus the marked lines. md5(pg_get_functiondef) before:
--   remove_friend 86e1508f537addaefb636170b9373032, block_buddy 81c6e1c210d71c774b0bee70f12dd954,
--   _clamp_client_workout_writes 7a760c79203a5197f718ce88cdac5b34.
-- Grants, policies and search_path do not change.
SET LOCAL lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.remove_friend(p_friend_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller   uuid := auth.uid();
  v_team_ids uuid[];
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;

  IF p_friend_id IS NULL OR p_friend_id = v_caller THEN
    RAISE EXCEPTION 'invalid_friend_id';
  END IF;

  -- Authorization: the caller must actually be friends with p_friend_id.
  IF NOT EXISTS (
    SELECT 1 FROM friendships
    WHERE (user_id = v_caller     AND friend_id = p_friend_id)
       OR (user_id = p_friend_id  AND friend_id = v_caller)
  ) THEN
    RAISE EXCEPTION 'not_friends';
  END IF;

  -- Every shared, non-Coach-Max team the two users are both members of
  -- (normally exactly one). Only these teams are torn down.
  SELECT array_agg(bt.id) INTO v_team_ids
  FROM buddy_teams bt
  WHERE bt.is_coach_max_team = false
    AND EXISTS (SELECT 1 FROM team_members tm WHERE tm.team_id = bt.id AND tm.user_id = v_caller)
    AND EXISTS (SELECT 1 FROM team_members tm WHERE tm.team_id = bt.id AND tm.user_id = p_friend_id);

  -- chat lock 2, the one block_buddy holds: an invite being sent between the two (_clamp_client_workout_writes) lands
  -- before this and is cancelled below, or after it and is refused.
  PERFORM pg_advisory_xact_lock(hashtext('chat_pair'),
    hashtext(LEAST(v_caller, p_friend_id)::text || GREATEST(v_caller, p_friend_id)::text));

  -- Every workout of the two that has not started is off, either direction, with no push: status alone changes, and
  -- notify_workout_handshake sends only on buddy_status, closed_reason, planned_at or the *_cancelled flags. A running
  -- or finished one stays. Rows in id order, before the team_streaks rows (L2).
  PERFORM 1 FROM workouts
  WHERE status = 'scheduled'
    AND ((user_id = v_caller AND buddy_id = p_friend_id) OR (user_id = p_friend_id AND buddy_id = v_caller))
  ORDER BY id
  FOR UPDATE;  -- L0
  UPDATE workouts SET status = 'cancelled', updated_at = now()
  WHERE status = 'scheduled'
    AND ((user_id = v_caller AND buddy_id = p_friend_id) OR (user_id = p_friend_id AND buddy_id = v_caller));

  -- All deletes below share the function's single transaction — any failure
  -- rolls the whole thing back (this is the fix for the old non-atomic path).
  IF v_team_ids IS NOT NULL THEN
    DELETE FROM daily_team_checkins
    WHERE team_streak_id IN (
      SELECT id FROM team_streaks WHERE team_id = ANY(v_team_ids)
    );

    DELETE FROM team_streaks WHERE team_id = ANY(v_team_ids);
    DELETE FROM team_members WHERE team_id = ANY(v_team_ids);
    DELETE FROM buddy_teams  WHERE id = ANY(v_team_ids);
  END IF;

  DELETE FROM friendships
  WHERE (user_id = v_caller    AND friend_id = p_friend_id)
     OR (user_id = p_friend_id AND friend_id = v_caller);

  -- End every accepted invite between the two, both directions, so neither can rebuild the pair alone.
  UPDATE invites SET ended_at = now()  -- L5
  WHERE status = 'accepted' AND ended_at IS NULL
    AND ((inviter_id = v_caller    AND accepted_by = p_friend_id)
      OR (inviter_id = p_friend_id AND accepted_by = v_caller));

  RETURN true;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.remove_friend(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.remove_friend(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.block_buddy(p_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller uuid := auth.uid();
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;
  IF p_user_id IS NULL OR p_user_id = v_caller THEN
    RAISE EXCEPTION 'invalid_user';
  END IF;

  -- chat lock 1 (per blocker: the cap of 200 is exact), then chat lock 2 (a send for this pair runs before or after).
  PERFORM pg_advisory_xact_lock(hashtext('chat_blocker'), hashtext(v_caller::text));
  PERFORM pg_advisory_xact_lock(hashtext('chat_pair'),
    hashtext(LEAST(v_caller, p_user_id)::text || GREATEST(v_caller, p_user_id)::text));

  IF NOT EXISTS (SELECT 1 FROM public.user_profiles WHERE id = p_user_id) THEN
    RAISE EXCEPTION 'invalid_user';
  END IF;
  IF (SELECT count(*) FROM public.chat_blocks WHERE blocker_id = v_caller) >= 200
     AND NOT EXISTS (SELECT 1 FROM public.chat_blocks WHERE blocker_id = v_caller AND blocked_id = p_user_id) THEN
    RAISE EXCEPTION 'too_many_blocks';
  END IF;

  INSERT INTO public.chat_blocks (blocker_id, blocked_id) VALUES (v_caller, p_user_id)
  ON CONFLICT DO NOTHING;

  -- Every workout of the two that has not started is off, with no push, as in remove_friend: here too, because that
  -- does not run without a buddy row. Rows in id order, before remove_friend's team_streaks (L2).
  PERFORM 1 FROM public.workouts
  WHERE status = 'scheduled'
    AND ((user_id = v_caller AND buddy_id = p_user_id) OR (user_id = p_user_id AND buddy_id = v_caller))
  ORDER BY id
  FOR UPDATE;  -- L0
  UPDATE public.workouts SET status = 'cancelled', updated_at = now()
  WHERE status = 'scheduled'
    AND ((user_id = v_caller AND buddy_id = p_user_id) OR (user_id = p_user_id AND buddy_id = v_caller));

  -- remove_friend raises not_friends when no row exists, so only call it when there is one (any status).
  IF EXISTS (
    SELECT 1 FROM public.friendships
    WHERE (user_id = v_caller AND friend_id = p_user_id) OR (user_id = p_user_id AND friend_id = v_caller)
  ) THEN
    PERFORM public.remove_friend(p_user_id);
  ELSE
    -- No buddy row, so remove_friend does not run: end an accepted invite whose team was never made.
    UPDATE public.invites SET ended_at = now()  -- L5
    WHERE status = 'accepted' AND ended_at IS NULL
      AND ((inviter_id = v_caller  AND accepted_by = p_user_id)
        OR (inviter_id = p_user_id AND accepted_by = v_caller));
  END IF;
  RETURN true;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.block_buddy(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.block_buddy(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public._clamp_client_workout_writes()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    -- The app only ever creates scheduled workouts.
    IF NEW.status IS DISTINCT FROM 'scheduled' THEN
      RAISE EXCEPTION 'invalid_workout_status' USING ERRCODE = '22023';
    END IF;
    NEW.workout_started_at := NULL;
    -- A new invite is unanswered and nobody is "here" yet.
    NEW.buddy_status := 'pending';
    NEW.creator_ready := false;
    NEW.buddy_ready := false;
    NEW.creator_cancelled := false;
    NEW.buddy_cancelled := false;
    NEW.last_nudge_at := NULL;
    NEW.closed_reason := NULL;
    -- Only an accepted buddy can be invited; Coach Max is nobody's friendships row. A block deletes that row, so it is
    -- covered. The lock is chat lock 2, taken before invite_cap: see remove_friend.
    IF NEW.buddy_id IS NOT NULL AND NEW.buddy_id <> '00000000-0000-0000-0000-000000000001' THEN
      PERFORM pg_advisory_xact_lock(hashtext('chat_pair'),
        hashtext(LEAST(NEW.user_id, NEW.buddy_id)::text || GREATEST(NEW.user_id, NEW.buddy_id)::text));
      IF NOT EXISTS (
        SELECT 1 FROM friendships
        WHERE status = 'accepted'
          AND ((user_id = NEW.user_id AND friend_id = NEW.buddy_id) OR (user_id = NEW.buddy_id AND friend_id = NEW.user_id))
      ) THEN
        RAISE EXCEPTION 'not_buddies';
      END IF;
    END IF;
    IF NEW.buddy_id IS NOT NULL THEN
      PERFORM pg_advisory_xact_lock(hashtext('invite_cap:' || NEW.user_id::text));
      IF (SELECT count(*) FROM workouts
          WHERE user_id = NEW.user_id AND status = 'scheduled' AND buddy_status = 'pending'
            AND buddy_id IS NOT NULL AND planned_at + interval '15 minutes' >= now()) >= 5 THEN
        RAISE EXCEPTION 'invite_cap_reached';
      END IF;
    END IF;
  ELSE
    -- Every (re)start runs on the server clock; otherwise the start is
    -- immutable, so an old row can't be re-completed against an old start.
    IF NEW.status = 'in_progress' AND OLD.status IS DISTINCT FROM 'in_progress' THEN
      NEW.workout_started_at := now();
    ELSIF NEW.workout_started_at IS DISTINCT FROM OLD.workout_started_at THEN
      NEW.workout_started_at := OLD.workout_started_at;
    END IF;
    IF NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed'
       AND OLD.status IS DISTINCT FROM 'in_progress' THEN
      RAISE EXCEPTION 'invalid_workout_status' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.workout_completed_at > now() THEN
    NEW.workout_completed_at := now();
  END IF;

  -- Never more than the server-measured elapsed time (+1 min for device
  -- clock skew) and never more than 210 min, the auto-complete point.
  -- Only when status/duration change: those columns are then in the SET
  -- list, so the column-scoped >= 15 floor trigger also fires.
  IF NEW.status = 'completed' AND NEW.actual_duration_minutes IS NOT NULL
     AND (TG_OP = 'INSERT'
          OR NEW.actual_duration_minutes IS DISTINCT FROM OLD.actual_duration_minutes
          OR NEW.status IS DISTINCT FROM OLD.status) THEN
    NEW.actual_duration_minutes := LEAST(
      NEW.actual_duration_minutes,
      210,
      COALESCE(ceil(extract(epoch FROM now() - NEW.workout_started_at) / 60)::integer + 1, 210)
    );
  END IF;

  RETURN NEW;
END;
$function$;

-- Workouts of pairs that are no longer buddies, left by earlier removals: off, the same way. 0 on live on 2026-12-30.
UPDATE public.workouts w SET status = 'cancelled', updated_at = now()
WHERE w.status = 'scheduled' AND w.buddy_id IS NOT NULL AND w.buddy_id <> '00000000-0000-0000-0000-000000000001'
  AND NOT EXISTS (
    SELECT 1 FROM public.friendships f
    WHERE f.status = 'accepted'
      AND ((f.user_id = w.user_id AND f.friend_id = w.buddy_id) OR (f.user_id = w.buddy_id AND f.friend_id = w.user_id)));
