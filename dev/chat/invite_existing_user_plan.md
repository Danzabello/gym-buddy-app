# Invite link for a person who already has the app: plan

Plan only, written 2026-12-17 on `main` at a6b0ae9. Nothing was changed: no code, no migration, no database write. The live database was read with SELECTs only (function definitions, triggers, constraints, row counts).

Keep this file untracked. `dev/chat/` is tracked and the repo is public, and Q1 describes an open economy gap. If it should be kept, move Q1's detail to the tracker under `dev/audits/` before committing anything from here.

Goal: a person with a finished account who opens a buddy invite link gets a confirm sheet, "[name] invited you", with Add buddy and Not now. Today the code is thrown away for finished accounts (`lib/main.dart:241` and `lib/login_screen.dart:210`).

## Owner questions (answer these before the build starts)

**Q1. How the server marks "no reward" (blocks the migration).** Decision 1 is not enforced today. `_fulfil_invite_reward` pays both sides when the invitee's account is newer than the invite (`auth.users.created_at > invites.created_at`) and the invitee has check-ins on 2 or more distinct days. Suite check G6.6 pins only the case where the account is older than the link. Where it breaks: someone signs up on their own after a friend made a link, finishes onboarding, then opens that link within the 7 days. Their next check-in (or the copy after "done") pays the invitee the 20-coin welcome bonus (if they never had one) and pays the inviter's reward. The inviter's reward is tapered by the inviter's friend count (20, 10, 5 or 2) and needs the invitee to have check-ins on 2 distinct days. An existing user passes that test at once, because it counts every check-in day they have ever had. The new RPC therefore has to record, at accept time, whether the caller was already onboarded (`user_profiles.onboarding_completed IS TRUE`). There are two ways to record it:

- **A (recommended): a new status value, `accepted_existing`.** The `invites_status_check` constraint gets the new value. `_fulfil_invite_reward` and `preview_checkin_coins` filter on `status = 'accepted'`, so they never pay for these rows, and no credit-path function body changes (G0.2 and G13 stay as they are). Other readers of `status`: `remove_friend` and `block_buddy` end only `accepted` rows (an `accepted_existing` row can never be reused, because the new RPC takes only `pending` codes and the old `create_invite_team` is dropped); the onboarding resume read (`onboarding_resume.dart:65`) is for unfinished accounts only; the partial index `invites_accepted_by_idx` is for `accepted` rows only. `invite-redirect` and the new preview look only at `pending`. I checked this list on live: every function whose source mentions `invites` is `_fulfil_invite_reward`, `accept_invite`, `block_buddy`, `create_invite` (insert only), `create_invite_team`, `preview_checkin_coins` and `remove_friend`. Three more (`_send_push`, `get_workout_card`, `notify_workout_handshake`) use "invites" only as a push channel or JSON key for workout invites. The one policy, "Users can view own invites" (SELECT), filters on `inviter_id` or `accepted_by` and not on status. The app reads the table only in `onboarding_resume.dart:66`, and the edge functions only in `invite-redirect/index.ts:74`. Nothing counts `accepted` rows for an achievement or a stat.
- **B: a column, `invites.rewardable boolean NOT NULL DEFAULT true`.** Keeps one meaning of `accepted`, but `_fulfil_invite_reward` (a trigger on the credit path) and the 250-line `preview_checkin_coins` must both be replaced with an extra `AND i.rewardable`. That needs the replace-diff routine on both, and new G13 and G6 checks.

**Q2. The caller opens their own link.** None of the six states covers it. `accept_invite` raises `cannot_accept_own_invite` today. Proposed default: both new RPCs return NULL for it, and the sheet shows "link doesn't work". The alternative is a seventh state ("This is your own link. Send it to a friend."), which needs a mockup.

**Q3. Drop `accept_invite` and `create_invite_team` in the same migration?** Recommended: yes (decision 3), with the migration applied and the new build installed in the same sitting. The only callers are the onboarding Join and the launch retry in builds already installed, which is the owner's phone before launch. In the window between the two steps, an old build's Join fails with the "couldn't check the code" message, and nothing is half-written. The alternative is to keep both as unused functions for one release and drop them later, which costs a second migration.

**Q4. Mockup.** The request refers to the canvas for the five states plus "couldn't add". The canvas is not in the repo (`dev/chat/` has no file for it), so I could not check it. UI code needs an approved mockup (CLAUDE.md, NEVER). Please confirm it is approved, give its location, and give the exact copy for each state. The server part and the service code do not depend on it.

