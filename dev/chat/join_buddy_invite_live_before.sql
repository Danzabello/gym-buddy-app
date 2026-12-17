-- Live texts read 2026-12-17 before 20261217120000_join_buddy_invite (pg_get_functiondef, proacl, constraint).
-- Reference for dev/rollback_20261217120000.sql. Not a migration; do not run as a whole.
--
-- invites_status_check: CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'expired'::text])))

-- ── _fulfil_invite_reward()  md5 48de02bfc586b8a1fd89d2d904d5d49a  acl {postgres=X/postgres,service_role=X/postgres}
CREATE OR REPLACE FUNCTION public._fulfil_invite_reward()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_invite  RECORD;
  v_days    INT;
  v_friends INT;
  v_amount  INT;
  v_bonus   BOOLEAN := false;
BEGIN
  FOR v_invite IN
    SELECT i.id, i.inviter_id, i.created_at
    FROM invites i
    WHERE i.accepted_by = NEW.user_id
      AND i.status = 'accepted'
    FOR UPDATE
  LOOP
    -- F3: the invitee's own 20-coin welcome bonus, once per account for life,
    -- paid on its first credited row after joining through an invite. The
    -- FOR UPDATE above serialises concurrent rows for the same invitee.
    IF NOT v_bonus
       AND NOT EXISTS (
         SELECT 1 FROM coin_transactions
         WHERE user_id = NEW.user_id AND transaction_type = 'invite_bonus'
       )
       AND EXISTS (
         SELECT 1 FROM auth.users u
         WHERE u.id = NEW.user_id AND u.created_at > v_invite.created_at
       ) THEN
      BEGIN
        PERFORM award_coins(NEW.user_id, 20, 'invite_bonus', 'Joined via buddy invite', v_invite.id::text);
      EXCEPTION WHEN OTHERS THEN
        -- Never block the check-in. No invite_bonus row, so the next row retries.
        RAISE WARNING 'invite_bonus failed for %: %', NEW.user_id, SQLERRM;
      END;
      v_bonus := true;
    END IF;

    IF EXISTS (
      SELECT 1 FROM coin_transactions
      WHERE transaction_type = 'invite_reward'
        AND reference_id = v_invite.id::text
    ) THEN
      CONTINUE;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM auth.users u
      WHERE u.id = NEW.user_id
        AND u.created_at > v_invite.created_at
    ) THEN
      CONTINUE;
    END IF;

    SELECT COUNT(DISTINCT check_in_date) INTO v_days
    FROM daily_team_checkins
    WHERE user_id = NEW.user_id;

    IF v_days < 2 THEN
      CONTINUE;
    END IF;

    SELECT COUNT(*) INTO v_friends
    FROM friendships
    WHERE status = 'accepted'
      AND (user_id = v_invite.inviter_id OR friend_id = v_invite.inviter_id);

    v_amount := CASE
      WHEN v_friends < 30 THEN 20
      WHEN v_friends < 60 THEN 10
      WHEN v_friends < 90 THEN 5
      ELSE 2
    END;

    BEGIN
      PERFORM award_coins(
        v_invite.inviter_id, v_amount, 'invite_reward',
        'Buddy invite paid off', v_invite.id::text
      );
    EXCEPTION WHEN OTHERS THEN
      INSERT INTO invite_reward_dead_letters (invite_id, inviter_id, amount, error_message)
      VALUES (v_invite.id, v_invite.inviter_id, v_amount, SQLERRM);
    END;
  END LOOP;

  RETURN NULL;
END;
$function$;

