# Check-in coin preview (2026-12-01)

Branch `p2e-checkin-redesign`, local commits only. Route B (owner decision 2026-12-01). Migration `supabase/migrations/20261201120000_checkin_coin_preview.sql`, applied to live 2026-12-01 (see Applied below). Rollback `dev/rollback_20261201120000.sql`.

## Rules implemented (one place: `_checkin_reward_rules`)
1. Credit day: the caller's local date at the session start (`_credit_day`); only a session started at most 3h30 ago, not tied to a workout the caller left, is credited (FIN-1). The 15-minute floor is not in the preview: the sheet locks Finish until its goal.
2. Per active team, the caller's row is written (skipped if already there); the team pays only if `_recompute_team_streak` then reports the day closed and the streak moved (every other human member has a row or an uncancelled break; the caller's own break is cancelled first; not already counted today).
3. A paying team: 10 coins, +5 if another human member already has a row for that streak and day (Coach Max never counts); a streak and day already paid (XP row with the same reference) pays nothing.
4. The 10/15 parts share a 100-coin cap per credit day, counted from the caller's `daily_checkin` + `partner_bonus` coin rows for that day across all teams (the total is order-independent).
5. New streak 7 / 30 / 100: 50 / 100 / 250 milestone coins outside the 100 cap, under their own 300-coin ceiling per credit day. Separately, the `_fulfil_invite_reward` trigger pays an invited account 20 coins once on its first written check-in row; counted in the total and listed as `invite_bonus`. Achievement coins are not counted.

## State 5: am I paid when my buddy closes the day later?
Yes. In `_apply_checkin_rewards`, the closer's run walks every member who already has a row for that streak and day and pays what each is owed: base 10, co-op 5 and any milestone, under that member's own caps for the credit day. Suite G17.21 proves it: my preview says 0 (`day_not_closed`), my Finish pays 0, then my buddy's Finish pays me 15. The wording stays "Coins" over "when buddy is in".