Defaults I took without asking (say if any is wrong):
- Team name `Gym Buddies`, as invite teams have today. `create_buddy_team` names teams "A & B". This only matters in the streak milestone push ("Day 7 with {team}").
- "Already buddies" means an accepted friendship **and** a shared non-Coach-Max team. A half state (team but pending friendship, which `dev/chat/design.md:298` records; or accepted friendship with no team) is completed, not refused.
- The push to the inviter reuses `friend_accepted` ("{name} is your buddy now. Pick a time and train."), so `send-notification` needs no change and no deploy. The key `invite_accepted` belongs to the workout handshake and is not used.

## A. Every place the invite code is saved, discarded or used

Storage: SharedPreferences key `pending_invite_code` (`lib/services/invite_service.dart:78`). A second key, `pending_invite_team` (`:82`), holds "inviteeId:inviterId" for a team that failed after an accept.

**Saved**

| Where | What |
|---|---|
| `lib/main.dart:45` | `InviteService.startListening()` once per app run |
| `lib/services/invite_service.dart:253-254` | `getInitialLink()` (cold start from a link) calls `storeCodeFromLink` |
| `lib/services/invite_service.dart:258` | `uriLinkStream` (link while the app runs) calls `storeCodeFromLink` |
| `lib/services/invite_service.dart:265-272` | `storeCodeFromLink`: normalizes `?code=` and stores it; the newest link wins |
| `lib/services/invite_service.dart:204-208` | `storePendingInviteCode`: the one write |
| `lib/main.dart:47-48` | Android only: `readInstallReferrerOnce(playReferrer)` |
| `lib/services/invite_service.dart:224-238` | Reads the Play referrer once per install and stores the code only if no link already stored one (`:231-232`) |

**Discarded**

| Where | When |
|---|---|
| `lib/main.dart:241-242` | Cold start: `discardPendingIfOnboarded(state == complete ? true : null)`. **The line this plan removes.** |
| `lib/login_screen.dart:210` | Login of a finished account: `discardPendingIfOnboarded(true)`. **The line this plan removes.** |
| `lib/services/invite_service.dart:218-220` | `discardPendingIfOnboarded`: clears only on `true` |
| `lib/services/invite_service.dart:275-279` | `onAuthEvent`: cleared on `signedOut` |
| `lib/services/invite_service.dart:136` | `redeem`: cleared after a successful accept |
| `lib/services/invite_service.dart:148-151` | `redeem`: cleared when the server says invalid and the code is the stored one |
| `lib/onboarding/onboarding_step_buddy.dart:200-201` | Buddy step, main button with Coach Max or "invite someone else": `clearPendingCode()` |

**Used**

| Where | What |
|---|---|
| `lib/onboarding/onboarding_step_buddy.dart:86-96` | `initState` reads the stored code into `_pending` and preselects Join |
| `lib/onboarding/onboarding_step_buddy.dart:194-195` | Main button with a waiting code calls `_join(_pending)` |
| `lib/onboarding/onboarding_step_buddy.dart:139-187` | `_join`: `saveRow` (row with `onboarding_completed` false), then `redeem`, then `inviterName`; an invalid waiting code moves into the text field (`:180-185`) |
| `lib/services/invite_service.dart:121-154` | `redeem`: `accept_invite` (`:132`), then `create_invite_team` (`:139`) with 3 retries (`createTeamWithRetry`, `:58-72`); a team that never succeeds is saved for later (`rememberTeamRetry`, `:179-182`) |
| `lib/main.dart:148` | `onSignedIn`: `retryPendingTeam` (`invite_service.dart:186-200`) calls `create_invite_team` (`:156-160`) once at launch |
| `lib/services/invite_service.dart:164-176` | `inviterName`: `display_name` from `user_profiles`, never from the link |
| `lib/onboarding/onboarding_resume.dart:65-71, 84-91` | Resume reads the newest invite this user accepted (`status = 'accepted'`) to show "paired with" |

**Outside the app**

| Where | What |
|---|---|
| `supabase/functions/invite-redirect/index.ts:73-104` | Checks `pending` and the 7-day TTL, then redirects to `docs/invite.html?code=…&inviter=…`. The name in that URL can be faked, which is why the sheet uses the server lookup (decision 2). |
| `docs/invite.html:77` | `intent://…invite-redirect?code=…` opens the installed app, which a finished account already has |
| `android/app/src/main/AndroidManifest.xml:36-45` | The intent filter for `https://jwpbunulswiihkzpjopy.supabase.co/functions/v1/invite-redirect` |

