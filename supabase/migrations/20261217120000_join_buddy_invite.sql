-- Invite links for people who already have the app, and one RPC for the whole invite pairing.
-- NOT APPLIED: the owner applies it (CLAUDE.md, Migrations). Rollback: dev/rollback_20261217120000.sql.
-- Test: dev/chat/join_buddy_invite_test.sql (rolled back) and dev/hygiene/suite/run.sh --with this file.
-- Live texts before: dev/chat/join_buddy_invite_live_before.sql. md5(pg_get_functiondef) read 2026-12-17:
--   accept_invite bfec0da4c1775986a3eedc88fa474583, create_invite_team ee4263291996c677fb29045ed0384641,
--   create_buddy_team 38eeb62edbc474385c6b07ec16bfb244 (unchanged), _fulfil_invite_reward 48de02bfc586b8a1fd89d2d904d5d49a
--   (unchanged), preview_checkin_coins a303ac3a61f7fa939a54b5af280a2cfb (unchanged).
--
-- preview_buddy_invite(code): who invited you, for the confirm sheet. join_buddy_invite(code): accepts the invite and
-- makes the pair in one transaction, replacing accept_invite + create_invite_team (both dropped: a failed second step
-- can no longer leave an accepted invite without a team). Answers: NULL (unknown, used, expired, own or blocked: one
-- door, so a block is never revealed), {"state":"invite"|"already_buddies"|"done", inviter fields}. Raises only
-- unauthenticated and too_many_attempts (the accept_invite meter, now shared by both functions).
--
-- Rewards (owner decision 2026-12-17): only an account created through the invite earns them. A caller whose profile
-- is already onboarded leaves the invite as 'accepted_existing', which _fulfil_invite_reward and preview_checkin_coins
-- never match (both filter status = 'accepted'); neither body changes. A caller still in onboarding leaves 'accepted'
-- and the existing rules apply.
--
-- A pending buddy request between the two is replaced by an accepted friendship. It is deleted and inserted, not
-- updated: on_friend_accepted would push the request's sender, who may be the caller. The inviter gets one
-- friend_accepted push from here in every case.
--
-- Locks: chat_pair (block_buddy, _friendship_block_guard), then create_buddy_team's pair key, so the two paths that
-- make a buddy team for a pair exclude each other; then the invites row (L5). No L0-L4 lock is taken.
-- Grants: the two RPCs authenticated only; the meter helper no client role. No table grant or policy changes.
-- The CHECK change briefly locks invites: the timeout makes it give up instead of holding up other work.
SET LOCAL lock_timeout = '3s';

ALTER TABLE public.invites
  DROP CONSTRAINT invites_status_check,
  ADD CONSTRAINT invites_status_check
    CHECK (status = ANY (ARRAY['pending'::text, 'accepted'::text, 'accepted_existing'::text, 'expired'::text]));

