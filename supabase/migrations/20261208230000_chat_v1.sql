-- P7 phase 4: buddy chat v1. Built from dev/audits/prepared/20261114100000_chat_24h.sql (design: dev/chat/design.md).
-- Rollback: dev/rollback_20261208230000.sql.
-- Changes against the prepared file:
--   - Read state (D29/D30/D32): chat_reads + mark_read; get_chat_messages also returns conversation_id and
--     buddy_last_read_at.
--   - Mute (D42): chat_mutes + set_chat_mute / clear_chat_mute. Push only; the push sender reads it later.
--   - Block = remove (D40): block_buddy writes the block and calls remove_friend in one transaction; unblock_user
--     deletes the block only. set_chat_block (chat-only block) is not created.
--   - D43: a block either way refuses a buddy request (trigger on friendships), an invite accept (accept_invite) and
--     a team invite (create_invite_team). These two are replaced with their live bodies (2026-12-08) plus the check
--     and nothing else: they keep search_path = public (create_invite_team is a credit-path function, pinned by G0.1).
--   - DB-8: no postgres_changes. Each conversation is the private broadcast topic chat:<friendship id>, joinable only
--     by its two accepted parties. send_chat_message and mark_read broadcast on it. Broadcasts are stored in
--     realtime.messages for about 3 days, so a message broadcast carries its id and never its text.
--   - Every new function: SET search_path = '' and schema-qualified names.
-- Chat awards nothing and takes no credit-path lock (CLAUDE.md, Lock order). Chat locks, always in this order:
--   chat lock 1: per-user advisory ('chat_send' for a sender, 'chat_blocker' for block_buddy),
--   chat lock 2: pair advisory ('chat_pair'), chat lock 3: the two user_profiles rows FOR KEY SHARE in id order,
--   chat lock 4: the friendships row FOR KEY SHARE. block_buddy, under lock 2, then locks the pair's open workout
--   invites (L0, id order) and runs remove_friend (unchanged; team_streaks, L2): ascending credit-lock order.
-- Grants named for the go-ahead: authenticated gets SELECT on chat_messages, chat_blocks, chat_reads and chat_mutes
-- and nothing on chat_reports; anon gets nothing; authenticated gets EXECUTE on the eight new client functions and
-- keeps it on the two replaced ones. Also new: one SELECT policy on realtime.messages and one trigger on friendships.

-- ── Tables ──────────────────────────────────────────────────────────────────────────────────────────────────────────

CREATE TABLE public.chat_blocks (
  blocker_id uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  blocked_id uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker_id, blocked_id),
  CONSTRAINT chat_blocks_not_self CHECK (blocker_id <> blocked_id)
);
CREATE INDEX chat_blocks_blocked_idx ON public.chat_blocks (blocked_id);

ALTER TABLE public.chat_blocks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_blocks FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat_blocks TO authenticated;
CREATE POLICY "Users read their own chat blocks" ON public.chat_blocks
  FOR SELECT TO authenticated
  USING (blocker_id = (SELECT auth.uid()));

-- A conversation is the friendships row. Removing the buddy (also by block_buddy) deletes it, which clears
-- friendship_id: the rows are hidden from both people at once and stay stored until their 24 hours are up, so the
-- receiver can still report them. Deleting either account deletes the rows outright.
CREATE TABLE public.chat_messages (
  id            uuid PRIMARY KEY,                -- created by the client, so a retry stores nothing twice
  friendship_id uuid REFERENCES public.friendships(id) ON DELETE SET NULL,
  sender_id     uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  recipient_id  uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  body          text NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT chat_messages_body_length CHECK (char_length(body) BETWEEN 1 AND 500),
  CONSTRAINT chat_messages_body_not_blank CHECK (body ~ '\S'),
  CONSTRAINT chat_messages_parties_differ CHECK (sender_id <> recipient_id)
);
CREATE INDEX chat_messages_friendship_idx ON public.chat_messages (friendship_id);
CREATE INDEX chat_messages_sender_time_idx ON public.chat_messages (sender_id, created_at);
CREATE INDEX chat_messages_recipient_idx ON public.chat_messages (recipient_id);
CREATE INDEX chat_messages_created_idx ON public.chat_messages (created_at);