Making a code (`create_invite` via `InviteService.createInviteLink`, called at `onboarding_step_buddy.dart:107` and `widgets/friends_page_modern.dart:461`) is out of scope and does not change.

## B. Current bodies

Taken from the newest local migration that defines each function. I checked them against live on 2026-12-17: I read `pg_get_functiondef` and diffed it against these extracts, ignoring whitespace and dollar-quote style (`$$` / `$function$`, `SET search_path = public` / `TO 'public'`). All four match. Live `md5(pg_get_functiondef(oid))` (use these as the "before" hashes in the migration header):

| Function | Source | Live md5 | search_path | SECURITY DEFINER |
|---|---|---|---|---|
| `accept_invite(p_code text)` | `20261208230000_chat_v1.sql:587-675` | `bfec0da4c1775986a3eedc88fa474583` | public | yes |
| `create_invite_team(p_inviter_id uuid, p_invitee_id uuid)` | `20261214140000_end_invites_on_removal.sql:28-108` | `ee4263291996c677fb29045ed0384641` | public | yes |
| `create_buddy_team(p_friend_id uuid)` | `20261001145912_team_creation_rpcs.sql:9-75` | `38eeb62edbc474385c6b07ec16bfb244` | public | yes |
| `_fulfil_invite_reward()` (trigger `on_checkin_fulfil_invite_reward`, AFTER INSERT on `daily_team_checkins`) | `20261028230000_single_server_checkin.sql:642-732` | `48de02bfc586b8a1fd89d2d904d5d49a` | public | yes |

Other live hashes read the same day: `block_buddy` `81c6e1c210d71c774b0bee70f12dd954`, `create_invite` `d8365d0ed3733bef1c060e270362ff6f`, `notify_friend_accepted` `98e3407802b0ba394f29fd101a6ec605`, `_send_push` `6e5231c2a61c43f3872209cadc5cc854`.

### accept_invite

```sql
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
```

### create_invite_team

```sql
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
```

### create_buddy_team

```sql
CREATE OR REPLACE FUNCTION public.create_buddy_team(p_friend_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public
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
```

### _fulfil_invite_reward

```sql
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
```

### Live facts these bodies depend on

- Triggers on `friendships`: `friendship_block_guard` (BEFORE INSERT OR UPDATE OF status; it takes the `chat_pair` lock on INSERT and raises `invite_unavailable` on a block), `enforce_friendship_transition` (parties immutable; only pending to accepted), `meter_friend_request` (only when `current_user = 'authenticated'`, so not inside a SECURITY DEFINER function), `on_friend_request` (AFTER INSERT WHEN status = 'pending'), and `on_friend_accepted` (AFTER UPDATE; pushes `NEW.user_id`, **the requester**, with the other person as sender).
- `invites_status_check`: `pending`, `accepted`, `expired`. `friendships_status_check`: `pending`, `accepted`. `unique_friendship` is on (LEAST, GREATEST), so there is one row per pair in either direction.
- The two pair locks are in different keyspaces today: `create_buddy_team` uses one-key `pg_advisory_xact_lock(hashtext(LEAST||GREATEST))`; `create_invite_team`, `block_buddy` and `_friendship_block_guard` use two-key `pg_advisory_xact_lock(hashtext('chat_pair'), hashtext(LEAST||GREATEST))`. They do not exclude each other, so a friend-request accept and an invite accept for the same pair could each make a team.
- `create_invite_team` inserts the friendship only `WHERE NOT EXISTS` a row, so a pending request stays pending after an invite pairs them. That is the gap in `dev/chat/design.md:298`, and decision 5 closes it.
- Live counts on 2026-12-17: 22 invites in total, 3 pending ones younger than 7 days, 0 accepted invites whose pair shares no team (so no phone needs the old launch retry), 1 pending friend request.

## C. Proposed RPCs

Two functions and one private helper in one migration, `supabase/migrations/20261217120000_join_buddy_invite.sql`.

### Shared meter: `_invite_attempt_ok() RETURNS boolean`

This is the limiter body of `accept_invite`, moved as it is: prune rows older than 10 minutes, count the caller's rows, insert one if the count is under 20, and fail open if the limiter itself errors. INVOKER (it is called only from the two DEFINER functions), `SET search_path = public`, `REVOKE EXECUTE … FROM PUBLIC, anon, authenticated`. Both RPCs call it, so one preview plus one join uses 2 of the 20 attempts in 10 minutes. That is the same table and window as today (decision 2).

### Lookup: `preview_buddy_invite(p_code text) RETURNS jsonb`

