-- Rollback of supabase/migrations/20261217120000_join_buddy_invite.sql. Run only with the owner's go-ahead.
-- Restores accept_invite and create_invite_team from their live texts of 2026-12-17 (pg_get_functiondef, verbatim;
-- md5 before: accept_invite bfec0da4c1775986a3eedc88fa474583, create_invite_team ee4263291996c677fb29045ed0384641) with their grants
-- (live ACL: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}), and the old invites_status_check.
-- Invites accepted through join_buddy_invite stay accepted ('accepted': the old functions find them as before).
-- Those marked 'accepted_existing' become 'expired', not 'accepted': 'accepted' would make them payable by
-- _fulfil_invite_reward. Their teams and friendships stay. Apps built for join_buddy_invite stop pairing until the
-- matching older build is installed.
SET LOCAL lock_timeout = '3s';

DROP FUNCTION public.join_buddy_invite(text);
DROP FUNCTION public.preview_buddy_invite(text);
DROP FUNCTION public._invite_attempt_ok(uuid);

UPDATE public.invites SET status = 'expired' WHERE status = 'accepted_existing';
ALTER TABLE public.invites
  DROP CONSTRAINT invites_status_check,
  ADD CONSTRAINT invites_status_check
    CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'expired'::text])));

CREATE OR REPLACE FUNCTION public.accept_invite(p_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller   uuid        := auth.uid();
  v_inviter  uuid;
  v_status   text;
  v_created  timestamptz;
  v_attempts int         := 0;
  v_code     text        := upper(p_code);   -- codes are stored uppercase (create_invite uppercases)
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;

  -- Meter per caller. Prune first so the table only ever holds one window's
  -- worth of rows, which is why this needs no cron sweep. Wrapped so that a
  -- limiter failure cannot take invite redemption down with it; the RAISE
  -- lives outside the block so it is not swallowed by its own handler.
  BEGIN
    DELETE FROM invite_accept_attempts
     WHERE attempted_at < now() - interval '10 minutes';

    SELECT count(*) INTO v_attempts
      FROM invite_accept_attempts
     WHERE user_id = v_caller
       AND attempted_at >= now() - interval '10 minutes';

    IF v_attempts < 20 THEN
      INSERT INTO invite_accept_attempts (user_id) VALUES (v_caller);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_attempts := 0;   -- limiter unavailable: fail open
  END;

  IF v_attempts >= 20 THEN
    RAISE EXCEPTION 'too_many_attempts';
  END IF;

  -- Lock the row so two concurrent accepts can't both win.
  SELECT inviter_id, status, created_at
    INTO v_inviter, v_status, v_created
    FROM invites
   WHERE code = v_code
     FOR UPDATE;

  -- Everything that depends on the code itself leaves through this one door:
  -- no such code, already accepted, any non-pending status, or older than the
  -- 7-day TTL. Do not split these apart again -- the split is what let a
  -- caller confirm which codes exist.
  --
  -- It returns NULL rather than raising, and that is load-bearing: RAISE
  -- aborts the call's subtransaction, which would roll back the metering row
  -- inserted above. Since failed attempts are precisely what needs metering,
  -- raising here would leave brute-force traffic uncounted (measured: 24 calls
  -- produced 2 ledger rows). NULL commits, so the meter holds. The client is
  -- unaffected -- InviteService casts the result to String? and already maps
  -- both null and a thrown error to the same "skip pairing" path.
  IF v_inviter IS NULL
     OR v_status <> 'pending'
     OR v_created < now() - interval '7 days' THEN
    RETURN NULL;
  END IF;

  -- Checked after the validity test on purpose: a caller learns only about an
  -- invite that is both live and their own, which they already knew about.
  IF v_inviter = v_caller THEN
    RAISE EXCEPTION 'cannot_accept_own_invite';
  END IF;

  -- D43: a block either way. Same NULL exit as a dead code, so the meter holds and nothing says who blocked.
  IF EXISTS (
    SELECT 1 FROM public.chat_blocks b
    WHERE (b.blocker_id = v_caller AND b.blocked_id = v_inviter)
       OR (b.blocker_id = v_inviter AND b.blocked_id = v_caller)
  ) THEN
    RETURN NULL;
  END IF;

  UPDATE invites
  SET status = 'accepted', accepted_by = v_caller, accepted_at = now()
  WHERE code = v_code AND status = 'pending';

  RETURN v_inviter;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.accept_invite(text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.accept_invite(text) TO authenticated;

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
