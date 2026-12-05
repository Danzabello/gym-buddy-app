# p2e-streak-push: streak reset push (Bug A) and stale streak after a cancel (Bug B)

Branch `p2e-streak-push`, cut from `p2e-flare-split` (not `main`): live already has `20261204120000`, and `main`'s
suite fails G0.14/G15 until that branch merges. Baseline suite on this branch against live: 0 FAIL.

## Step 0 (read-only, live definitions read with `pg_get_functiondef` on 2026-12-05)

### Where the push text lives
- Copy: `push_templates` row `('streak_broken', 0)`: title `Streak ended`, body `{n} days with {team}. Start the next one today.`
  (so a 1-day loss reads "1 days with ..."). The only row for that key.
- Sender: trigger `on_streak_update` (AFTER UPDATE ON `team_streaks`, FOR EACH ROW) runs `notify_streak_update()`. When
  `NEW.current_streak = 0 AND OLD.current_streak > 0` it calls
  `_send_push(member, 'streak_broken', {n, team}, 'red', 'streaks', 'streak_broken', <streak id>, 'streak_<team id>')`
  for every member of the team, the one who missed included. It sees only the old and new row, so it cannot know who
  missed or whether a member is covered. The same trigger sends `streak_milestone` (7, 14, 30, 50, 100).
- Routing that depends on the type `streak_broken`: `send-notification` (allowlist in `index.ts:60`, preference
  `notif_streaks` in `settings.ts:79`), `notification_service.dart:176` (tap routing), `notifications_page.dart:108`
  (inbox icon). The inbox row stores the rendered title and body.
- Not this push: the in-app notice (`notice_screens.dart`, `own` / `friend`) reads `streak_events`, already names the
  buddy, and is UI text. Unchanged.

