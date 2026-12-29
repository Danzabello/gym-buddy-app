# Live mute-push test: smoke1_gb sends to danzabello (step A, read-only, 2026-12-15)

Tests migration `20261214130000_chat_push_respects_mute.sql` on live with one phone. Nothing has been sent. Live was read with SELECTs, plus one rolled-back rehearsal of the send file's identity steps (set_config, the DO guard, `SET LOCAL ROLE authenticated`, then `SELECT auth.uid()` in place of the send, ending in ROLLBACK). It wrote nothing and proved that `auth.uid()` resolves to smoke1_gb under the authenticated role.

Files:
- `dev/chat/mute_push_live_send.sql`: sends ONE message from smoke1_gb to danzabello through the real `send_chat_message`. It writes to live.
- `dev/chat/mute_push_live_check.sql`: SELECT only. Run it after each send.

```bash
supabase db query --linked -f dev/chat/mute_push_live_send.sql
supabase db query --linked -f dev/chat/mute_push_live_check.sql
```

## Live state (SELECT only, 2026-12-15 21:20 UTC)

- danzabello has exactly one accepted buddy, smoke1_gb (one friendship row, no block, no nickname set). The prompt's test account was a placeholder. smoke1_gb is the only current accepted buddy: the owner confirms it is theirs before any send. Any other test account is not paired with danzabello and would need pairing in the app first.
- chat_mutes: no row in either direction, and no row involving danzabello at all.
- danzabello: 1 device token. Quiet hours are off; the social category (which `chat_message` uses) is on. Timezone Europe/Dublin (UTC in December).
- smoke1_gb: 0 tokens, not a bot, onboarding complete. It sent no chat messages in the last hour, so the rate limit (20 a minute, 200 an hour) is clear.
- `send_chat_message` on live contains the mute check (the migration is live).
- Chat push history: 5 `chat_message` Notifications rows ever (13 to 14 Dec), none for danzabello, and every recipient had 0 tokens. `notification_log` has no `chat_message` row, so FCM has never accepted a chat push. Logs only go back 24 hours. In that window send-notification ran for other types, no function log mentions chat, and there is no `chat push failed` warning.

## What one send creates

Unmuted (sends 1 and 3):
- `chat_messages`: 1 row, body `Mute test HH:MM:SS` (Dublin time). The SELECT policy hides it at 24 hours, and the `purge-chat-messages` job (every 10 minutes) deletes it, so it is gone 24h to 24h10m after sending.
- A Realtime broadcast with no text (`realtime.messages` keeps it about 3 days).
- One pg_net call to send-notification (`net._http_response` keeps it 6 hours).
- `notification_inbox`: 1 row for danzabello. Title = smoke1_gb's first display name, body "sent you a message. It disappears after 24 hours.", batch key `chat_message_<smoke1 id>:<5-minute window>`, quiet false. **Kept 7 days** (`purge-notification-inbox`, daily 03:23), not 24 hours. It can be swiped away in the app.
- `notification_log`: 1 row, written only once FCM accepted the push. No purge job, so it stays.
- One FCM push to danzabello's phone: a system notification when the app is in the background, an in-app toast when it is open.
- If FCM answers UNREGISTERED, send-notification deletes danzabello's `device_tokens` row. That is the inbox-row-but-no-log-row case below: stop, and sign in on the phone again to register a new token.

Muted (send 2): the `chat_messages` row and the broadcast only. No pg_net call, no Notifications row, no log row, no push. smoke1_gb gets the same `ok: true` answer either way.

Nothing on a credit or streak path runs. Nothing is written for any other account.

## Order and timing

Phone: signed in as danzabello, on a build with chat enabled (the one from the 6b phone check), the app in the background but not swiped away (pushes are data-only, so the app draws them).

Go-aheads: one per send. Send 1 needs the owner's go-ahead for the exact command. Sends 2 and 3 run only after the owner says "muted" and then "unmuted", and each of those counts as the go-ahead for the next send.

The dedupe key is the 5-minute window `floor(epoch(created_at) / 300)`: windows start at :00, :05, :10 and so on. Send 2 must fall in a later window than send 1. Otherwise a broken mute check would be swallowed by the dedupe and look like a pass. The check output shows `window` per message and `next_window_at`.

1. Check (baseline): `messages` null, `mute_now` null.
2. Send 1. Put the app in the background first. Expect `ok: true`, `duplicate: false`.
   Check: message 1 has an `inbox_row`, and a `log_row` within a few seconds. The phone shows the notification.
   If `inbox_row` is set but `log_row` stays null, FCM refused the push (a stale token, for example): stop, because the mute result would mean nothing.
3. Wait at least 5 minutes after send 1. That always lands in a later window; the check confirms it (`current_window` greater than message 1's `window`).
4. In the app, mute smoke1_gb (open the thread, then the options sheet: 8 hours or until you turn it back on). Put the app in the background.
   Check: `mute_now` is set.
5. Send 2. Expect `ok: true`.
   Check: message 2 has `inbox_row` null and `log_row` null, and no notification arrives. Re-run the check after about 30 seconds to rule out a late pg_net call.
6. Wait at least 5 minutes after send 2 (`current_window` greater than message 2's `window`).
7. In the app, unmute (options sheet, or Settings, Chat, Unmute). Put the app in the background.
   Check: `mute_now` is null.
8. Send 3. Expect `ok: true`.
   Check: message 3 has an `inbox_row` and a `log_row`. The phone shows the notification.

Pass = 1 and 3 have both rows and a notification, 2 has neither.

## Cleanup

None needed: the three messages delete themselves after 24 hours. The two Notifications rows stay 7 days unless swiped away, and the two `notification_log` rows stay.

## Result (2026-12-15, PASS)

| Send | State | Sent (UTC) | Window | Notifications row | Log row |
|---|---|---|---|---|---|
| 1 | unmuted | 21:38:22 | 5991235 | 21:38:24 | 21:38:24 |
| 2 | muted 8 h | 21:43:56 | 5991236 | none (checked at 10 s and 50 s) | none |
| 3 | unmuted | 21:50:36 | 5991238 | 21:50:37 | 21:50:37 |

Each send was more than 5 minutes after the previous one and in a later window. Phone delivery confirmed by the owner, not by this file.
