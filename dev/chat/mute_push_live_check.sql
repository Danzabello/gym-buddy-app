-- Live mute-push test, check after each send. SELECT only. Prints no token, no message text and no ids.
--   supabase db query --linked -f dev/chat/mute_push_live_check.sql
-- One line per test message from smoke1_gb to danzabello in the last 3 hours:
--   inbox_row   the Notifications page row for that message's 5-minute window (send-notification wrote it)
--   log_row     notification_log for the same batch key: FCM accepted the push for at least one token
-- Plus danzabello's mute on smoke1_gb as it is now.
WITH a AS (
  SELECT (SELECT id FROM public.user_profiles WHERE username = 'smoke1_gb') AS s,
         (SELECT id FROM public.user_profiles WHERE username = 'danzabello') AS d
), m AS (
  SELECT c.created_at,
         'chat_message_' || a.s::text || ':' || floor(extract(epoch FROM c.created_at) / 300)::bigint::text AS bkey,
         floor(extract(epoch FROM c.created_at) / 300)::bigint AS win
  FROM public.chat_messages c, a
  WHERE c.sender_id = a.s AND c.recipient_id = a.d AND c.created_at > now() - interval '3 hours'
)
SELECT json_build_object(
  'server_now', now(),
  'current_window', floor(extract(epoch FROM now()) / 300)::bigint,
  'next_window_at', to_timestamp((floor(extract(epoch FROM now()) / 300) + 1) * 300),
  'mute_now', (SELECT json_build_object('muted_until', coalesce(mu.muted_until::text, 'until turned off'))
               FROM public.chat_mutes mu, a WHERE mu.user_id = a.d AND mu.buddy_id = a.s),
  'messages', (SELECT json_agg(json_build_object(
      'sent_at', m.created_at,
      'window', m.win,
      'expires_at', m.created_at + interval '24 hours',
      'inbox_row', (SELECT json_build_object('at', i.created_at, 'quiet', i.quiet, 'title', i.title)
                    FROM public.notification_inbox i, a
                    WHERE i.user_id = a.d AND i.batch_key = m.bkey ORDER BY i.created_at LIMIT 1),
      'log_row', (SELECT l.sent_at FROM public.notification_log l, a
                  WHERE l.user_id = a.d AND l.batch_key = m.bkey ORDER BY l.sent_at LIMIT 1)
    ) ORDER BY m.created_at) FROM m)
) AS r;