-- ── _send_push(uuid,text,jsonb,text,text,text,text,text,boolean,uuid)  md5 6e5231c2a61c43f3872209cadc5cc854  acl {postgres=X/postgres,service_role=X/postgres}
CREATE OR REPLACE FUNCTION public._send_push(p_user uuid, p_key text, p_vars jsonb, p_kind text, p_channel text, p_type text, p_ref text, p_tag text, p_urgent boolean DEFAULT false, p_sender uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  t record;
  s record;
  v_streak integer;
  v_vars jsonb;
  v_title text;
  v_body text;
  k text;
  v text;
  v_service_key text;
  v_has_token boolean;
BEGIN
  -- Coach Max has no phone and reads no inbox. A user with no token still gets the request, so send-notification
  -- can record the inbox row; the return value stays false for them because nothing can be delivered.
  IF p_user IS NULL OR p_user = '00000000-0000-0000-0000-000000000001'::uuid THEN
    RETURN false;
  END IF;
  v_has_token := EXISTS (SELECT 1 FROM device_tokens WHERE user_id = p_user);
  SELECT title, body INTO t FROM push_templates WHERE key = p_key ORDER BY random() LIMIT 1;
  IF NOT FOUND THEN RETURN false; END IF;

  SELECT up.display_name, up.username, up.avatar_id, up.avatar_border,
         (SELECT si.color_hex FROM user_inventory ui JOIN shop_items si ON si.id = ui.shop_item_id
          WHERE ui.user_id = up.id AND ui.equipped AND si.category = 'ring_color' LIMIT 1) AS ring_hex
  INTO s FROM user_profiles up WHERE up.id = p_sender;

  SELECT max(ts.current_streak) INTO v_streak
  FROM team_streaks ts
  JOIN team_members a ON a.team_id = ts.team_id AND a.user_id = p_user
  JOIN team_members b ON b.team_id = ts.team_id AND b.user_id = p_sender
  WHERE ts.is_active;

  v_vars := jsonb_build_object(
      'name', COALESCE(NULLIF(split_part(btrim(COALESCE(s.display_name, s.username, '')), ' ', 1), ''), 'Your buddy'),
      'streak', CASE WHEN v_streak > 0 THEN ' · Day ' || v_streak ELSE '' END)
    || COALESCE(p_vars, '{}'::jsonb);
  IF p_vars ? 'planned_at' THEN
    v_vars := v_vars || jsonb_build_object('time',
      to_char((p_vars->>'planned_at')::timestamptz AT TIME ZONE public.safe_user_tz(p_user), 'HH24:MI'));
  END IF;

  v_title := t.title;
  v_body := t.body;
  FOR k, v IN SELECT * FROM jsonb_each_text(v_vars) LOOP
    v_title := replace(v_title, '{' || k || '}', COALESCE(v, ''));
    v_body := replace(v_body, '{' || k || '}', COALESCE(v, ''));
  END LOOP;
  v_title := regexp_replace(v_title, '\{[a-z_]+\}', '', 'g');
  v_body := regexp_replace(v_body, '\{[a-z_]+\}', '', 'g');

  SELECT decrypted_secret INTO v_service_key
  FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;

  PERFORM net.http_post(
    url := 'https://jwpbunulswiihkzpjopy.supabase.co/functions/v1/send-notification',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_service_key
    ),
    body := jsonb_build_object(
      'user_id', p_user,
      'title', v_title,
      'body', v_body,
      'type', p_type,
      'reference_id', p_ref,
      'kind', p_kind,
      'color', CASE p_kind
                 WHEN 'orange' THEN '#EA580C' WHEN 'lavender' THEN '#A99BF5'
                 WHEN 'emerald' THEN '#50C878' WHEN 'amber' THEN '#FBBF24'
                 WHEN 'red' THEN '#F87171' ELSE '#B9CFC3' END,
      'channel', 'gym_buddy_' || p_channel,
      'tag', p_tag,
      'sender_id', p_sender,
      'urgent', p_urgent,
      'batch_key', p_key || '_' || COALESCE(p_ref, ''),
      'dedupe_minutes', CASE p_key WHEN 'nudge' THEN 10 WHEN 'time_to_start' THEN 120
                          ELSE CASE WHEN p_channel IN ('handshake', 'invites') THEN 1 ELSE 60 END END,
      'data', jsonb_build_object(
        'avatar_id', s.avatar_id,
        'avatar_border', s.avatar_border,
        'ring_hex', s.ring_hex,
        'sender_name', CASE WHEN p_sender IS NULL THEN NULL ELSE v_vars->>'name' END,
        'streak', COALESCE(v_streak::text, '')))
  );
  RETURN v_has_token;
