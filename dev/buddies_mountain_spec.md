# Buddies tab in the mountain world: approved design (29 Dec 2026)

Numbers are dp on the owner's phone, 376 x 835, status bar included. Space moves in steps of 8.
The mountain drawings are in 412-wide units, scaled to the screen width, like MountainScene.

## Colours
Scene: SceneColors as on Home. New colours go in lib/home/scene_colors.dart.
Panel and all other Buddies screens (always midnight, on every skin):
page 0C1322 | panel 111A2B | card 1C2840 | text F8E7C9 | soft text D6E5DC | muted AAB9D4
track black 34 % | selected tab F8E7C9 with text 111827 | line F8E7C9 14 %
unread dot 16A34A | request badge F87171 | accept 10B981 with text 06281D | danger text F87171
Panel glass, ONLY when swiped up: panel 111A2B 38 %, card 1E2B46 50 %, track 060A16 40 %,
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
Rest top y 446. Up top y 128 (keep it clear of the header on other sizes). Radius 28. Shadow above.
380 ms, cubic (.22, 1, .36, 1). Handle 40 x 4 in a 24 high button that also opens and closes it.
Drag up opens. The list scrolls only when up. Dragging down at the top of the list closes it. Back closes it.
Tabs "Chats" and "Unread", 48 high, side margin 16, in a rounded track. A green dot on Unread when
something is unread. No counts, no favourites, no stars.
Search field (48 high, "Search all 15 buddies") only when up.
Rows: 64 high, gap 8, radius 20, avatar 40, name bold, second line 12 muted ("New message" or "Tap to chat"),
green dot after an unread name, streak inside the pair ring at the right.
Row background: a left-to-right wash of the buddy's ring colour (alpha 0x33) fading out at 60 %.
Chats = the 15 most recent, unread first. Coach Max, then Invite, at the end of Chats.
Unread empty: "No unread messages." Search with no match: "No buddy with that name."
A search result outside the 15 reads "Not in your recent 15 · tap to chat".
Kept from today's app: the "streak at risk" chip and the break shield on a row.
Bottom padding clears the floating nav bar.

## Other screens
Add buddies: back + "Add buddies"; search field 56 high "Search by username..."; "Buddy requests" with
count; request card with Accept and Decline (48 high); "Not on Gym Buddy yet?" card with an orange
"Invite a buddy". Results: card with name, level and "Add" / "Requested".
Chat: top bar 111A2B 82 %; my bubble F8E7C9 with text 111827; their bubble 1C2840; system and check-in
cards 1C2840; composer: round plus, 48 high field 1C2840, round send F8E7C9.
Chat options: View profile, Invite to workout, Mute notifications, line, Report a message, Block, Remove buddy.
Hold a chat row: name and streak, then Message, Invite to workout, View profile, Remove buddy.
No buddies: the scene with one lit tent (mine) and one dashed empty tent, then the words, buttons and
requests row the app already has.