-- The accept_invite meter, moved as it was: 20 calls per caller per 10 minutes, pruned on use, fails open.
CREATE FUNCTION public._invite_attempt_ok(p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path = public
AS $function$
DECLARE
  v_attempts int := 0;
BEGIN
  BEGIN
    DELETE FROM invite_accept_attempts
     WHERE attempted_at < now() - interval '10 minutes';

    SELECT count(*) INTO v_attempts
      FROM invite_accept_attempts
     WHERE user_id = p_user
       AND attempted_at >= now() - interval '10 minutes';

    IF v_attempts < 20 THEN
      INSERT INTO invite_accept_attempts (user_id) VALUES (p_user);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_attempts := 0;   -- limiter unavailable: fail open
  END;
  RETURN v_attempts < 20;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public._invite_attempt_ok(uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.preview_buddy_invite(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public
AS $function$
DECLARE
  v_caller  uuid := auth.uid();
  v_inviter uuid;
  v_status  text;
  v_created timestamptz;
  v_by      uuid;
  v_buddies boolean;
  v_who     jsonb;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;
  IF NOT public._invite_attempt_ok(v_caller) THEN
    RAISE EXCEPTION 'too_many_attempts';
  END IF;

  SELECT inviter_id, status, created_at, accepted_by
    INTO v_inviter, v_status, v_created, v_by
    FROM invites
   WHERE code = upper(p_code);

  -- From here every code-dependent answer is a RETURN, never a RAISE: a RAISE would roll back the meter row.
  IF v_inviter IS NULL OR v_inviter = v_caller THEN
    RETURN NULL;
  END IF;
  IF EXISTS (
    SELECT 1 FROM chat_blocks b
    WHERE (b.blocker_id = v_caller AND b.blocked_id = v_inviter)
       OR (b.blocker_id = v_inviter AND b.blocked_id = v_caller)
  ) THEN
    RETURN NULL;
  END IF;

  -- Buddies: an accepted friendship and a shared non-Coach-Max team. Anything less is completed by a join.
  v_buddies := EXISTS (
      SELECT 1 FROM friendships f
      WHERE f.status = 'accepted'
        AND ((f.user_id = v_caller AND f.friend_id = v_inviter) OR (f.user_id = v_inviter AND f.friend_id = v_caller)))
    AND EXISTS (
      SELECT 1 FROM team_members tm1
      JOIN team_members tm2 ON tm2.team_id = tm1.team_id AND tm2.user_id = v_inviter
      JOIN buddy_teams bt ON bt.id = tm1.team_id AND bt.is_coach_max_team = false
      WHERE tm1.user_id = v_caller);

  -- A used or expired invite says nothing, unless the caller used it and the pair is complete (a re-tap).
  IF v_status <> 'pending' OR v_created < now() - interval '7 days' THEN
    IF v_by IS DISTINCT FROM v_caller OR NOT v_buddies THEN
      RETURN NULL;
    END IF;
  END IF;

  SELECT jsonb_build_object('inviter_id', p.id, 'name', p.display_name, 'avatar_id', p.avatar_id,
                            'avatar_border', p.avatar_border)
    INTO v_who
    FROM user_profiles p
   WHERE p.id = v_inviter;

  RETURN v_who || jsonb_build_object('state', CASE WHEN v_buddies THEN 'already_buddies' ELSE 'invite' END);
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.preview_buddy_invite(text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.preview_buddy_invite(text) TO authenticated;

CREATE FUNCTION public.join_buddy_invite(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public
AS $function$
DECLARE
  v_caller  uuid := auth.uid();
  v_id      uuid;
  v_inviter uuid;
  v_status  text;
  v_created timestamptz;
  v_by      uuid;
  v_pair    text;
  v_buddies boolean;
  v_team    uuid;
  v_streak  uuid;
  v_fid     uuid;
  v_fstatus text;
  v_who     jsonb;
  v_now     timestamptz := now();
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;
  IF NOT public._invite_attempt_ok(v_caller) THEN
    RAISE EXCEPTION 'too_many_attempts';
  END IF;

  -- Unlocked read, only to learn the pair. From here every code-dependent answer is a RETURN, never a RAISE: a RAISE
  -- would roll back the meter row.
  SELECT id, inviter_id INTO v_id, v_inviter FROM invites WHERE code = upper(p_code);
  IF v_inviter IS NULL OR v_inviter = v_caller THEN
    RETURN NULL;
  END IF;

  -- The pair locks before the invites row, the order block_buddy and the old create_invite_team used. chat_pair: a
  -- block of this pair runs before or after. The one-key lock is create_buddy_team's: one team per pair.
  v_pair := LEAST(v_caller, v_inviter)::text || GREATEST(v_caller, v_inviter)::text;
  PERFORM pg_advisory_xact_lock(hashtext('chat_pair'), hashtext(v_pair));
  PERFORM pg_advisory_xact_lock(hashtext(v_pair));

  SELECT status, created_at, accepted_by
    INTO v_status, v_created, v_by
    FROM invites
   WHERE id = v_id
     FOR UPDATE;  -- L5

  IF EXISTS (
    SELECT 1 FROM chat_blocks b
    WHERE (b.blocker_id = v_caller AND b.blocked_id = v_inviter)
       OR (b.blocker_id = v_inviter AND b.blocked_id = v_caller)
  ) THEN
    RETURN NULL;
  END IF;

  -- Buddies: an accepted friendship and a shared non-Coach-Max team. Anything less is completed below.
  v_buddies := EXISTS (
      SELECT 1 FROM friendships f
      WHERE f.status = 'accepted'
        AND ((f.user_id = v_caller AND f.friend_id = v_inviter) OR (f.user_id = v_inviter AND f.friend_id = v_caller)))
    AND EXISTS (
      SELECT 1 FROM team_members tm1
      JOIN team_members tm2 ON tm2.team_id = tm1.team_id AND tm2.user_id = v_inviter
      JOIN buddy_teams bt ON bt.id = tm1.team_id AND bt.is_coach_max_team = false
      WHERE tm1.user_id = v_caller);

  SELECT jsonb_build_object('inviter_id', p.id, 'name', p.display_name, 'avatar_id', p.avatar_id,
                            'avatar_border', p.avatar_border)
    INTO v_who
    FROM user_profiles p
   WHERE p.id = v_inviter;

  -- A used or expired invite says nothing, unless the caller used it and the pair is complete (a re-tap).
  IF v_status <> 'pending' OR v_created < now() - interval '7 days' THEN
    IF v_by = v_caller AND v_buddies THEN
      RETURN v_who || jsonb_build_object('state', 'already_buddies');
    END IF;
    RETURN NULL;
  END IF;

  -- Already buddies: the invite is not used up and stays pending.
  IF v_buddies THEN
    RETURN v_who || jsonb_build_object('state', 'already_buddies');
  END IF;

  -- Rewards only for an account created through the invite: an onboarded caller marks it accepted_existing.
  UPDATE invites
     SET status = CASE WHEN (SELECT onboarding_completed FROM user_profiles WHERE id = v_caller) IS TRUE
                       THEN 'accepted_existing' ELSE 'accepted' END,
         accepted_by = v_caller,
         accepted_at = v_now
   WHERE id = v_id;  -- L5

  SELECT tm1.team_id INTO v_team
    FROM team_members tm1
    JOIN team_members tm2 ON tm2.team_id = tm1.team_id AND tm2.user_id = v_inviter
    JOIN buddy_teams bt ON bt.id = tm1.team_id AND bt.is_coach_max_team = false
   WHERE tm1.user_id = v_caller
   LIMIT 1;

  IF v_team IS NULL THEN
    INSERT INTO buddy_teams (team_name, team_emoji, is_coach_max_team, max_members, created_by, created_at, updated_at)
    VALUES ('Gym Buddies', '💪', false, 2, v_inviter, v_now, v_now)
    RETURNING id INTO v_team;  -- L5

    INSERT INTO team_members (team_id, user_id, role, joined_at, created_at)
    VALUES (v_team, v_inviter, 'member', v_now, v_now),
           (v_team, v_caller, 'member', v_now, v_now);  -- L5

    INSERT INTO team_streaks (team_id, current_streak, longest_streak, is_active, created_at, updated_at)
    VALUES (v_team, 0, 0, true, v_now, v_now)
    RETURNING id INTO v_streak;  -- L5
  ELSE
    SELECT id INTO v_streak FROM team_streaks WHERE team_id = v_team AND is_active = true LIMIT 1;
  END IF;

  -- A pending request either way is replaced, not updated: on_friend_accepted pushes the request's sender, who may
  -- be the caller. An accepted row stays.
  SELECT id, status INTO v_fid, v_fstatus
    FROM friendships
   WHERE (user_id = v_caller AND friend_id = v_inviter)
      OR (user_id = v_inviter AND friend_id = v_caller);
  IF v_fstatus IS DISTINCT FROM 'accepted' THEN
    DELETE FROM friendships WHERE id = v_fid;  -- L5
    INSERT INTO friendships (user_id, friend_id, status)
    VALUES (v_inviter, v_caller, 'accepted')
    RETURNING id INTO v_fid;  -- L5
  END IF;

  -- One push to the inviter, whatever the branch. A failed push never undoes the pairing.
  BEGIN
    PERFORM public._send_push(v_inviter, 'friend_accepted', '{}'::jsonb, 'lavender', 'friends',
                              'friend_accepted', v_fid::text, 'friend_' || v_fid, false, v_caller);
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'join_buddy_invite push failed: %', SQLERRM;
  END;

  RETURN v_who || jsonb_build_object('state', 'done', 'team_id', v_team, 'streak_id', v_streak);
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.join_buddy_invite(text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.join_buddy_invite(text) TO authenticated;

-- Replaced by join_buddy_invite (owner decision 2026-12-17). Their live texts are in the rollback file.
DROP FUNCTION public.accept_invite(text);
DROP FUNCTION public.create_invite_team(uuid, uuid);
