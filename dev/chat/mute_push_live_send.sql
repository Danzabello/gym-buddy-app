-- Live mute-push test, ONE message from smoke1_gb to danzabello through the real send_chat_message.
-- WRITES TO LIVE. Run only with the owner's go-ahead for this send:
--   supabase db query --linked -f dev/chat/mute_push_live_send.sql
-- Then run dev/chat/mute_push_live_check.sql. Plan and expected results: dev/chat/mute_push_live_plan.md.
-- Touches only this pair: the sender is smoke1_gb (auth.uid() via the JWT claims, role authenticated), the recipient
-- danzabello. The function itself stores the message, broadcasts it, checks the mute and calls _send_push.
BEGIN;

-- Ids resolved as postgres, before the role switch. Stops if either name is missing or the pair is not buddies.
SELECT set_config('mt.from', coalesce((SELECT id::text FROM public.user_profiles WHERE username = 'smoke1_gb'), ''), true),
       set_config('mt.to',   coalesce((SELECT id::text FROM public.user_profiles WHERE username = 'danzabello'), ''), true);
DO $$ BEGIN
  IF current_setting('mt.from') = '' OR current_setting('mt.to') = '' THEN
    RAISE EXCEPTION 'mute test: account not found';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.friendships f WHERE f.status = 'accepted'
                   AND ((f.user_id = current_setting('mt.from')::uuid AND f.friend_id = current_setting('mt.to')::uuid)
                     OR (f.user_id = current_setting('mt.to')::uuid AND f.friend_id = current_setting('mt.from')::uuid))) THEN
    RAISE EXCEPTION 'mute test: not accepted buddies';
  END IF;
END $$;

-- Act as smoke1_gb, as the app's RPC call would.
SELECT set_config('request.jwt.claims',
                  json_build_object('sub', current_setting('mt.from'), 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

SELECT r->>'ok' AS ok, r->>'reason' AS reason, r->>'duplicate' AS duplicate,
       r->'message'->>'created_at' AS created_at, r->'message'->>'expires_at' AS expires_at,
       floor(extract(epoch FROM (r->'message'->>'created_at')::timestamptz) / 300)::bigint AS window_5min
FROM (SELECT public.send_chat_message(gen_random_uuid(), current_setting('mt.to')::uuid,
        'Mute test ' || to_char(clock_timestamp() AT TIME ZONE 'Europe/Dublin', 'HH24:MI:SS')) AS r) s;
COMMIT;