SECURITY DEFINER, `SET search_path = public`, `REVOKE … FROM PUBLIC, anon`, `GRANT … TO authenticated`. Reads only, apart from the meter row.

1. `auth.uid()` is NULL: `RAISE 'unauthenticated'`.
2. Meter over the limit: `RAISE 'too_many_attempts'`. Raising loses nothing here, because the row was not inserted.
3. Read the invite by `upper(p_code)` with no lock.
4. Each of these leaves through a `RETURN NULL`, never a RAISE, so the meter row commits (the reason is in the `accept_invite` comment): no row; any status other than `pending` (except step 6); older than 7 days; own invite (Q2); a block either way.
5. Accepted friendship and shared non-Coach-Max team: `{"state":"already_buddies", …inviter}`.
6. A used invite whose `accepted_by` is the caller and whose pair is complete: also `already_buddies`. The caller already knows this, so a re-tap of their own accepted link says "You're already buddies", not "link doesn't work".
7. Otherwise `{"state":"invite", …inviter}`.

`…inviter` is `"inviter_id"`, `"name"` (`display_name`), `"avatar_id"`, `"avatar_border"`, all of them public columns in the `20261012210000` allowlist. No private column is read.

### Join: `join_buddy_invite(p_code text) RETURNS jsonb`

This replaces `accept_invite` and `create_invite_team` (decision 3). SECURITY DEFINER, `SET search_path = public`, `REVOKE … FROM PUBLIC, anon`, `GRANT … TO authenticated`.

Order, with lock levels (CLAUDE.md Lock order; nothing from L0 to L4 is taken):

```text
 1  caller NULL                         -> RAISE unauthenticated
 2  _invite_attempt_ok() false          -> RAISE too_many_attempts
 3  SELECT id, inviter_id FROM invites WHERE code = upper(p_code)      (no lock)
    no row, or inviter = caller         -> RETURN NULL
 4  pg_advisory_xact_lock(hashtext('chat_pair'), hashtext(pair))      same key as block_buddy and the friendships guard
 5  pg_advisory_xact_lock(hashtext(pair))                             create_buddy_team's key (decision 8)
 6  SELECT status, created_at, accepted_by FROM invites WHERE id = … FOR UPDATE   -- L5
 7  block either way                    -> RETURN NULL
 8  v_buddies := accepted friendship AND shared non-Coach-Max team
 9  status <> 'pending' or older than 7 days:
      accepted_by = caller AND v_buddies -> RETURN already_buddies
      else                               -> RETURN NULL
10  v_buddies                           -> RETURN already_buddies     (invite stays pending)
11  UPDATE invites SET status = CASE WHEN caller onboarding_completed IS TRUE
         THEN 'accepted_existing' ELSE 'accepted' END,                 -- L5 (Q1, option A)
         accepted_by = caller, accepted_at = now()
12  team: shared non-Coach-Max team, else INSERT buddy_teams ('Gym Buddies'), both team_members,
    team_streaks (0, 0, active) RETURNING id                           -- L5 row writes, new rows only
13  friendship (decision 5):
      accepted row       -> keep it
      pending row (either direction) -> DELETE it, INSERT (inviter, caller, 'accepted')
      no row             -> INSERT (inviter, caller, 'accepted')
14  BEGIN PERFORM _send_push(inviter, 'friend_accepted', '{}', 'lavender', 'friends',
        'friend_accepted', v_fid::text, 'friend_' || v_fid, false, caller);
    EXCEPTION WHEN OTHERS THEN RAISE WARNING …; END;                   (decision 6)
15  RETURN done
```

Why this order:
- Step 3 reads without a lock, only to learn the pair. Steps 4 and 5 take the pair locks before the invites row, the order `create_invite_team` and `block_buddy` already use. Step 6 locks the invite and validates it again, so a second tap or a racing block is seen after the wait.
- No function takes the one-key lock and then `chat_pair`. `create_buddy_team` takes only the one-key lock, and `block_buddy` takes `chat_blocker` and then `chat_pair`. Steps 4 and 5 therefore cannot form a cycle. Two invites for the same pair accepted at once queue on step 4, and the second one returns `already_buddies` at step 10.
- `create_buddy_team` is not changed. Step 5 makes the invite path wait for it and see its team at step 12, which gives one team per pair (decision 8). The friend-request path's client-side UPDATE and then `create_buddy_team` is the other order, and the lock on step 5 covers it too.