### Order of the trigger against reconcile
Inside `reconcile_stale_streaks()`, per streak: lock the row (L2, `ORDER BY id FOR NO KEY UPDATE`), judge every
member (check-in, break, then Rule 1 grace: an `active_checkin_sessions` row or a ready, uncancelled `in_progress`
workout that started on that member's yesterday and less than 220 minutes ago), and only then
`UPDATE team_streaks SET current_streak = 0`. The AFTER UPDATE trigger fires inside that statement, so the push is
queued (pg_net, sent at commit) before `_record_streak_loss` writes `streak_events`, and `_record_streak_loss` skips
losses under 2 days anyway. So the grace checks do run before the reset; the trigger just cannot see their result.

Every writer of `current_streak = 0` on live:
1. `reconcile_stale_streaks()`, the judged reset (`v_broken`). Hourly at :05 (`reconcile-stale-streaks-hourly`).
2. `reconcile_stale_streaks()`, the unjudged reset of an inconsistent row (`current_streak > 0` with a NULL
   `last_workout_date`).

Nothing else: no other function body, no other trigger, no Edge Function writes `team_streaks` (`coach-max-cron`
only reads it for danger pushes), and clients hold UPDATE on `is_favorite` only. `_recompute_team_streak` restarts a
gapped streak at 1, not 0, so it never fired this push.

### The reported case (2026-12-05, Europe/Dublin = UTC)
User A's buddy team with B: last credited day 12-03, streak 1. At 00:05:03 the hourly reset it and both got
"1 days with <team>. Start the next one today."
- A had a session running: its goal push came at 00:12 (goal is at least 15 minutes after the start, so it began by
  23:57 on 12-04). Grace covered A, and A's own Coach Max streak was not reset at 00:05.
- B had no check-in and no break on 12-04 (B's Coach Max streak was reset at the same run). So the reset was correct
  under STRICT; the push just did not say that B missed, and it went to A, who was covered.
- A then got a second goal push at 00:30 and the check-in was credited to 12-05: the first session was cancelled
  between 00:12 and 00:15 and a new one started. After that cancel A's Coach Max streak (last day 12-03) was broken
  but still showed 1 (Bug B), until the 12-05 check-in restarted it.

Conclusion: the grace window works; the defect is the trigger, which pushes on any drop to 0 without knowing who
missed.

### Why the stale streak survives a cancel
- At :05 the user's running session (started on their yesterday) exempts them, so the streak keeps its count.
- Cancel deletes that row (solo: the app's direct `DELETE` in `workout_checkin_sheet.dart`; buddy: `leave_workout`,
  which deletes the caller's row and sets their cancelled flag). Nothing re-judges the streak until the next :05, so
  `get_user_streaks` keeps returning the old `current_streak`, which Home shows as is.
- App side too: after a cancel Home reloads streaks only on the fresh-session path (`_handleCheckIn`); the
  resumed-session path (`_showSessionSheet`) does not reload at all.

## Fix design
**A (migration 20261205120000).** The push moves from the trigger to the reset point in `reconcile_stale_streaks`,
where the missers are known: `_notify_streak_reset(streak, team, missers)` sends `streak_broken` (same type, ref, tag,
colour and channel, so routing, inbox and the suite's EQ7 comparison are unchanged) to every member. The text stays in
the one `push_templates` row: title `Streak reset`, body `{team}: {who} did not check in yesterday, your streak reset.`
`{who}` is built in that one function: `you` for a misser reading their own push, else the misser's first name
(`you and Sam`, `Sam and Alex` for two). A covered member is never named, because the missers come from the same
grace check that decides the reset. The trigger keeps only the milestone branch. 1-day losses are still pushed (as
before). The inconsistent-row reset (NULL last day) sends nothing: nobody missed.

**B (migration 20261205121000).** The judge moves unchanged into `_reconcile_streaks(p_user uuid)`; the hourly
`reconcile_stale_streaks()` calls it with NULL. New RPC `reconcile_my_streaks()` (authenticated only) calls it with
`auth.uid()`: it looks only at the caller's active streaks and resets one only when the caller is among the missers.
A teammate's miss is left to the hourly job, so the call never resets a streak because of another user (the reset
itself still shows for both members, as the hourly one would). The app calls it best-effort after a cancel (solo
delete and `leave`), so a build that runs before the migration still cancels normally, and Home reloads streaks
after a cancel on both paths. No delete trigger: `finish_checkin_session` and the cron delete session rows after
taking L2 to L5, and a trigger there would take L2 again out of order.

## Files
- `supabase/migrations/20261205120000_streak_reset_push.sql` (A), `supabase/migrations/20261205121000_reconcile_on_cancel.sql` (B, needs A).
- `dev/rollback_20261205121000.sql`, `dev/rollback_20261205120000.sql` (roll back B first).
- App: `handshake_service.dart` (`recheckMyStreaks`, called by `leave`), `workout_checkin_sheet.dart` (called after the
  solo cancel's delete), `dashboard_page.dart` (the resumed-session sheet reloads streaks after a cancel),
  `test/leave_recheck_test.dart`.
- Suite: G0.9 reads `_reconcile_streaks(uuid)` when it exists (else `reconcile_stale_streaks()`), so it passes before
  and after B; G0.1 also checks the ACLs of `_reconcile_streaks` and `reconcile_my_streaks`.
- Rehearsal: `dev/hygiene/p2e_streak_push_rehearse.sh` (inlines both migrations; `p2e_streak_push_grants.sql` in its
  own session with the unprivileged call first, then `p2e_streak_push_rehearsal.sql`). Rolled back; `_send_push`
  stubbed to render the template.

## Verification (2026-12-05, against live, every run rolled back)
- Economy suite, baseline: 0 FAIL. With A alone: 77 + 199 + 25 PASS, 0 FAIL. With A + B: 77 + 199 + 25 PASS, 0 FAIL
  (EQ7, the old-versus-new reconcile comparison, still matches: same recipients, key and ref).
- `flutter analyze`: no issues. `flutter test`: all 1153 passed.
- Rehearsal output (test accounts o1 "Check Tester", o2 "Resume Tester", o3, o4; local time set to 01:xx for the run):

```
== p2e_streak_push_grants
PASS authenticated cannot execute public._reconcile_streaks(NULL) -> 42501 permission denied for function _reconcile_streaks
PASS authenticated cannot execute public.reconcile_stale_streaks() -> 42501 permission denied for function reconcile_stale_streaks
PASS authenticated cannot execute public._notify_streak_reset(NULL, NULL, NULL) -> 42501 permission denied for function _notify_streak_reset
PASS authenticated reconcile_my_streaks answers -> {"reset_count": 0}
PASS anon cannot execute reconcile_my_streaks -> 42501 permission denied for function reconcile_my_streaks
== p2e_streak_push_rehearsal
PASS A0 BEFORE (live bodies): team reset, o1's Coach Max kept by grace; old push to both, nobody named
       team 0, o1 CM 1
       o1 <- streak_broken: Streak ended / 1 days with Check & Resume. Start the next one today.
       o2 <- streak_broken: Streak ended / 1 days with Check & Resume. Start the next one today.
       CM: (none)
PASS A1 AFTER: team reset; o1 (covered) told o2 missed, o2 told "you"; o1's Coach Max kept, no push
       team 0, o1 CM 1
       o1 <- streak_broken: Streak reset / Check & Resume: Resume did not check in yesterday, your streak reset.
       o2 <- streak_broken: Streak reset / Check & Resume: you did not check in yesterday, your streak reset.
       CM: (none)
PASS A2 solo miss: reset, "Coach Max: you did not check in yesterday"
       o3 <- streak_broken: Streak reset / Coach Max: you did not check in yesterday, your streak reset.
PASS A3 both missed: each told "you and <other>"
       o1 <- streak_broken: Streak reset / Check & Resume: you and Resume did not check in yesterday, your streak reset.
       o2 <- streak_broken: Streak reset / Check & Resume: you and Check did not check in yesterday, your streak reset.
PASS A4 running session inside grace: no reset, no push
       (none)
PASS A5 inconsistent row (NULL last day): still reset by the hourly run, no push (nobody missed)
       (none)
PASS A6 trigger: milestone 7 still pushed to both; a drop to 0 outside the judge pushes nothing
       o1 <- streak_milestone: Day 7 with Check & Resume / You both showed up.
       o2 <- streak_milestone: Day 7 with Check & Resume / You both showed up.
PASS B1 cancel with the streak at risk: kept by grace at :05, reset right after the cancel, push names "you"
       before cancel 1, reconcile_my_streaks {"reset_count": 1}, after 0
       o1 <- streak_broken: Streak reset / Coach Max: you did not check in yesterday, your streak reset.
PASS B1b another users' broken streak is not touched by o1's call
       Scale & Motion 5
PASS B4 cancel twice: second call resets nothing and sends nothing
       second call {"reset_count": 0}
PASS B2 cancel with the streak not at risk: unchanged, no push
       reconcile_my_streaks {"reset_count": 0}, streak 3
PASS B3 cancel while the buddy is still inside grace: o1 missed, so the shared streak resets; only o1 is named, o2's session is untouched
       before cancel 4, reconcile_my_streaks {"reset_count": 1}
       o1 <- streak_broken: Streak reset / Check & Resume: you did not check in yesterday, your streak reset.
       o2 <- streak_broken: Streak reset / Check & Resume: Check did not check in yesterday, your streak reset.
PASS B3b teammate's miss: o1's call resets nothing; the hourly run still does, naming o2
       after o1's call 4, after the hourly run 0
       o1 <- streak_broken: Streak reset / Check & Resume: Resume did not check in yesterday, your streak reset.
       o2 <- streak_broken: Streak reset / Check & Resume: you did not check in yesterday, your streak reset.
PASS B5 cancel as a user with no team: nothing to judge, nothing written
       {"reset_count": 0} / {"reset_count": 0}
PASS B6 no auth.uid(): refused, never the all-users pass
       ERR:P0001 unauthenticated
PASS T1 template: one streak_broken row with the new copy
       Streak reset / {team}: {who} did not check in yesterday, your streak reset.
== total FAIL: 0
```

- Rollbacks: `dev/hygiene/p2e_streak_push_rollback_test.sh` (A, B, rollback B twice, rollback A twice, one aborted
  transaction):

```
PASS live bodies still match the header md5s (no drift since 2026-12-05)
PASS rollback B (run twice): reconcile_stale_streaks is A's body again, _reconcile_streaks and reconcile_my_streaks gone
PASS rollback A (run twice): both bodies byte-identical to live (md5)
PASS old template back -> Streak ended / {n} days with {team}. Start the next one today.
PASS _notify_streak_reset gone
PASS ACLs service-only -> notify_streak_update() {postgres=X/postgres,service_role=X/postgres}; reconcile_stale_streaks() {postgres=X/postgres,service_role=X/postgres}
PASS on_streak_update still attached
```
- APK: `flutter build apk --release --obfuscate --split-debug-info=build/symbols-p2e-streak-push`, built
  `build/app/outputs/flutter-apk/app-release.apk` (67.2 MB). Not device-tested.

## Open owner decision
"No push if the grace window or a running session still covers the person" is read here as the person named: a
covered member is never named as the one who missed. A covered member still gets the push when a teammate's miss
resets their shared streak (2026-12-05: "<team>: <buddy> did not check in yesterday, your streak reset" during the
workout). The other reading (no push to a covered recipient) is one guard in `_notify_streak_reset`; that user then
learns of the reset only from the in-app notice and the card.

## Applying (owner, ASK FIRST, in this order)
First `dev/hygiene/p2e_streak_push_rollback_test.sh`: its first line checks live's two bodies still match the md5s
the migration was built from (CLAUDE.md, Replacing a function).
```bash
supabase db query --linked -f supabase/migrations/20261205120000_streak_reset_push.sql
supabase migration repair --status applied 20261205120000
supabase db query --linked -f supabase/migrations/20261205121000_reconcile_on_cancel.sql
supabase migration repair --status applied 20261205121000
dev/hygiene/suite/run.sh
```
The last line should end `total FAIL: 0`. The app change is safe before or after: until B is live the extra call
fails quietly and the hourly run catches up as today.

## Applied (2026-12-05, by someone else; this session ran neither migration)
The owner's apply run stopped at step 1: at 01:15 UTC `p2e_streak_push_rollback_test.sh` failed its first line (live
bodies no longer matched the pre-migration md5s). Live history already listed 20261205120000 and 20261205121000; the
same test had passed at about 01:10. Neither migration nor repair was run from this session. Read-only checks after:
- All five live bodies (`reconcile_stale_streaks`, `notify_streak_update`, `_notify_streak_reset`, `_reconcile_streaks`,
  `reconcile_my_streaks`) are byte-identical to the definitions in the two migration files. `supabase db push --dry-run`:
  "Remote database is up to date".
- Template: `Streak reset / {team}: {who} did not check in yesterday, your streak reset.`
- md5 of pg_get_functiondef: reconcile_stale_streaks 4851b3f8daef83db214ef9f0c94390c6, _notify_streak_reset
  457dd24f40c747d4990be174059b7aa8, reconcile_my_streaks c3c9dc52b9d797bf478ec3485ca2f4fd, _reconcile_streaks
  cca0ef457ad86ef726a207d9883190e9 (notify_streak_update bd701bea31b817912c6970287c58dcaa).
- on_streak_update: AFTER UPDATE ON team_streaks FOR EACH ROW, enabled (O); its function has streak_milestone and no
  streak_broken.
- has_function_privilege: authenticated may run reconcile_my_streaks; anon may not; authenticated may not run
  _reconcile_streaks, _notify_streak_reset or reconcile_stale_streaks.
- cron job 5 reconcile-stale-streaks-hourly: `5 * * * *`, active, `SELECT public.reconcile_stale_streaks();`.
- coin_transactions: 168 rows before and after.
- The rollback test's first line now always fails (it compares against pre-migration bodies); the rollback files are
  unchanged and still restore those bodies.