END;
$function$;

-- ── accept_invite(text)  md5 bfec0da4c1775986a3eedc88fa474583  acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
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

-- ── block_buddy(uuid)  md5 81c6e1c210d71c774b0bee70f12dd954  acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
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

-- ── create_buddy_team(uuid)  md5 38eeb62edbc474385c6b07ec16bfb244  acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
CREATE OR REPLACE FUNCTION public.create_buddy_team(p_friend_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_team_id uuid;
  v_streak_id uuid;
  v_caller_name text;
  v_friend_name text;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;

  IF p_friend_id IS NULL OR p_friend_id = v_caller THEN
    RAISE EXCEPTION 'invalid_friend_id';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM friendships
    WHERE status = 'accepted'
      AND ((user_id = v_caller AND friend_id = p_friend_id)
        OR (user_id = p_friend_id AND friend_id = v_caller))
  ) THEN
    RAISE EXCEPTION 'not_friends';
  END IF;

  -- Serialise concurrent calls for the same pair (double tap, both users
  -- accepting at once) so the lookup below cannot race into two teams.
  PERFORM pg_advisory_xact_lock(hashtext(LEAST(v_caller, p_friend_id)::text || GREATEST(v_caller, p_friend_id)::text));

  -- Same shared-team lookup as create_invite_team, minus Coach Max teams.
  SELECT tm1.team_id INTO v_team_id
  FROM team_members tm1
  JOIN team_members tm2 ON tm2.team_id = tm1.team_id AND tm2.user_id = p_friend_id
  JOIN buddy_teams bt ON bt.id = tm1.team_id AND bt.is_coach_max_team = false
  WHERE tm1.user_id = v_caller
  LIMIT 1;

  IF v_team_id IS NOT NULL THEN
    SELECT id INTO v_streak_id FROM team_streaks WHERE team_id = v_team_id AND is_active = true;
    RETURN jsonb_build_object('team_id', v_team_id, 'streak_id', v_streak_id, 'created', false);
  END IF;

  SELECT display_name INTO v_caller_name FROM user_profiles WHERE id = v_caller;
  SELECT display_name INTO v_friend_name FROM user_profiles WHERE id = p_friend_id;
  IF v_caller_name IS NULL OR v_friend_name IS NULL THEN
    RAISE EXCEPTION 'missing_display_name';
  END IF;

  INSERT INTO buddy_teams (team_name, team_emoji, is_coach_max_team, max_members, created_by)
  VALUES (v_caller_name || ' & ' || v_friend_name, '💪', false, 2, v_caller)
  RETURNING id INTO v_team_id;

  INSERT INTO team_members (team_id, user_id, role)
  VALUES (v_team_id, v_caller, 'member'), (v_team_id, p_friend_id, 'member');

  INSERT INTO team_streaks (team_id, current_streak, longest_streak, is_active)
  VALUES (v_team_id, 0, 0, true)
  RETURNING id INTO v_streak_id;

  RETURN jsonb_build_object('team_id', v_team_id, 'streak_id', v_streak_id, 'created', true);
END;
$function$;

-- ── create_invite_team(uuid,uuid)  md5 ee4263291996c677fb29045ed0384641  acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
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

-- ── preview_checkin_coins()  md5 a303ac3a61f7fa939a54b5af280a2cfb  acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
CREATE OR REPLACE FUNCTION public.preview_checkin_coins()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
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

-- ── remove_friend(uuid)  md5 86e1508f537addaefb636170b9373032  acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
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

