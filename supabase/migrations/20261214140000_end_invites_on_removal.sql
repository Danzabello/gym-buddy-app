-- A removal or a block ends the pair's accepted invites. NOT APPLIED: the owner applies it (CLAUDE.md, Migrations).
-- Rollback: dev/rollback_20261214140000.sql. Test: dev/chat/repair_hole_test.sql.
-- Before: the invite stayed usable after remove_friend or block_buddy, so the person who had accepted it could call
-- create_invite_team again and rebuild the buddy and team alone, with no action from the other and no push to them.
-- After: remove_friend and block_buddy set invites.ended_at on every accepted invite between the two, and
-- create_invite_team ignores ended ones (no_accepted_invite, an existing reason). A first pairing, a retry after a
-- failed team creation, a new link and a new buddy request all still work.
-- status stays 'accepted' on purpose: _fulfil_invite_reward and preview_checkin_coins read it, so coins do not change.
-- Known leftover (owner, 2026-12-14): a link made before the removal and not yet used still works until it expires
-- (7 days), because accept_invite is unchanged.
-- The three bodies are the live ones of 2026-12-14 plus the marked lines. md5(pg_get_functiondef) before:
--   create_invite_team f3dabad92ef4eae3f6c25a37fd3ffd05, remove_friend 2726cf69e8e9b3fa9f06a6c38c0be6bb,
--   block_buddy 2127483247f6bfc08bf2befeefac31c0.
-- Grants, policies and search_path do not change. The ALTER briefly locks invites: the timeout makes it give up
-- instead of holding up check-ins, and it can then simply be run again.
SET LOCAL lock_timeout = '3s';

ALTER TABLE public.invites ADD COLUMN ended_at timestamptz;

-- Every accepted invite of a pair that shares no team ends now: pairs already removed, and anyone who accepted but
-- whose team was not made yet (they would need a new link). 0 rows on live on 2026-12-14; count again before applying.
UPDATE public.invites i SET ended_at = now()
WHERE i.status = 'accepted' AND i.accepted_by IS NOT NULL
  AND NOT EXISTS (
    SELECT 1 FROM public.team_members x JOIN public.team_members y ON y.team_id = x.team_id
    WHERE x.user_id = i.inviter_id AND y.user_id = i.accepted_by);

CREATE OR REPLACE FUNCTION public.create_invite_team(p_inviter_id uuid, p_invitee_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_team_id UUID;
  v_invite_id UUID;
  v_now TIMESTAMPTZ := NOW();
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_invitee_id THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;

  -- chat lock 2, the one block_buddy holds, before the invite row: a block of this pair runs before or after, and the
  -- two cannot deadlock on the invite row and the friendships insert trigger.
  PERFORM pg_advisory_xact_lock(hashtext('chat_pair'),
    hashtext(LEAST(p_inviter_id, p_invitee_id)::text || GREATEST(p_inviter_id, p_invitee_id)::text));

  -- An invite ended by a removal or a block never pairs the two again. The row lock makes a removal that is running
  -- now finish before this reads, or wait until this is done.
  SELECT id INTO v_invite_id
  FROM invites
  WHERE inviter_id = p_inviter_id
    AND accepted_by = p_invitee_id
    AND status = 'accepted'
    AND ended_at IS NULL
  ORDER BY accepted_at DESC NULLS LAST
  LIMIT 1
  FOR UPDATE;  -- L5

  IF v_invite_id IS NULL THEN
    RAISE EXCEPTION 'no_accepted_invite';
  END IF;

  -- D43: a block either way. One generic error, whoever blocked.
  IF EXISTS (
    SELECT 1 FROM public.chat_blocks b
    WHERE (b.blocker_id = p_inviter_id AND b.blocked_id = p_invitee_id)
       OR (b.blocker_id = p_invitee_id AND b.blocked_id = p_inviter_id)
  ) THEN
    RAISE EXCEPTION 'invite_unavailable';
  END IF;

  SELECT tm1.team_id INTO v_team_id
  FROM team_members tm1
  JOIN team_members tm2 ON tm2.team_id = tm1.team_id AND tm2.user_id = p_invitee_id
  WHERE tm1.user_id = p_inviter_id
  LIMIT 1;

  IF v_team_id IS NOT NULL THEN
    RETURN v_team_id;
  END IF;

  INSERT INTO buddy_teams (team_name, team_emoji, is_coach_max_team, max_members, created_by, created_at, updated_at)
  VALUES ('Gym Buddies', '💪', false, 2, p_inviter_id, v_now, v_now)
  RETURNING id INTO v_team_id;

  INSERT INTO team_members (team_id, user_id, role, joined_at, created_at)
  VALUES
    (v_team_id, p_inviter_id, 'member', v_now, v_now),
    (v_team_id, p_invitee_id, 'member', v_now, v_now);

  INSERT INTO team_streaks (team_id, current_streak, longest_streak, is_active, created_at, updated_at)
  VALUES (v_team_id, 0, 0, true, v_now, v_now);

  INSERT INTO friendships (user_id, friend_id, status)
  SELECT p_inviter_id, p_invitee_id, 'accepted'
  WHERE NOT EXISTS (
    SELECT 1 FROM friendships
    WHERE (user_id = p_inviter_id AND friend_id = p_invitee_id)
       OR (user_id = p_invitee_id AND friend_id = p_inviter_id)
  );

  -- The invitee's welcome bonus is paid on their first credited day by
  -- _fulfil_invite_reward, once per account (F3), no longer here.

  RETURN v_team_id;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.create_invite_team(uuid, uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.create_invite_team(uuid, uuid) TO authenticated;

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