-- For every writer: a new row's sender and recipient must be the two parties of an accepted friendship, and
-- afterwards the three columns never change, except that friendship_id may be cleared (buddy removal).
CREATE FUNCTION public._chat_message_guard()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.sender_id IS DISTINCT FROM OLD.sender_id OR NEW.recipient_id IS DISTINCT FROM OLD.recipient_id
       OR (NEW.friendship_id IS DISTINCT FROM OLD.friendship_id AND NEW.friendship_id IS NOT NULL) THEN
      RAISE EXCEPTION 'chat_message_parties_immutable';
    END IF;
    RETURN NEW;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.friendships f
    WHERE f.id = NEW.friendship_id
      AND f.status = 'accepted'
      AND ((f.user_id = NEW.sender_id AND f.friend_id = NEW.recipient_id)
        OR (f.user_id = NEW.recipient_id AND f.friend_id = NEW.sender_id))
  ) THEN
    RAISE EXCEPTION 'chat_message_parties_mismatch';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public._chat_message_guard() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER chat_message_guard
  BEFORE INSERT OR UPDATE OF friendship_id, sender_id, recipient_id ON public.chat_messages
  FOR EACH ROW EXECUTE FUNCTION public._chat_message_guard();

ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_messages FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat_messages TO authenticated;
-- The one read rule: a party, still buddies, under 24 hours old. A block removes the buddy (D40), so a blocked pair
-- has no friendship and fails the second line.
CREATE POLICY "Parties read unexpired chat messages" ON public.chat_messages
  FOR SELECT TO authenticated
  USING (
    created_at > now() - interval '24 hours'
    AND friendship_id IS NOT NULL
    AND (SELECT auth.uid()) IN (sender_id, recipient_id)
  );

-- Read state (D29/D30/D32): when each party last read the conversation. Gone with the friendship.
CREATE TABLE public.chat_reads (
  friendship_id uuid NOT NULL REFERENCES public.friendships(id) ON DELETE CASCADE,
  user_id       uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  last_read_at  timestamptz NOT NULL,
  PRIMARY KEY (friendship_id, user_id)
);
CREATE INDEX chat_reads_user_idx ON public.chat_reads (user_id);

ALTER TABLE public.chat_reads ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_reads FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat_reads TO authenticated;
-- Both parties read both rows (ticks need the other's time). Only mark_read writes.
CREATE POLICY "Parties read their conversation read state" ON public.chat_reads
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.friendships f
    WHERE f.id = chat_reads.friendship_id
      AND f.status = 'accepted'
      AND (SELECT auth.uid()) IN (f.user_id, f.friend_id)));

-- Mute per buddy (D42). muted_until NULL means until turned off. Silences push only.
CREATE TABLE public.chat_mutes (
  user_id     uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  buddy_id    uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  muted_until timestamptz,
  PRIMARY KEY (user_id, buddy_id),
  CONSTRAINT chat_mutes_not_self CHECK (user_id <> buddy_id)
);
CREATE INDEX chat_mutes_buddy_idx ON public.chat_mutes (buddy_id);

ALTER TABLE public.chat_mutes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_mutes FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat_mutes TO authenticated;
-- Own rows only. Writes go through set_chat_mute / clear_chat_mute, so a mute is only ever set on a buddy.
CREATE POLICY "Users read their own chat mutes" ON public.chat_mutes
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