-- ── submit_checkin()  md5 acc63cafafd56afa8a0ebd7503510739  acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
CREATE OR REPLACE FUNCTION public.submit_checkin()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_coach_max_id constant uuid := '00000000-0000-0000-0000-000000000001';
  v_day date;
  v_before jsonb;
  v_mine_before integer;
  v_mine integer;
  v_xp integer := 0;
  v_coins integer := 0;
  v_r jsonb;
  c record;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;
  v_day := public._credit_day(v_uid, now());

  SELECT jsonb_object_agg(ts.id, ts.total_workouts) INTO v_before
  FROM team_streaks ts JOIN team_members tm ON tm.team_id = ts.team_id
  WHERE tm.user_id = v_uid AND ts.is_active = true;

  IF v_before IS NULL THEN
    RETURN jsonb_build_object('credited', false, 'reason', 'no_teams', 'credit_date', v_day,
                              'streak', 0, 'xp', 0, 'coins', 0, 'teams', '[]'::jsonb);
  END IF;

  SELECT count(*) INTO v_mine_before FROM daily_team_checkins
  WHERE user_id = v_uid AND check_in_date = v_day;

  -- Copy each member's real check-in for their own local today onto every
  -- shared active team that lacks it. Nobody gets a first check-in here (that
  -- stays behind finish_checkin_session), Coach Max is never copied, a copy
  -- keeps its source's earliest check_in_time, and copies pay nothing.
  FOR c IN
    SELECT ts.id AS streak_id, m.user_id, src.t
    FROM team_streaks ts
    JOIN team_members me ON me.team_id = ts.team_id AND me.user_id = v_uid
    JOIN team_members m ON m.team_id = ts.team_id AND m.user_id <> v_coach_max_id
    CROSS JOIN LATERAL (SELECT public._credit_day(m.user_id, now()) AS day) d
    CROSS JOIN LATERAL (
      SELECT min(x.check_in_time) AS t FROM daily_team_checkins x
      WHERE x.user_id = m.user_id AND x.check_in_date = d.day
    ) src
    WHERE ts.is_active = true
      AND src.t IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM daily_team_checkins y
        WHERE y.team_streak_id = ts.id AND y.user_id = m.user_id AND y.check_in_date = d.day
      )
    ORDER BY ts.id, m.user_id
  LOOP
    -- A copy is not a new check-in: notify_buddy_checkin sends no push for it.
    PERFORM set_config('app.checkin_copy', '1', true);
    v_r := public._credit_checkin(c.user_id, now(), false, c.t, c.streak_id);
    PERFORM set_config('app.checkin_copy', '', true);
    IF c.user_id = v_uid THEN
      v_xp := v_xp + (v_r->>'xp')::integer;
      v_coins := v_coins + (v_r->>'coins')::integer;
    END IF;
  END LOOP;

  SELECT count(*) INTO v_mine FROM daily_team_checkins
  WHERE user_id = v_uid AND check_in_date = v_day;

  RETURN (
    SELECT jsonb_build_object(
      'credited', v_mine > v_mine_before,
      'reason', CASE WHEN v_mine > v_mine_before THEN 'credited'
                     WHEN v_mine_before > 0 THEN 'already_checked_in'
                     ELSE 'not_checked_in_today' END,
      'credit_date', v_day,
      'streak', COALESCE(max(ts.current_streak), 0),
      'xp', v_xp,
      'coins', v_coins,
      'teams', COALESCE(jsonb_agg(jsonb_build_object(
                 'streak_id', ts.id, 'team_id', ts.team_id,
                 'updated', ts.total_workouts IS DISTINCT FROM (v_before->>ts.id::text)::integer,
                 'new_streak', ts.current_streak) ORDER BY ts.id), '[]'::jsonb))
    FROM team_streaks ts JOIN team_members tm ON tm.team_id = ts.team_id
    WHERE tm.user_id = v_uid AND ts.is_active = true);
END;
$function$;
