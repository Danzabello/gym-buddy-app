-- Mute silences the chat push. NOT APPLIED: the owner applies it (CLAUDE.md, Migrations).
-- Rollback: dev/rollback_20261214130000.sql. Test: dev/chat/chat_mute_push_test.sql.
-- Before: set_chat_mute stored the mute (chat_mutes) but send_chat_message pushed for every message.
-- After: no push when the RECIPIENT has an active mute on the SENDER: muted_until NULL (until turned off) or later than
-- the message's stored time. send-notification writes the Notifications page row, so a muted message leaves no row there
-- either (owner, 2026-12-14). The message is still stored, broadcast and shown in the thread, and the sender gets the
-- same answer, so a mute cannot be seen from the other side.
-- The body is live's of 2026-12-14 (md5 of prosrc 8c7993ee862885de065b8cb1d25398a0) plus the IF around _send_push. No
-- other line changes. The lookup is on the chat_mutes primary key, takes no lock, and sits inside the block that keeps
-- a push failure from failing the send. _send_push and every other push are untouched.

CREATE OR REPLACE FUNCTION public.send_chat_message(p_id uuid, p_recipient_id uuid, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    -- Mute (D42): a recipient who muted this sender gets no push, and so no notification_inbox row either.
    IF NOT EXISTS (
      SELECT 1 FROM public.chat_mutes m
      WHERE m.user_id = p_recipient_id AND m.buddy_id = v_caller
        AND (m.muted_until IS NULL OR m.muted_until > v_msg.created_at)
    ) THEN
      PERFORM public._send_push(
        p_recipient_id, 'chat_message',
        CASE WHEN coalesce(v_nick, '') <> '' THEN jsonb_build_object('name', v_nick) ELSE '{}'::jsonb END,
        'lavender', 'friends', 'chat_message',
        v_caller::text || ':' || floor(extract(epoch FROM v_msg.created_at) / 300)::bigint::text,
        'chat_' || v_caller::text, false, v_caller);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'chat push failed: %', SQLERRM;   -- to the database log; never the message text
  END;

  RETURN jsonb_build_object('ok', true, 'duplicate', false, 'server_now', clock_timestamp(),
    'message', jsonb_build_object('id', v_msg.id, 'sender_id', v_msg.sender_id, 'recipient_id', v_msg.recipient_id,
                                  'body', v_msg.body, 'created_at', v_msg.created_at,
                                  'expires_at', v_msg.created_at + interval '24 hours'));
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.send_chat_message(uuid, uuid, text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.send_chat_message(uuid, uuid, text) TO authenticated;