Why delete and insert in step 13, not UPDATE: an UPDATE from pending to accepted fires `on_friend_accepted`, which pushes the requester. If the caller had sent the request, the caller would get "{inviter} is your buddy now" for their own tap. If the inviter had sent it, an explicit push in step 14 would be a second push. An INSERT with status `accepted` fires neither push trigger (`on_friend_request` is `WHEN status = 'pending'`), so every branch sends exactly one push from step 14, always to the inviter. The bell row of the old `friend_request` push stays, as it does after a decline. The INSERT re-enters the `chat_pair` lock that step 4 already holds and runs the block guard again, which is harmless. The DELETE cannot fail on a reference: the only foreign keys into `friendships` are `chat_messages.friendship_id` (ON DELETE SET NULL) and `chat_reads.friendship_id` (ON DELETE CASCADE), checked on live. A pending pair cannot chat anyway (`send_chat_message` answers `not_buddies`).

`_send_push` queues through `pg_net`, which sends only on commit, so a rolled-back join sends nothing. It fills `{name}` from the sender's `display_name` (`friend_accepted` copy: "{name} is your buddy now. Pick a time and train.", no emoji).

### Return shape for the six sheet states

| Sheet state | Comes from | Value |
|---|---|---|
| invite | preview | `{"state":"invite","inviter_id":…,"name":…,"avatar_id":…,"avatar_border":…}` |
| adding | client only | the join call is running |
| done | join | `{"state":"done","inviter_id":…,"name":…,"avatar_id":…,"avatar_border":…,"team_id":…,"streak_id":…}` |
| already buddies | preview or join | `{"state":"already_buddies","inviter_id":…,"name":…,"avatar_id":…,"avatar_border":…}` |
| link doesn't work | preview or join | `NULL`: unknown, used, expired, own (Q2) or blocked, all the same answer, so a block is never revealed |
| couldn't add | client only | `PostgrestException` containing `too_many_attempts` (rate limited); a network error or timeout (offline); any other server error. Any other error means "try again", never "link doesn't work" |

Errors raised: `unauthenticated`, `too_many_attempts`, and anything unexpected, such as a missing profile row for the foreign key. A raise rolls back the whole join, so no half pair is ever left. That is why the launch retry is no longer needed.

### Reward rule (decision 1)