## Suite (dev/hygiene/suite/run.sh, every run rolled back on live)
- Live, before any change: 272 PASS, 0 FAIL (grants 73, economy 174, rate 25).
- `--with` the migration: 301 PASS, 0 FAIL (grants 77, economy 199, rate 25). New: G17.1-25 in economy (preview against a real Finish, total = coins paid, in every case) and G17.1-4 in grants (authenticated may call, helper denied, anon denied, ACL and volatility).
- The 272 existing checks give the same text and numbers with and without the migration (diffed with run ids and timestamps masked; the G10 md5s differ only because they hash each run's timestamps, and old = new inside each run). The one changed line is G0.2, re-pinned to the new body md5 `0faeb0d7aa5fd48c179df4098506b19a` (was `0dc2d55695f6e98cc0fa7f9026f9dd30`).
- `--with` migration + rollback: G0.2 reports `0dc2d556...` again (the live body restored), the other 271 pass, the 29 G17 checks fail as missing.
- On this branch the suite run against live without `--with` fails 29 checks (G0.2 and G17) until the migration is applied.

## Advisors (live, before applying)
Security: lint 0029 already lists 35 SECURITY DEFINER functions callable by `authenticated` (finish_checkin_session, submit_checkin, ...); after applying, `preview_checkin_coins` is the 36th, by design. `_checkin_reward_rules` is SECURITY INVOKER and service_role only: no lint. Performance: nothing on the tables the preview reads. After applying, run both advisors again and expect only that one new 0029 entry.

## Apply (owner)
1. Rehearse: `dev/hygiene/suite/run.sh --with supabase/migrations/20261201120000_checkin_coin_preview.sql` (expect 301 PASS, 0 FAIL).
2. `supabase db push --dry-run` lists only `20261201120000_checkin_coin_preview.sql` (checked 2026-12-01).
3. Apply: `supabase db query --linked -f supabase/migrations/20261201120000_checkin_coin_preview.sql`, then `supabase migration repair --status applied 20261201120000`.
4. Verify: `dev/hygiene/suite/run.sh` (expect 301 PASS), `supabase migration list` (version on both sides), advisors as above.
5. Merge the branch (or at least 2b67224 and 752f2c1) into main soon after, so main's `supabase/migrations/` and suite match live history.
6. If anything is wrong: `supabase db query --linked -f dev/rollback_20261201120000.sql`; do not run `migration repair --status reverted` (CLAUDE.md), decide how history records it.

## Applied (2026-12-01)
On the owner's go-ahead the dry run already said "Remote database is up to date": the version was in live history with 11 recorded statements and no `created_by`, the shape a `supabase db push` writes, pushed between the earlier dry run (which listed it as pending) and the go-ahead. Nothing was applied twice and history was not touched. Verified on live: `dev/hygiene/suite/run.sh` 301 PASS, 0 FAIL; the bodies of `_apply_checkin_rewards`, `_checkin_reward_rules` and `preview_checkin_coins` are identical to the migration file; `supabase migration list` shows 20261201120000 on both sides; advisors show only `preview_checkin_coins` added under lint 0029 (35 to 36), performance unchanged. Until this branch is merged, main has neither the file nor the G0.2 re-pin, so the suite on main fails G0.2.

## Coin tile (approved board "Check-in sheet: coin tile states")
Unknown, loading, failed, no session, no teams: "Coins" / "on finish". Known > 0: "+N" / "on finish" in the streak style. Daily limit: "Limit reached" / "today", dimmed (subtleText text and icon). Already counted: "Already counted" / "today", dimmed. Day not closed: "Coins" / "when buddy is in". 200 ms cross-fade, instant under reduced motion. Screen readers hear one phrase ("15 coins on finish").

Asked once the session row exists, at the goal moment and on resume; never on the timer tick; never twice within 20 s (a goal inside that window is skipped, not deferred). A failed refresh falls back to unknown.

Fit, measured with Roboto Black/Regular in a 148 px tile (92 px for text): "Already counted" is 111 px natural at 1.0x, so it shrinks to fit: about 12.4 px tall at 1.0x, 1.3x and 2.0x alike; "Limit reached" 14.9 px; "when buddy is in" fits at 1.0x and shrinks above. One line at every size, never wrapped. On a 412 dp phone the tile is about 184 px (128 px for text), where "Already counted" fits at 1.0x without shrinking. At 1.3x and 2.0x these lines do not grow, the trade-off of the one-line rule.

## Known limits
- The number can go stale while the sheet stays open between refreshes (a buddy cancels a break, the session passes 3h30); the next goal or resume refresh corrects it.
- Not verifiable before applying and a device: the real PostgREST call end to end, and the dimmed icon against the board.

## _apply_checkin_rewards: diff against the live body
```diff
@@ -7,21 +7,24 @@
 DECLARE
   v_ref text := p_streak_id::text || ':' || p_check_in_date::text;
   v_current_streak integer;
-  v_xp integer := 20;
-  v_coins integer := 10;
-  v_coop_xp integer := 10;
-  v_coop_coins integer := 5;
-  v_milestone_xp integer := 0;
-  v_milestone_coins integer := 0;
-  v_reasons jsonb := '[]'::jsonb;
+  v_rule record;
+  v_base_xp integer;
+  v_base_coins integer;
+  v_xp integer;
+  v_coins integer;
+  v_coop_xp integer;
+  v_coop_coins integer;
+  v_milestone_xp integer;
+  v_milestone_coins integer;
+  v_reasons jsonb;
   v_partner_checked_in boolean := false;
   v_teammate record;
   v_coach_max_id uuid := '00000000-0000-0000-0000-000000000001';
   v_old_level integer;
   v_new_level integer;
-  v_daily_cap_xp constant integer := 300;
-  v_daily_cap_coins constant integer := 100;
-  v_milestone_cap_coins constant integer := 300;
+  v_daily_cap_xp integer;
+  v_daily_cap_coins integer;
+  v_milestone_cap_coins integer;
   v_already_xp integer;
   v_already_coins integer;
   v_already_ms_coins integer;
@@ -53,25 +56,6 @@
       AND user_id <> v_coach_max_id
   ) INTO v_partner_checked_in;
 
-  IF v_partner_checked_in THEN
-    v_xp := v_xp + v_coop_xp;
-    v_coins := v_coins + v_coop_coins;
-    v_reasons := v_reasons || jsonb_build_array('coop_bonus');
-  END IF;
-
-  -- Milestone amounts hoisted so the retro teammate loop can reuse them
-  -- (same v_current_streak, same call -> symmetric by construction).
-  IF v_current_streak = 7 THEN
-    v_milestone_xp := 50; v_milestone_coins := 50;
-    v_reasons := v_reasons || jsonb_build_array('milestone_7');
-  ELSIF v_current_streak = 30 THEN
-    v_milestone_xp := 50; v_milestone_coins := 100;
-    v_reasons := v_reasons || jsonb_build_array('milestone_30');
-  ELSIF v_current_streak = 100 THEN
-    v_milestone_xp := 50; v_milestone_coins := 250;
-    v_reasons := v_reasons || jsonb_build_array('milestone_100');
-  END IF;
-
   -- Daily cap for the primary user, counted by credit day: the date after the
   -- last colon of reference_id (streak:day), not the day the row was created (CAP-2).
   SELECT COALESCE(SUM(amount), 0) INTO v_already_xp
@@ -86,26 +70,33 @@
     AND transaction_type IN ('daily_checkin', 'partner_bonus')
     AND substring(reference_id from '[^:]*$') = p_check_in_date::text;
 
-  IF v_already_xp + v_xp > v_daily_cap_xp THEN
-    v_xp := GREATEST(0, v_daily_cap_xp - v_already_xp);
-    v_capped := true;
-  END IF;
-  IF v_already_coins + v_coins > v_daily_cap_coins THEN
-    v_coins := GREATEST(0, v_daily_cap_coins - v_already_coins);
-    v_capped := true;
-  END IF;
+  -- Milestone coins already paid on the credit day. Read here, before the base awards below, which never write
+  -- this type, so the sum is the one the milestone branch used to read after them.
+  SELECT COALESCE(SUM(amount), 0) INTO v_already_ms_coins
+  FROM coin_transactions
+  WHERE user_id = p_user_id
+    AND transaction_type = 'streak_milestone'
+    AND substring(reference_id from '[^:]*$') = p_check_in_date::text;
+
+  -- The amounts, the co-op bonus, the milestones and both caps live in _checkin_reward_rules, which
+  -- preview_checkin_coins() calls too. Milestone and co-op amounts stay in locals so the retro teammate loop
+  -- reuses them (same v_current_streak, same call -> symmetric by construction).
+  SELECT * INTO v_rule FROM public._checkin_reward_rules(
+    v_current_streak, v_partner_checked_in, v_already_xp, v_already_coins, v_already_ms_coins);
+  v_base_xp := v_rule.base_xp;           v_base_coins := v_rule.base_coins;
+  v_coop_xp := v_rule.coop_xp;           v_coop_coins := v_rule.coop_coins;
+  v_milestone_xp := v_rule.ms_xp;        v_milestone_coins := v_rule.ms_coins;
+  v_daily_cap_xp := v_rule.cap_xp;       v_daily_cap_coins := v_rule.cap_coins;
+  v_milestone_cap_coins := v_rule.ms_cap_coins;
+  v_xp := v_rule.xp;                     v_coins := v_rule.coins;
+  v_capped := v_rule.capped;             v_reasons := v_rule.reasons;
 
   PERFORM award_xp(p_user_id, v_xp, 'daily_checkin', v_ref);
   PERFORM award_coins(p_user_id, v_coins, 'daily_checkin', 'Daily check-in rewards', v_ref);
 
   -- Milestone, outside the daily caps, under its own coin ceiling for the credit day. Paid before the level read below.
   IF v_milestone_xp > 0 THEN
-    SELECT COALESCE(SUM(amount), 0) INTO v_already_ms_coins
-    FROM coin_transactions
-    WHERE user_id = p_user_id
-      AND transaction_type = 'streak_milestone'
-      AND substring(reference_id from '[^:]*$') = p_check_in_date::text;
-    v_ms_pay := LEAST(v_milestone_coins, GREATEST(0, v_milestone_cap_coins - v_already_ms_coins));
+    v_ms_pay := v_rule.ms_pay;
     PERFORM award_xp(p_user_id, v_milestone_xp, 'streak_milestone', v_ref);
     PERFORM award_coins(p_user_id, v_ms_pay, 'streak_milestone', 'Streak milestone', v_ref);
   END IF;
@@ -158,11 +149,11 @@
         );
 
         IF v_t_owed_base OR v_t_owed_coop OR v_t_owed_ms THEN
-          -- 20 XP / 10 coins base matches the primary's v_xp/v_coins initialisers;
+          -- The base is the primary's, from _checkin_reward_rules (20 XP / 10 coins);
           -- the milestone is paid by its own branch below, not folded into base.
           IF v_t_owed_base THEN
-            v_t_base_xp := 20;
-            v_t_base_coins := 10;
+            v_t_base_xp := v_base_xp;
+            v_t_base_coins := v_base_coins;
           END IF;
           IF v_t_owed_coop THEN
             v_t_coop_xp := v_coop_xp;
@@ -227,4 +218,4 @@
     'daily_cap_reached', v_capped
   );
 END;
-$function$
+$function$;
```
