# Buddies tab in the mountain world: approved design (29 Dec 2026)

Numbers are dp on the owner's phone, 376 x 835, status bar included. Space moves in steps of 8.
The mountain drawings are in 412-wide units, scaled to the screen width, like MountainScene.

## Colours
Scene: SceneColors as on Home. New colours go in lib/home/scene_colors.dart.
Panel and all other Buddies screens (always midnight, on every skin):
page 0C1322 | panel 111A2B | card 1C2840 | text F8E7C9 | soft text D6E5DC | muted AAB9D4
track black 34 % | selected tab F8E7C9 with text 111827 | line F8E7C9 14 %
unread dot 16A34A | request badge F87171 | accept 10B981 with text 06281D | danger text F87171
Panel when up, as used: 111A2B 82 %, card 1C2840 80 %, no blur. Decided by test on the Pixel 7a, 30 Dec 2026: blur
missed more frames while dragging (4.1 % of them against 2.4 %). Scrolling the list went the other way (0.5 % against 1.4 %).
Panel glass, not used (kBuddiesGlass in lib/home/scene_colors.dart is off), only when up: panel 111A2B 38 %, card 1E2B46 50 %, track 060A16 40 %,
muted D3DCEE, blur 6, saturation 1.5, 1 dp top border F8E7C9 20 %.

## Sky
By the phone's clock, same as Home: SceneSky.at. No dawn sky on Buddies.
With more than 50 buddies their stars stay visible in daytime.

## How many buddies, which scene (Coach Max is not counted)
1 to 5: tents, one each. 6 to 15: camp (5 big named tents in front, small tents behind).
16 to 50: village (the same 5 tents, houses behind). 51 to 1000: stars. Over 1000: Milky Way.
Lit in the buddy's ring colour = checked in today. Dark = not yet.
Names only on the 5 (12 medium, centred under the tent or star, one line with "…", lit F8E7C9, dark C3D3CA,
soft dark shadow). In the few scene every tent has its name.
On a break today (added 29 Dec 2026): the small shield of the chat row (12, 4 after the name) beside the name under
the tent or star. A long name is cut, the shield never. The tent stays dark and the headline count does not change.
Who has checked in after all is lit, without the shield. Screen reader: "Sam is on a break today."
Places (added 29 Dec 2026): the five as above, everybody else ordered by id, so no message and no streak moves a tent,
house or star. Names go under the stars, never beside them.

### Corrections after the phone check, 29 Dec 2026 (these win over the lines above and the comments in the shapes file)
The numbers are in lib/home/buddy_mock_data.dart, generated from the mockup.
Camp: the small tents fill kCampSlots in the order of kCampFill, so the first one stands near the middle.
Village: at most 35 houses, kHouseSlots in the order of kHouseFill. No fourth back row.
Stars: a crowd, not a count. At most 55 small ones besides the five, on kStarSlots only, no random places. The mockup
has 35 lit (halo in the ring colour of somebody who is in) and 20 dots.
Room for everybody (35 houses, 55 stars): one each. More: all places, split in the same share as in and not in, at least
one of each if both exist; the first places are the lit ones. The headline and the screen reader give the real numbers.
Milky Way: the five, their constellation and the dust of kMockDust. No star or dot for anybody else.
Warm band, stars and Milky Way: the ellipse turned -23 degrees round (206,314), opacity .35 for stars, .8 for Milky Way.
Night sky on Buddies: 040B12, 0A2430 at .6, 1D5560, over a height of 470. The other hours as Home.
Small sky stars (kMockSkyStars) with no buddies, few, camp and village: all at night, 45 % in the evening, none by day.
None over 50 buddies.
The halo of a name or shield is a blurred layer, not a text shadow: the phone's renderer (Impeller) leaves the shadow of a
single character behind where it first was. Check: flutter test --enable-impeller test/buddies_scene_test.dart
For step 8: Home's streak number and the Buddies headline still use text shadows, so a number of one digit could do the
same when it moves. Not tested; left alone on purpose.

Preview for a phone check: build with --dart-define=BUDDIES_PREVIEW=true and tap the headline (made-up buddies on the
scene only; not in a normal build).

## Headline
Header: the shared AppHeader as it is (avatar, coins, level bar), buttons: search, add (with request badge).
At y 128: "Your buddies today" (16, soft). At y 158: the number (72, extra bold, letter spacing -3)
and "of 15 are in" (22, soft) on one baseline. Both fade out when the panel goes up.