CREATE TABLE public.chat_reports (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id      uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  reported_user_id uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  message_id       uuid NOT NULL,              -- no foreign key: the message will be gone, the snapshot is the record
  reason           text NOT NULL,
  note             text,
  snapshot         jsonb NOT NULL,
  status           text NOT NULL DEFAULT 'open',
  resolved_at      timestamptz,
  resolution_note  text,
  created_at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chat_reports_reason CHECK (reason IN ('harassment', 'spam', 'sexual', 'hate', 'threat', 'other')),
  CONSTRAINT chat_reports_note_length CHECK (char_length(note) <= 500),
  CONSTRAINT chat_reports_status CHECK (status IN ('open', 'actioned', 'dismissed')),
  CONSTRAINT chat_reports_once UNIQUE (reporter_id, message_id)
);
CREATE INDEX chat_reports_reported_user_idx ON public.chat_reports (reported_user_id);

-- No policy and no grant: only report_chat_message writes it, and the owner reads it in the dashboard.
ALTER TABLE public.chat_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_reports FROM PUBLIC, anon, authenticated;

-- ── Send ────────────────────────────────────────────────────────────────────────────────────────────────────────────

INSERT INTO public.push_templates (key, variant, title, body)
VALUES ('chat_message', 1, '{name}', 'sent you a message. It disappears after 24 hours.');

