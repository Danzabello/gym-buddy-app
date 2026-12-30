-- Rollback for 20261230180000_cancel_pair_workouts.sql: puts remove_friend, block_buddy and
-- _clamp_client_workout_writes back to their live bodies of 2026-12-30. Safe to run twice; it raises, and changes
-- nothing, if a restored body does not have its old md5. Workouts already cancelled stay cancelled.
-- After running it: supabase migration repair --status reverted is NOT the next step (CLAUDE.md: never revert
-- existing versions); ask the owner how the history should record it.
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

  -- Open workout invites between the two, either direction, close the way decline_workout_invite closes one: the
  -- same three columns, so the same triggers fire (the inviter gets the usual invite_declined push, unless the
  -- inviter is the blocker). decline_workout_invite itself accepts only the invitee as caller (not_invitee), so the
  -- blocker-as-inviter side cannot call it. Rows in id order, before remove_friend's team_streaks (L2).
  PERFORM 1 FROM public.workouts
  WHERE status = 'scheduled' AND buddy_status = 'pending'
    AND ((user_id = v_caller AND buddy_id = p_user_id) OR (user_id = p_user_id AND buddy_id = v_caller))
  ORDER BY id
  FOR UPDATE;  -- L0
  UPDATE public.workouts
  SET buddy_status = 'declined', status = 'cancelled', closed_reason = 'declined', updated_at = now()
  WHERE status = 'scheduled' AND buddy_status = 'pending'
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

DO $$ BEGIN
  IF md5(pg_get_functiondef('public.remove_friend(uuid)'::regprocedure)) <> '86e1508f537addaefb636170b9373032'
     OR md5(pg_get_functiondef('public.block_buddy(uuid)'::regprocedure)) <> '81c6e1c210d71c774b0bee70f12dd954'
     OR md5(pg_get_functiondef('public._clamp_client_workout_writes()'::regprocedure)) <> '7a760c79203a5197f718ce88cdac5b34' THEN
    RAISE EXCEPTION 'rollback: a body does not match the one of 2026-12-30';
  END IF;
END $$;
