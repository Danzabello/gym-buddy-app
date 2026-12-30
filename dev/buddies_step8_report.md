# Buddies step 8: spec comparison and review findings (30 Dec 2026)

Branch feat/buddies-mountain, compared with dev/buddies_mountain_spec.md and with main. The owner's phone check passed.

## Spec comparison

Read section by section against the code. "Same" means every number, colour and word in that section matches,
apart from the differences in the list under the table.

| Section of the spec | Result |
|---|---|
| Colours (page, panel, card, texts, track, tab, dot, badge, accept, danger, panel up) | Same, badge fixed in this step (D1) |
| Panel glass, not used | Same, off (kBuddiesGlass) |
| Sky, night colours, small stars, daytime stars over 50 buddies | Same |
| Which scene at how many buddies, named five, order of the rest | Same |
| Names, break shield | D3 |
| Camp, village, stars, Milky Way, warm band | Same |
| Headline | D2, D4, D5 |
| Panel, handle, tabs, moves, reduced motion | Same |
| Rows | D6 |
| Chats, Unread, order, empty words, chip, Coach Max | D7 |
| Search in the panel | Same |
| Add buddies, search by username, dialogs | D8 |
| Chat, chat options, invite card, composer | D9 |
| Hold sheet | Same |
| No buddies | D10 |
| Loading, first load failed | D11 |

### Differences

- **D1, badge.** It took the skin's red. It is now F87171 on every skin, as in the spec. Its thin border still takes the
  skin's page colour, as on main, so on Signal Blue it is a light ring on the night scene. The spec does not name a border.
- **D2, headline place.** Spec: y 128 and 158. App: right under the header, 145 and 175 on the owner's phone.
  Owner decision of 29 Dec, because 128 overlaps the level row.
- **D3, names at large text.** They stop growing at 1.3x, or five names would run into each other. Not in the spec.
- **D4, words for the screen reader.** "11 of 15 buddies are in today.", then each named tent. The prompt says "are in".
- **D5, headline shadows.** Still text shadows, as the spec says ("left alone on purpose"). Tested now: a one-digit number
  leaves nothing behind, also with the phone's renderer (Impeller).
- **D6, row padding.** Spec: 12. App: 12 at the sides, 10 above and below. A 44 ring in a 64 row leaves only 10.
- **D7, not known who is in.** New in this step, not in the spec: names only, no tents, headline, rings or chip.
- **D8, failed search and failed answer.** New in this step, not in the spec: the card "Couldn't search" with "Try again",
  and a message when an accept or decline failed.
- **D9, chat ring.** New in this step: no ring in the chat's header while it is not known who is in.
- **D10, no buddies.** "Invite a buddy" is 54 high there and 56 on Add buddies. The spec keeps "the words, buttons and
  requests row the app already has".
- **D11, page on its side.** No tents, headline or handle fit there; the list does, and the count is still read out.
  Accepted by the owner in the step 8 plan.

## Review findings (separate read-only reviewer on Sonnet)

No high-severity finding. Each was checked in the code; 1 to 4 were first shown by a failing test.

| # | Severity | Finding | What was done |
|---|---|---|---|
| 1 | Medium | A buddy added since the last good load was drawn as "not in" when the next read failed, also after a start without internet | Fixed, tested |
| 2 | Medium | After removing or blocking the last buddy, they came back on a start without internet, for up to 3 days | Fixed, tested |
| 3 | Low | Tab built before midnight but first seen after it, without internet: yesterday's check-ins shown as today's | Fixed, tested |
| 4 | Low | One failed read of the requests cleared the badge (also on main) | Fixed, tested |
| 5 | Low | Add buddies opened without internet says "No pending requests" (also on main) | Open: needs approved words |
| 6 | Low | After 60 searches in 10 minutes it says "No user found" | Open: the spec has that text; needs approved words |
| 7 | Low | Nothing uses lib/services/nudge_service.dart any more | Kept, owner decision |
| 8 | Low | The schedule sheet says "friends available", "Add Friends", "Search friends...", "No friends found" (also on main) | Open: "never friend" and "Home looks as before" contradict each other here |
| 9 | Low | The contrast test for names drew its own copy of the soft shadow, not the app's | Fixed: it now measures what the app paints |

Migrations on the branch: nothing found.

Found by Claude itself:

- "Invite a buddy" under the list was not read out as a button. Fixed, tested.
- A reload could run on a page that is already gone (signed out with Add buddies open). A one-line guard is in. The case did
  not fail in a test, so it is a precaution, not a proven bug, and no test covers it.

## Contrast

Lowest value for each kind of text, in the four skies and three skins: panel text 5.2, request badge 6.4, names 4.77.
Two single pixels are lower, and the tests leave one pixel per text out for that reason:

- the XP text of the header at night, 3.51, where a small star of the sky touches one letter
- one name over the stars (51 or more buddies), 3.69 to 4.17 for somebody who is not in, where a line touches one letter

The text stays readable. The catch: a new fault of exactly one pixel on another text would not be noticed.