## Panel
Corrected with the owner on 29 and 30 Dec 2026 (step 4).
Rest top y 446. Opens to just under the header, never over it (about y 145 on the owner's phone). Radius 28. Shadow above.
At rest it is solid and turns see-through as it opens; the headline fades out at the same time.
380 ms, cubic (.22, 1, .36, 1), for the handle, the tabs and the back button. Let go of the list while dragging, the
sheet snaps at a constant speed (Flutter's own). Reduced motion: it jumps.
Handle 40 x 4 in a 24 high button over the full width that also opens and closes it: the owner's exception to 48 dp.
Drag up opens. The list scrolls only when up. Dragging down at the top of the list closes it. Back closes it.
At rest, pulling down on the scene or the list refreshes. Closing the panel never does.
Tabs "Chats" and "Unread": 48 high, radius 20, in a track of black 34 % with 4 padding and radius 24, side margin 16.
A green dot on Unread when something is unread. No counts, no favourites, no stars.
Rows: 64 high (more only for large text), gap 8, side margin 16, padding 12, radius 20, no border, avatar 40, name 16
bold, second line 12 muted ("New message" when unread, else "Tap to chat"), green dot after an unread name, streak
inside the pair ring (44) at the right.
Row background: 1C2840 under a left-to-right wash of the buddy's ring colour (alpha 0x33) fading out at 60 %.
Coach Max: the same card, plain.
Chats = the 15 most recent: unread, newest message, last trained together, name. Then Coach Max, then Invite.
Unread = everybody with an unread message, in the same order. Empty: "No unread messages."
Kept from today's app: the "streak at risk" chip and the break shield on a row.
No buddies: no handle, no tabs, and the panel stands still.
Bottom padding clears the floating nav bar.
Search (step 5, corrected with the owner on 30 Dec 2026): under the tabs, only when up. 48 high, side margin 16,
8 below, radius 24, black 34 % like the tab track, search icon 20, 12 gap, 16 padding, a clear button once there is
text. "Search all 15 buddies", with one buddy "Search your buddy". The header's search button opens the panel and focuses it.
It matches display name and username over all buddies, capitals and extra spaces aside. Results replace the list, Coach
Max and Invite, in the order of Chats; the tabs stay. No match: "No buddy with that
name." A result outside the 15: "Not in your recent 15 · tap to chat", but "New message" when unread, and without the "streak at risk" chip.
Closing the panel clears it. Back from a chat it is still there, without the keyboard.
The keyboard lies over the page: scene and panel stay where they are, and the list ends above it.
Chosen while building, in the build that passed the phone check of 30 Dec 2026: 8 above the field; a tap on a tab ends the search; scrolling the
results puts the keyboard away.

## Other screens
Add buddies (step 6, corrected with the owner on 30 Dec 2026): page = the night picture (`MidnightBackground`, 2 Jan 2027). Back + "Add buddies" (24, extra bold).
Search field "Search by username...": 56 high, radius 28, 1C2840, padding 20 at the sides, 12 gap after the icon.
Cards: 1C2840, radius 20, padding 16. "Buddy requests" with the count in an orange circle EA580C, dark text.
Request card: "Wants to be your gym buddy" under the name; Accept (10B981, text 06281D) and Decline (cream outline)
side by side, 48 high. No requests: a card "No pending requests", or what came of the last accept or decline, with
"Search above to add a buddy". 24 under it the card "Not on Gym Buddy yet?", "Send them a link and build a streak
together", with an orange "Invite a buddy", 56 high, full width. Not there while searching.
Search (corrected with the owner later on 30 Dec 2026): one person by the whole username; capitals, spaces around it and a
leading @ do not matter. Looks 400 ms after the last letter, with the spinner until then. Nobody: "No user found",
"Search by exact username". It asks search_usernames, 60 searches in 10 minutes.
Results: card with name, @username, level and "Add" (F8E7C9, text 111827) or "Requested" (cream 14 %, cream text), both
48 high and at least 96 wide. "Requested" is only for whom you asked while the page is open, or who turns out to be
asked already: the search does not say. Orange here is the count and the invite, nothing else.
Dialogs (remove a buddy, decline a request): the words as before, card 1C2840, radius 20, buttons 48 high.
Chat (step 7, corrected with the owner on 30 Dec 2026): page = the night picture (`MidnightBackground`, 2 Jan 2027). Top and bottom bar 111A2B 82 % with a cream 12 % line
between bar and messages; messages do not scroll under them. The "24 h" pill 1C2840 80 %, no border.
Bubbles at most 78 % wide: theirs 1C2840, corners 20/20/20/6; mine F8E7C9 with text 111827, corners 20/20/6/20 (top left,
top right, bottom right, bottom left). Time 12 muted under them; ticks muted for sent, 34D399 for seen. Failed: a border F87171.
"Checked in" card and invite card: 1C2840, radius 20, border cream 14 %. Invite card 264 wide, padding 16, "WORKOUT INVITE"
FBBF24, Join 10B981 with text 06281D, Can't and Can't make it a cream outline, 48 high.
"Both in. Streak is now N": a pill 1C2840 with a border of cream 20 %. The other lines and the tip: 1C2840, no border.
Composer: plus 48, round, 1C2840, border cream 20 %; field 48 high, radius 24, 1C2840; send 48, round, F8E7C9, and 1C2840 with
a muted arrow while there is nothing to send. No orange in the chat.
Chat options: the sheet and rows of the hold sheet, with icons: View profile, Invite to workout, Mute notifications with its
three choices, line, then Report a message, Block and Remove buddy in F87171. No longer buddies: no invite, mute or remove.
Report and block dialogs: the words as before, card 1C2840, radius 20, buttons 48 high.
Hold a chat row: name and streak ("14 day streak"; none while it is not known), then Message, Invite to workout, View
profile, Remove buddy, each with its small line. 111A2B, radius 28 at the top, handle 40 x 4, scrim black 62 %, rows at
least 56 high. No orange.
No buddies: the scene with one lit tent (mine) and one dashed empty tent, then the words, buttons and
requests row the app already has.
Loading: grey shapes of the headline, the handle, the tabs and the rows, each where it will be; no tents. Only while it
is not known whether there are buddies, so not on the way back from Add buddies.
The first load failed and nothing is saved: "Couldn't load your buddies", "Check your internet and try again.", a cream
"Try again" 56 high; no headline, no tents. A later load that fails keeps what is shown.