There is no payout code in either RPC. Payouts stay in `_fulfil_invite_reward`, which runs on the first credited check-in rows. With option A of Q1, a caller who was onboarded at accept time leaves the invite as `accepted_existing`, which `_fulfil_invite_reward` and `preview_checkin_coins` never match. A caller mid-onboarding leaves it `accepted`, and the existing trigger rules apply unchanged (account newer than the invite, 2 check-in days for the inviter's reward, one invitee bonus per account). The check-in copy after "done" inserts `daily_team_checkins` rows, which fire the trigger for the caller, and with this rule it pays nothing for an existing account.

### The rest of the migration

- `SET LOCAL lock_timeout = '3s';`, then `ALTER TABLE public.invites DROP CONSTRAINT invites_status_check, ADD CONSTRAINT invites_status_check CHECK (status IN ('pending','accepted','accepted_existing','expired'));` (option A). This is not a grant or RLS change.
- `DROP FUNCTION public.accept_invite(text); DROP FUNCTION public.create_invite_team(uuid, uuid);` (Q3).
- No table grant or RLS policy changes.
- The header records the "before" md5s above and states that the two dropped bodies are in the rollback file.

## D. Client plan

### Service (`lib/services/invite_service.dart`)

- `static final linkArrived = ValueNotifier<int>(0)`. `storeCodeFromLink` and `readInstallReferrerOnce` bump it after a store. This follows the `NotificationService.tabRequest` pattern that `home_shell.dart:57,65-67` already listens to.
- `previewInvite(code)` and `joinInvite(code)` each call their RPC once and map the answer to one `InviteSheetState` (invite / done / alreadyBuddies / linkDead / couldNotAdd) plus the inviter fields. This is a pure classifier like `classifyAccept`, so it can be tested without Supabase.
- `redeem` (onboarding Join) makes one `join_buddy_invite` call. `done` and `already_buddies` map to `paired`, NULL to `invalid`, `too_many_attempts` to `rateLimited`, and everything else to `offline`. `InviteRedeemResult`, `BuddyDeps` and the buddy step stay as they are, so the onboarding UI does not change.
- Delete `discardPendingIfOnboarded`, `createTeamWithRetry`, `rememberTeamRetry`, `retryPendingTeam`, `_createTeam` and `_pendingTeamKey`. Remove the `main.dart:148` call. Live has 0 accepted invites with no team, so no phone needs the retry, and a leftover `pending_invite_team` key just sits unused.
- `classifyAccept` goes, replaced by the new classifier.

### Where the sheet shows

All three cases go through one method on `_HomeScreenState` (`lib/home/home_shell.dart`), `_offerPendingInvite()`, which is called from the existing post-frame callback (`:65-68`) and from a `linkArrived` listener (added in `initState`, removed in `dispose`):

| Case | Path |
|---|---|
| Cold start from a link, finished account | `getInitialLink` stores the code. AuthWrapper shows Home. The post-frame check finds the code, or, if the link resolves after the first frame, `linkArrived` fires. |
| Login | `login_screen.dart:210` no longer discards. `_afterSignIn` pushes `HomeScreen`, whose post-frame check finds the code. |
| Home already open | `uriLinkStream` leads to `storeCodeFromLink` and then `linkArrived`. |
| Reinstall from a link (Play referrer) | `readInstallReferrerOnce` stores the code and bumps `linkArrived`. The person signs in to their existing account and Home shows the sheet. |

`_offerPendingInvite`: return at once if `_inviteBusy` is set. Otherwise set `_inviteBusy = true` **before the first await** (the code read), so a cold start where the post-frame check and `linkArrived` both fire before the preview answers opens one sheet, not two. Then read the code (clear the flag and return if there is none), run `previewInvite`, and open the sheet in the state it gave (invite, already buddies, link doesn't work or couldn't add). The flag is cleared when the sheet closes, in a `finally`. The sheet's Try again repeats the call that failed.

Unfinished accounts never see Home, so their code still waits for the buddy step, as today. Home can appear from the saved flag before the status read answers (`main.dart:224-237`), but that flag is saved only after a definite complete for the same user, and `onboarding_completed` never goes back to false. The server makes its own reward decision from the profile row at step 11, so a sheet shown early cannot pay wrongly. No extra gate is needed.

### How the code survives sign-in

It is in SharedPreferences, which outlives the process and the login screen. With the two discard lines gone, only these clear it: `onAuthEvent(signedOut)` (a code belongs to whoever was about to sign in, not the next account on the phone), the buddy step (as today), and the sheet. A signed-out person who opens a link and then signs up goes through onboarding and the buddy step uses the code. A signed-out person who logs in to a finished account gets the sheet on Home.

### Clearing

When the sheet closes, in any state including Not now, clear the stored code only if it still equals the code this sheet handled. That is the compare-and-clear `redeem` already uses at `:148-149`. Then check once more for a newer code that arrived while the sheet was open.

### After "done"

1. Show "done" straight away. Nothing after this point can change the sheet's state.
2. `await TeamSyncService().syncAllTeamsCheckIns()` (`submit_checkin`), then `markStale({AppTab.dashboard, AppTab.friends, AppTab.profile})`. That is the order `friend_service.dart:158-163` uses after `create_buddy_team`. One call covers both people: `submit_checkin` copies every non-Coach-Max member's real check-in for their own local today onto each shared team that lacks it, pays nothing for a copy, and silences the buddy push (`app.checkin_copy`). Its `credited` answer counts only the caller's rows, so `not_checked_in_today` is normal even when the inviter's row was copied, and the sheet ignores the answer.
3. If the sync fails (offline), the dashboard repairs it the next time it loads on the same day: `dashboard_page.dart:3057` runs `_syncTeamCheckIns` on every load, and `markStale` causes that load. A sync on a later day copies nothing for the past day. That is the same limit as the friend-request path.
4. The copy must stay out of `join_buddy_invite`. `submit_checkin` runs `_credit_checkin` (L2 to L4), and every row it writes fires `_fulfil_invite_reward`, which takes `invites FOR UPDATE` (L5). Inside the join, which already holds the invite at L5, that would be L5 before L2, a lock reorder in the NEVER tier that G0 fails. Keeping it as a separate client call also leaves `submit_checkin` unchanged, so its G0.2 pin holds.
5. No second push to the inviter from the copy: `notify_streak_update` pushes only at streaks of 7, 14, 30, 50 and 100, and a new team is at 0 or 1.

### Files

`lib/services/invite_service.dart`, `lib/home/home_shell.dart`, `lib/main.dart` (lines 148 and 241-242), `lib/login_screen.dart` (line 210), and a new `lib/widgets/buddy_invite_sheet.dart` (UI, after Q4). The sheet uses `AppColors`, puts the orange colour only on Add buddy (the primary CTA), shows no emoji, and opens with `showModalBottomSheet`, as `buddy_profile_sheet.dart:59` does.

## E. Tests

### New

SQL, `dev/chat/join_buddy_invite_test.sql`, rolled back, run with `dev/hygiene/suite/run.sh --with supabase/migrations/20261217120000_join_buddy_invite.sql` style inlining:
1. Unknown, used, expired, own and blocked (each direction): both RPCs return NULL, and the meter row is counted. A 21st call in 10 minutes raises `too_many_attempts`.
2. Preview: `invite` for a live code, with only the four public fields; `already_buddies` when the pair is complete.
3. Join by an existing account (`onboarding_completed` true): `done`; invite `accepted_existing`; one team, two members and one active streak; one accepted friendship; one `_send_push` queued to the inviter with the caller as sender.
4. Join by an account mid-onboarding: invite `accepted`.
5. A pending request from the inviter, and one from the caller: after the join there is one accepted row; no `friend_accepted` push to the caller; exactly one push to the inviter.
6. Half states: an accepted friendship with no team gets a team; a team with a pending friendship gets the friendship accepted. Both answer `done`.
7. Already buddies: `already_buddies`, the invite stays `pending`, and no push. A re-tap of the caller's own accepted link: `already_buddies`.
8. Reward: after `submit_checkin` and a Finish, an existing account (including one created after the link was made) has no `invite_bonus` and the inviter has no `invite_reward`. The mid-onboarding account gets the 20 coins on its first credited day, as G6.2 does today. `preview_checkin_coins` agrees with both.
9. Race: `join_buddy_invite` and `create_buddy_team` for the same pair, and two joins of two different codes for the same pair, each end with one team. This one cannot run before apply. Two sessions cannot both see a function that exists only inside a rolled-back transaction, and the kit (`dev/hygiene/07_race/`) runs COMMITTED sessions on the fixture accounts (onboard_check1 and 2), with seed, verify and cleanup files. It is therefore a separate post-apply round that writes on live: one invite, one team, one friendship, and one bell row and push to a fixture account, all removed by the cleanup file. It is ASK FIRST like the 07 rounds, and the owner may skip it. Before apply, the lock order is covered by reading the body: the G0 lock-order check, plus the reasoning in C.
10. Grants: anon cannot execute either RPC; authenticated can; nobody can execute `_invite_attempt_ok`; `search_path` is `public`; `accept_invite` and `create_invite_team` are gone.

Suite edits in the same branch:
- `economy_suite.sql:447,456` (G0.1): remove `create_invite_team`. Do **not** add `join_buddy_invite`: it pays nothing and is not in the Lock order table, and listing it among the credit-path functions would put it under the NEVER rule that live calls run only inside rolled-back transactions, which would block the race round in test 9. Its ACL, DEFINER and search_path are pinned by test 10 and G9.12 instead.
- `economy_suite.sql:808-832` (G6.1, G6.5, G6.6): insert `pending` invites and call `join_buddy_invite` as the invitee. G6.1 sets the fixture's `onboarding_completed` to false first (inside the rolled-back block). G6.6 keeps "account older than the link" and gains "existing account newer than the link: not paid".
- `rate_suite.sql:114-121` (R1.5, R1.6): one `join_buddy_invite` call at the request cap.
- `grants_fresh.sql:200` (G9.12): add the two new names. It looks names up in `pg_proc`, so the dropped ones need no edit.

Dart:
- `test/invite_service_test.dart`: the classifier (each RPC answer to each sheet state); `redeem` makes one `join_buddy_invite` call and maps all five answers; `storeCodeFromLink` and the referrer bump `linkArrived`; compare-and-clear keeps a newer code.
- `test/buddy_invite_sheet_test.dart` (after Q4): each of the six states renders; Not now clears the code; Add buddy shows adding, then done, and calls the sync once; a failed sync still shows done; a second link while the sheet is open does not open a second sheet; the post-frame check and a `linkArrived` bump fired together before the preview answers open one sheet and call the preview once (the `_inviteBusy` flag).
- The `onSignedIn` fake in `test/startup_gate_test.dart` needs no change, because `AuthWrapperDeps` stays.

### What breaks in the existing 1335 tests

Run `flutter test` before and after. These are the tests I expect to change; no others call the code that changes:
- `test/invite_service_test.dart:51-87` `classifyAccept` (5 tests): rewritten for the new classifier.
- `:95-120` `createTeamWithRetry` (3) and `:122-153` team retry at launch (3): deleted with the code.
- `:208-215` "is discarded for a finished account only" (1): deleted with `discardPendingIfOnboarded`.
- `:241-290` redeem group (5): rewritten for one call.
- `test/stale_marks_test.dart:18-38` "invite redeem" (2): `teamMade: false` no longer exists. It becomes "marks the three tabs on paired; marks nothing on invalid".
- `test/buddy_step_test.dart` (22), `test/startup_gate_test.dart` and `test/resume_ux_test.dart`: they use fakes of `BuddyDeps`, `ResumeReads` and `AuthWrapperDeps`, which do not change, so nothing should break.
- No test pumps `HomeScreen` or `LoginScreen` (grep for `HomeScreen(` and `LoginScreen` under `test/` finds none), so the new listener breaks no widget test.

So expect about 19 tests changed or deleted and the new ones added. The count will not stay at 1335.

## F. Live-change process

1. **Branch.** Name it in the build prompt (suggested: `feat/invite-existing-user`), created from `main` in the main folder. No worktree. (FREE)
2. **Before writing the migration.** Read `pg_get_functiondef` and the md5 for `accept_invite`, `create_invite_team`, `create_buddy_team`, `_fulfil_invite_reward`, `_send_push` and `submit_checkin`, plus `pg_get_constraintdef` for `invites_status_check`. Compare them with section B. If any hash moved, stop and re-read. Save the full texts to `dev/chat/join_buddy_invite_live_before.sql`. That file is the "dump" for the rollback, made with read-only queries. (FREE.) A full `supabase db dump --linked` is not in FREE; ask first if you want it as well.
3. **Write** the migration, the rollback `dev/rollback_20261217120000.sql`, and the test `dev/chat/join_buddy_invite_test.sql`. The rollback drops the two new RPCs and the helper; recreates `accept_invite` and `create_invite_team` from the saved live texts with their `REVOKE`/`GRANT` lines; sets any `accepted_existing` rows to `expired` (not to `accepted`, which would make them payable; the team and friendship stay); and restores the old CHECK.
4. **Test before apply, all rolled back.** There is no local database (`db reset` fails, see CLAUDE.md Migrations). "Local test" here means files from this repo run against the linked project inside transactions that end in `ROLLBACK`, as `run.sh` does.
   - `dev/hygiene/suite/run.sh --with supabase/migrations/20261217120000_join_buddy_invite.sql`: every suite at 0 FAIL, including G0 lock order and the edited G0.1, G6 and R1 checks.
   - The new test file with the migration inlined: all PASS.
   - A rollback rehearsal in one transaction: the migration, then the rollback, then `md5(pg_get_functiondef)` of the two restored functions equals the "before" hashes, the CHECK equals the old text, and `ROLLBACK`. Run whole files, never extracts.
   - Permissions in a clean session: a fresh `SET ROLE authenticated` call, not after a privileged call in the same session (plan cache).
5. **App.** Run `flutter analyze && flutter test`; both green. Commit locally with `git commit -F <file>` (subject: one plain sentence). (FREE)
6. **Dry run.** `supabase db push --dry-run` must list only `20261217120000_join_buddy_invite.sql`. (FREE)
7. **ASK FIRST: apply.** Once the owner says yes to that file:
   ```bash
   supabase db query --linked -f supabase/migrations/20261217120000_join_buddy_invite.sql
   ```
   ```bash
   supabase migration repair --status applied 20261217120000
   ```
   No edge function deploy is needed, because `friend_accepted` already exists in `send-notification`.
8. **Verify on live** (read-only): the new functions' md5s match the file; `has_function_privilege` gives anon false and authenticated true; the old two are absent; the constraint text is right; `supabase migration list` shows local and remote matching; and `run.sh` (rolled back) on live is 0 FAIL.
8b. **Optional race round (ASK FIRST, committed on fixture accounts):** test 9 with its seed, the two sessions, verify and cleanup, as the 07 rounds were run.
9. **Build and install in the same sitting** (Q3): `flutter build apk --release`, archive `build/symbols` as `dev/release_build.md` says, and the owner installs it.
10. **Phone check** (owner, with a second, test account as inviter):
    - Cold start from a link, Add buddy: done; Friends shows the buddy; the streak card shows today's check-ins for both.
    - Signed out, open the link, log in: the sheet appears on Home.
    - App open, tap the link from a chat app: the sheet appears.
    - The same link again: "You're already buddies". A used link from someone else: "link doesn't work".
    - Airplane mode, Add buddy: "couldn't add", then Try again works.
    - The inviter gets one "{name} is your buddy now" push.
    - With a pending request in either direction first: one buddy and one push.
    - Coins: no invite bonus for the existing account after its next check-in.
11. **Merge to `main`**: ASK FIRST; the owner merges. No `git push` (NEVER).