-- The only way to write a message. Expected refusals come back as {ok:false, reason}, not as an exception.
CREATE FUNCTION public.send_chat_message(p_id uuid, p_recipient_id uuid, p_body text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller     uuid := auth.uid();
  v_body       text := btrim(coalesce(p_body, ''), E' \t\n\r');
  v_msg        public.chat_messages%ROWTYPE;
  v_friendship uuid;
  v_now        timestamptz;
  v_minute     int;
  v_hour       int;
  v_free_at    timestamptz;
  v_nick       text;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;
  IF p_id IS NULL OR p_recipient_id IS NULL OR p_recipient_id = v_caller THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_buddies', 'server_now', clock_timestamp());
  END IF;
  IF v_body = '' OR v_body !~ '\S' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'empty', 'server_now', clock_timestamp());
  END IF;
  IF char_length(v_body) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'too_long', 'server_now', clock_timestamp());
  END IF;

  -- chat lock 1: one sender's sends run one at a time, so the retry check and the rate limit are exact.
  PERFORM pg_advisory_xact_lock(hashtext('chat_send'), hashtext(v_caller::text));

  -- A retry of a message that is already stored returns it and counts for nothing.
  SELECT * INTO v_msg FROM public.chat_messages WHERE id = p_id;
  IF FOUND THEN
    IF v_msg.sender_id = v_caller AND v_msg.recipient_id = p_recipient_id AND v_msg.friendship_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'not_buddies', 'server_now', clock_timestamp());
    END IF;
    -- Only the author's own, unexpired message is ever returned; anything else says nothing about the row.
    IF v_msg.sender_id = v_caller AND v_msg.recipient_id = p_recipient_id
       AND v_msg.created_at > now() - interval '24 hours' THEN
      RETURN jsonb_build_object('ok', true, 'duplicate', true, 'server_now', clock_timestamp(),
        'message', jsonb_build_object('id', v_msg.id, 'sender_id', v_msg.sender_id, 'recipient_id', v_msg.recipient_id,
                                      'body', v_msg.body, 'created_at', v_msg.created_at,
                                      'expires_at', v_msg.created_at + interval '24 hours'));
    END IF;
    RETURN jsonb_build_object('ok', false, 'reason', 'id_taken', 'server_now', clock_timestamp());
  END IF;

  -- chat lock 2: block_buddy takes the same lock, so a send and a block for one pair never interleave.
  PERFORM pg_advisory_xact_lock(hashtext('chat_pair'),
    hashtext(LEAST(v_caller, p_recipient_id)::text || GREATEST(v_caller, p_recipient_id)::text));

  -- chat lock 3: both profile rows, in id order, before the friendship row. An account deletion locks the profile
  -- first and the friendship second (its cascade), so taking them in the same order here cannot deadlock with it.
  -- A profile that is gone means there is nobody to send to.
  IF (SELECT count(*) FROM (SELECT p.id FROM public.user_profiles p WHERE p.id IN (v_caller, p_recipient_id)
                            ORDER BY p.id FOR KEY SHARE) locked) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_buddies', 'server_now', clock_timestamp());
  END IF;

  -- chat lock 4: a buddy removal that starts now waits for this send, then clears the new row's friendship too.
  -- Lowest id first, the same pick as get_chat_messages, if both directions ever hold an accepted row.
  SELECT f.id INTO v_friendship
  FROM public.friendships f
  WHERE f.status = 'accepted'
    AND ((f.user_id = v_caller AND f.friend_id = p_recipient_id)
      OR (f.user_id = p_recipient_id AND f.friend_id = v_caller))
  ORDER BY f.id
  LIMIT 1
  FOR KEY SHARE;
  IF v_friendship IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_buddies', 'server_now', clock_timestamp());
  END IF;

  -- Bots neither send nor receive. Same answer as not buddies, so is_bot is not readable through this function.
  IF EXISTS (SELECT 1 FROM public.user_profiles WHERE id IN (v_caller, p_recipient_id) AND is_bot) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_buddies', 'server_now', clock_timestamp());
  END IF;

  -- block_buddy removes the friendship, so this only fires if a block and a friendship ever coexist (a request that
  -- raced the block). Kept as the second gate (D40, D47).
  IF EXISTS (
    SELECT 1 FROM public.chat_blocks
    WHERE (blocker_id = v_caller AND blocked_id = p_recipient_id)
       OR (blocker_id = p_recipient_id AND blocked_id = v_caller)
  ) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'blocked', 'server_now', clock_timestamp());
  END IF;

  -- Rate limit per sender over all conversations: 20 a minute, 200 an hour. The stored messages are the meter.
  v_now := clock_timestamp();
  SELECT count(*) FILTER (WHERE created_at > v_now - interval '1 minute'),
         count(*),
         GREATEST(
           CASE WHEN count(*) FILTER (WHERE created_at > v_now - interval '1 minute') >= 20
                THEN min(created_at) FILTER (WHERE created_at > v_now - interval '1 minute') + interval '1 minute' END,
           CASE WHEN count(*) >= 200 THEN min(created_at) + interval '1 hour' END)
    INTO v_minute, v_hour, v_free_at
    FROM public.chat_messages
   WHERE sender_id = v_caller AND created_at > v_now - interval '1 hour';
  IF v_minute >= 20 OR v_hour >= 200 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'rate_limited', 'server_now', clock_timestamp(),
      'retry_after_seconds', GREATEST(1, ceil(extract(epoch FROM v_free_at - v_now))::int));
  END IF;

  -- clock_timestamp under the pair lock: times in one conversation rise in the order the sends were accepted.
  INSERT INTO public.chat_messages (id, friendship_id, sender_id, recipient_id, body, created_at)
  VALUES (p_id, v_friendship, v_caller, p_recipient_id, v_body, clock_timestamp())
  ON CONFLICT (id) DO NOTHING
  RETURNING * INTO v_msg;
  IF NOT FOUND THEN   -- another sender stored this id a moment ago
    RETURN jsonb_build_object('ok', false, 'reason', 'id_taken', 'server_now', clock_timestamp());
  END IF;

  -- DB-8: tell the conversation's private topic. No text: realtime.messages keeps payloads for about 3 days, past
  -- the 24-hour promise. The client reads the row under the SELECT policy. realtime.send never raises.
  PERFORM realtime.send(
    jsonb_build_object('message_id', v_msg.id, 'sender_id', v_msg.sender_id, 'created_at', v_msg.created_at),
    'message', 'chat:' || v_friendship::text, true);

  -- Generic push: the name and nothing of the text. At most one per buddy per 5 minutes (the window is in the
  -- reference, which is the dedupe key). A push failure never fails the send.
  BEGIN
    SELECT left(btrim(nickname), 40) INTO v_nick
    FROM public.friend_nicknames WHERE user_id = p_recipient_id AND friend_id = v_caller;
    PERFORM public._send_push(
      p_recipient_id, 'chat_message',
      CASE WHEN coalesce(v_nick, '') <> '' THEN jsonb_build_object('name', v_nick) ELSE '{}'::jsonb END,
      'lavender', 'friends', 'chat_message',
      v_caller::text || ':' || floor(extract(epoch FROM v_msg.created_at) / 300)::bigint::text,
      'chat_' || v_caller::text, false, v_caller);
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'chat push failed: %', SQLERRM;   -- to the database log; never the message text
  END;

  RETURN jsonb_build_object('ok', true, 'duplicate', false, 'server_now', clock_timestamp(),
    'message', jsonb_build_object('id', v_msg.id, 'sender_id', v_msg.sender_id, 'recipient_id', v_msg.recipient_id,
                                  'body', v_msg.body, 'created_at', v_msg.created_at,
                                  'expires_at', v_msg.created_at + interval '24 hours'));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.send_chat_message(uuid, uuid, text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.send_chat_message(uuid, uuid, text) TO authenticated;

-- ── Read ────────────────────────────────────────────────────────────────────────────────────────────────────────────

-- SECURITY INVOKER: it reads under the caller's own rights, so the tables' SELECT policies decide what comes back.
-- The newest 300 unexpired messages with this buddy, oldest first, the server's clock, whether the two are still
-- buddies, the conversation id (the realtime topic is chat:<conversation_id>, and mark_read takes it), when the buddy
-- last read it, and whether the caller has blocked this person.
CREATE FUNCTION public.get_chat_messages(p_buddy_id uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH conv AS (
    SELECT f.id FROM public.friendships f
    WHERE f.status = 'accepted'
      AND ((f.user_id = (SELECT auth.uid()) AND f.friend_id = p_buddy_id)
        OR (f.user_id = p_buddy_id AND f.friend_id = (SELECT auth.uid())))
    ORDER BY f.id
    LIMIT 1
  )
  SELECT jsonb_build_object(
    'server_now', now(),
    'is_buddy', EXISTS (SELECT 1 FROM conv),
    'conversation_id', (SELECT id FROM conv),
    'buddy_last_read_at', (
      SELECT r.last_read_at FROM public.chat_reads r
      WHERE r.friendship_id = (SELECT id FROM conv) AND r.user_id = p_buddy_id),
    'blocked_by_me', EXISTS (
      SELECT 1 FROM public.chat_blocks b WHERE b.blocker_id = (SELECT auth.uid()) AND b.blocked_id = p_buddy_id),
    'messages', coalesce((
      SELECT jsonb_agg(to_jsonb(m) ORDER BY m.created_at, m.id)
      FROM (
        SELECT c.id, c.sender_id, c.recipient_id, c.body, c.created_at,
               c.created_at + interval '24 hours' AS expires_at
        FROM public.chat_messages c
        WHERE c.created_at > now() - interval '24 hours'
          AND ((c.sender_id = (SELECT auth.uid()) AND c.recipient_id = p_buddy_id)
            OR (c.sender_id = p_buddy_id AND c.recipient_id = (SELECT auth.uid())))
        ORDER BY c.created_at DESC, c.id DESC
        LIMIT 300
      ) m), '[]'::jsonb));
$$;
REVOKE EXECUTE ON FUNCTION public.get_chat_messages(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.get_chat_messages(uuid) TO authenticated;

-- D29/D30/D32: the caller has read the conversation up to now. Never moves back. The other party hears it on the
-- conversation's private topic. Returns the stored time.
CREATE FUNCTION public.mark_read(p_conversation_id uuid)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller uuid := auth.uid();
  v_at     timestamptz;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.friendships f
    WHERE f.id = p_conversation_id AND f.status = 'accepted' AND v_caller IN (f.user_id, f.friend_id)
  ) THEN
    RAISE EXCEPTION 'not_a_member';
  END IF;

  -- Nothing new since the last read: no write and no broadcast, so repeat calls cost nothing. Writes (and the
  -- realtime.messages rows they make) are bounded by the messages received, which the sender's rate limit caps.
  SELECT r.last_read_at INTO v_at FROM public.chat_reads r
  WHERE r.friendship_id = p_conversation_id AND r.user_id = v_caller;
  IF v_at IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.chat_messages m
    WHERE m.friendship_id = p_conversation_id AND m.recipient_id = v_caller AND m.created_at > v_at
  ) THEN
    RETURN v_at;
  END IF;

  INSERT INTO public.chat_reads AS r (friendship_id, user_id, last_read_at)
  VALUES (p_conversation_id, v_caller, clock_timestamp())
  ON CONFLICT (friendship_id, user_id)
    DO UPDATE SET last_read_at = GREATEST(r.last_read_at, EXCLUDED.last_read_at)
  RETURNING r.last_read_at INTO v_at;

  PERFORM realtime.send(jsonb_build_object('user_id', v_caller, 'last_read_at', v_at),
                        'read', 'chat:' || p_conversation_id::text, true);
  RETURN v_at;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.mark_read(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.mark_read(uuid) TO authenticated;

-- ── Mute (D42) ──────────────────────────────────────────────────────────────────────────────────────────────────────

-- p_until NULL: until turned off. Otherwise a time in the future (the app offers 8 hours and 1 week).
CREATE FUNCTION public.set_chat_mute(p_buddy_id uuid, p_until timestamptz)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller uuid := auth.uid();
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;
  IF p_until IS NOT NULL AND p_until <= now() THEN
    RAISE EXCEPTION 'invalid_until';
  END IF;
  IF p_buddy_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.friendships f
    WHERE f.status = 'accepted'
      AND ((f.user_id = v_caller AND f.friend_id = p_buddy_id)
        OR (f.user_id = p_buddy_id AND f.friend_id = v_caller))
  ) THEN
    RAISE EXCEPTION 'not_buddies';
  END IF;

  INSERT INTO public.chat_mutes (user_id, buddy_id, muted_until)
  VALUES (v_caller, p_buddy_id, p_until)
  ON CONFLICT (user_id, buddy_id) DO UPDATE SET muted_until = EXCLUDED.muted_until;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_chat_mute(uuid, timestamptz) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.set_chat_mute(uuid, timestamptz) TO authenticated;

-- Removes the caller's own mute row. No buddy check: clearing your own row is always safe, also for a former buddy.
CREATE FUNCTION public.clear_chat_mute(p_buddy_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;
  DELETE FROM public.chat_mutes WHERE user_id = auth.uid() AND buddy_id = p_buddy_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.clear_chat_mute(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.clear_chat_mute(uuid) TO authenticated;

-- ── Block (D40, D43) ────────────────────────────────────────────────────────────────────────────────────────────────

-- One transaction: write the block (idempotent), decline open workout invites between the two, then remove the
-- buddy through remove_friend, which ends the shared
-- streak the way a normal removal does (team check-ins, streak, members and team deleted, then the friendship).
-- Also works on someone who is no longer a buddy (a repeat block), so the block always lands.
CREATE FUNCTION public.block_buddy(p_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
  END IF;
  RETURN true;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.block_buddy(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.block_buddy(uuid) TO authenticated;

-- Deletes the caller's block only. The buddy and the streak do not come back; the two can start fresh (D40).
CREATE FUNCTION public.unblock_user(p_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;
  DELETE FROM public.chat_blocks WHERE blocker_id = auth.uid() AND blocked_id = p_user_id;
  RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.unblock_user(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.unblock_user(uuid) TO authenticated;

-- D43, buddy requests: there is no request function (the client inserts a pending row), so this trigger refuses any
-- friendships insert, and any accept, while a block exists either way. SECURITY DEFINER: the chat_blocks policy shows
-- only the blocker's own rows, so a check as the requester would miss the other person's block. One generic error,
-- whoever blocked. Fires for every writer, so create_invite_team's friendship insert is covered too.
CREATE FUNCTION public._friendship_block_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- chat lock 2, the one block_buddy holds, on INSERT only: a new request racing a block waits for it and then sees
  -- it, or commits first and is then removed by it. Not on UPDATE: an accept already holds the row lock here, and
  -- block_buddy's DELETE of that row (under chat lock 2) would wait for it, a deadlock. The row lock orders the two.
  IF TG_OP = 'INSERT' THEN
    PERFORM pg_advisory_xact_lock(hashtext('chat_pair'),
      hashtext(LEAST(NEW.user_id, NEW.friend_id)::text || GREATEST(NEW.user_id, NEW.friend_id)::text));
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.chat_blocks b
    WHERE (b.blocker_id = NEW.user_id AND b.blocked_id = NEW.friend_id)
       OR (b.blocker_id = NEW.friend_id AND b.blocked_id = NEW.user_id)
  ) THEN
    RAISE EXCEPTION 'invite_unavailable';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public._friendship_block_guard() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER friendship_block_guard
  BEFORE INSERT OR UPDATE OF status ON public.friendships
  FOR EACH ROW EXECUTE FUNCTION public._friendship_block_guard();

-- D43, invite link accept. Live body of 2026-12-08 (pg_get_functiondef) plus the block check before the UPDATE;
-- nothing else changes, search_path stays public. The block case leaves through the NULL exit, not a RAISE: a RAISE
-- would roll back the meter row (see the comment at that exit), and NULL is the same answer a dead code gives, so it
-- says nothing about who blocked. The invite stays pending.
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

-- D43, team invite. Live body of 2026-12-08 (pg_get_functiondef) plus the block check; nothing else changes. It sits
-- after the accepted-invite lookup, so a caller cannot probe arbitrary users for a block. search_path stays public:
-- this is a credit-path function and suite check G0.1 pins search_path=public on it.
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

  SELECT id INTO v_invite_id
  FROM invites
  WHERE inviter_id = p_inviter_id
    AND accepted_by = p_invitee_id
    AND status = 'accepted'
  ORDER BY accepted_at DESC NULLS LAST
  LIMIT 1;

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

-- ── Report ──────────────────────────────────────────────────────────────────────────────────────────────────────────

-- The receiver of a message reports it. The server copies the message, the 5 messages before it and the 2 after
-- it (same two people) into the report in the same statement, so the evidence cannot be forged and outlives the message.
CREATE FUNCTION public.report_chat_message(p_message_id uuid, p_reason text, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller uuid := auth.uid();
  v_note   text := nullif(btrim(coalesce(p_note, '')), '');
  v_msg    public.chat_messages%ROWTYPE;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated';
  END IF;
  IF p_reason IS NULL OR p_reason NOT IN ('harassment', 'spam', 'sexual', 'hate', 'threat', 'other') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_reason');
  END IF;
  IF char_length(v_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'note_too_long');
  END IF;

  -- One reporter's reports run one at a time, so the daily count is exact.
  PERFORM pg_advisory_xact_lock(hashtext('chat_report'), hashtext(v_caller::text));

  IF EXISTS (SELECT 1 FROM public.chat_reports WHERE reporter_id = v_caller AND message_id = p_message_id) THEN
    RETURN jsonb_build_object('ok', true, 'duplicate', true);
  END IF;

  -- Read as the definer: a message stays reportable for as long as it is stored, also when it has just passed
  -- 24 hours, and after the buddy was removed or blocked (both clear the friendship and hide the rows).
  SELECT * INTO v_msg FROM public.chat_messages WHERE id = p_message_id AND recipient_id = v_caller;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'message_not_found');
  END IF;

  -- 20 reports a day in all, 5 a day about one person.
  IF (SELECT count(*) >= 20 OR count(*) FILTER (WHERE reported_user_id = v_msg.sender_id) >= 5
      FROM public.chat_reports
      WHERE reporter_id = v_caller AND created_at > now() - interval '24 hours') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'rate_limited');
  END IF;

  -- The sender's account can be deleted in this instant; then there is nothing left to report.
  BEGIN
    INSERT INTO public.chat_reports (reporter_id, reported_user_id, message_id, reason, note, snapshot)
    VALUES (v_caller, v_msg.sender_id, v_msg.id, p_reason, v_note, jsonb_build_object(
      'taken_at', clock_timestamp(),
      'reported', jsonb_build_object('id', v_msg.id, 'sender_id', v_msg.sender_id, 'recipient_id', v_msg.recipient_id,
                                     'body', v_msg.body, 'created_at', v_msg.created_at),
      'context', coalesce((
        SELECT jsonb_agg(to_jsonb(c) ORDER BY c.created_at, c.id)
        FROM (
          (SELECT m.id, m.sender_id, m.recipient_id, m.body, m.created_at
           FROM public.chat_messages m
           WHERE ((m.sender_id = v_msg.sender_id AND m.recipient_id = v_caller)
               OR (m.sender_id = v_caller AND m.recipient_id = v_msg.sender_id))
             AND (m.created_at, m.id) < (v_msg.created_at, v_msg.id)
           ORDER BY m.created_at DESC, m.id DESC LIMIT 5)
          UNION ALL
          (SELECT m.id, m.sender_id, m.recipient_id, m.body, m.created_at
           FROM public.chat_messages m
           WHERE ((m.sender_id = v_msg.sender_id AND m.recipient_id = v_caller)
               OR (m.sender_id = v_caller AND m.recipient_id = v_msg.sender_id))
             AND (m.created_at, m.id) > (v_msg.created_at, v_msg.id)
           ORDER BY m.created_at, m.id LIMIT 2)
        ) c), '[]'::jsonb),
      'reporter', (SELECT jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name)
                   FROM public.user_profiles p WHERE p.id = v_caller),
      'reported_user', (SELECT jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name)
                        FROM public.user_profiles p WHERE p.id = v_msg.sender_id)));
  EXCEPTION WHEN foreign_key_violation THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'message_not_found');
  END;

  RETURN jsonb_build_object('ok', true, 'duplicate', false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.report_chat_message(uuid, text, text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.report_chat_message(uuid, text, text) TO authenticated;

-- ── Jobs ────────────────────────────────────────────────────────────────────────────────────────────────────────────

-- Deletes the rows. Reads never depend on it: the SELECT policy already hides anything past 24 hours.
-- SKIP LOCKED: a row another transaction holds (a buddy removal in progress) waits for the next run.
SELECT cron.schedule('purge-chat-messages', '*/10 * * * *',
  $$DELETE FROM public.chat_messages WHERE id IN (SELECT id FROM public.chat_messages WHERE created_at < now() - interval '24 hours' FOR UPDATE SKIP LOCKED)$$);
SELECT cron.schedule('purge-chat-reports', '31 3 * * *',
  $$DELETE FROM public.chat_reports WHERE created_at < now() - interval '30 days'$$);

-- ── Realtime (DB-8) ─────────────────────────────────────────────────────────────────────────────────────────────────

-- One private broadcast topic per conversation: chat:<friendship id>. Only the two parties of an accepted friendship
-- can join, read-only (no INSERT policy, so only the database broadcasts). Broadcast only, no presence. The topic is
-- compared as text, never cast, so other topics (workouts, dashboard_checkins) cannot make this policy throw.
-- chat_messages is not added to the supabase_realtime publication: no postgres_changes for chat.
CREATE POLICY "chat parties join their conversation topic"
  ON realtime.messages
  FOR SELECT
  TO authenticated
  USING (
    realtime.messages.extension = 'broadcast'
    AND realtime.messages.topic = (SELECT realtime.topic())
    AND EXISTS (
      SELECT 1 FROM public.friendships f
      WHERE 'chat:' || f.id::text = (SELECT realtime.topic())
        AND f.status = 'accepted'
        AND (SELECT auth.uid()) IN (f.user_id, f.friend_id))
  );
