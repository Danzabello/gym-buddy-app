# New Home: approved design (28 Dec 2026)

The scene's sizes are dp on a 412 x 915 screen. The layout's are for 376 x 835, what the owner's Pixel 7a gives apps (29 Dec 2026). Space moves in steps of 8. Side margin 24.
Text sizes: 80, 24, 16, 12 only. Font: the app's own.

## Colours (fixed; the scene is always night, only its sky follows the clock)
cream F8E7C9 (main text) | soft text D6E5DC | faint text 9DB5A9 | dark text on buttons 111827
sheet 113229 | disc 245A41 to 163828 | nameplate 12392E | faint line: cream at 24 %
glass card: 103026 at 52 %, 1 dp border cream at 16 %, radius 24, blur 18
  used without blur, 103026 at 80 %: blur missed more frames on the Pixel 7a (decided by test, 29 Dec 2026)
  bright top edge: 1 px inset, white at 14 % | soft shadow: 0 8 24, black at 28 %, outside the card only (added 29 Dec 2026)
Check In: gradient ED7130 to EA580C | Checked In: 10B981
Text on the bare scene has a dark halo, 050E0C: twice at blur 4, once at 8, once at 12 (added 29 Dec 2026).
Ring halves: my half on the left in my own ring colour, buddy on the right in theirs. Not in yet: cream at 24 %.

## Scene (behind everything, viewBox 412 x 915, stretched to fill the width)
Sky, top 540, by the phone's own clock (approved 29 Dec 2026). It switches at once, without a fade: within a minute while Home is open, straight away on a return to the app. Nothing loads for it.
- morning 06:00 to 11:59: gradient 0C2434, 1A4A5E at 55 %, 4E8C86, no stars
- afternoon 12:00 to 16:59: gradient 0A2A36, 155257 at 55 %, 6E9470, no stars
- evening 17:00 to 20:59: gradient 140F1C, 3A2434 at 55 %, 8C5238, each star at 45 % of its own strength
- night 21:00 to 05:59: gradient 050E0C, 0B231E at 55 %, 1C4A40, all stars
Dawn sky (only when both are in, instead of the sky above, the same at any hour and with all stars): 0A2422, 1B5247 at 56 %, 8FB58A at 84 %, FBE3A6.
Stars (cream, x y r opacity): 38 150 1.2 .7 | 318 160 1.4 .8 | 366 214 1 .6 | 270 206 1 .5 | 246 142 1 .5 | 390 148 1 .5 | 342 284 1.2 .6 | 296 250 1 .4 | 20 300 1.1 .5
Far ridge, 1B5044: M0 438L34 410L70 366L104 408L134 432L176 468L206 480L240 462L282 424L316 396L346 346L380 394L412 420V640H0Z
Snow, cream at 75 %: M70 366L56 383L66 390L73 384L82 392L87 387Z and M346 346L333 368L343 376L351 368L361 378L364 371Z
Left peak light (my colour, 55 %): M70 366L104 408L134 432L176 468L120 462L92 430Z
Right peak light (buddy colour, 55 %): M346 346L316 396L282 424L240 462L298 456L330 416Z
Small pine trees, 0F332A, along the far ridge between y 420 and 500, denser at both sides.
Mist: 9FD8C4, y 410 to 510, up to 20 %.
Near hill, gradient 0F332A, 081C16, 050F0C: M0 480L48 456L96 478L150 500L206 506L262 496L322 470L370 452L412 476V915H0Z
Lower hills: M0 590L90 556L190 604L300 562L412 600V915H0Z 164438 at 70 % | M0 700L120 654L240 712L340 668L412 694V915H0Z 0C2B23 | M0 810L100 770L220 822L330 778L412 806V915H0Z 071C16
Light that follows check-ins, soft round glows that fade in over 0.9 s: I am in: my colour, centre 142 404, radius 250. Buddy in: their colour, centre 270 404, radius 250. Both in: warm light FFF4D6 to FBE3A6, centre 206 440, radius 200, plus the dawn sky.
Two low lights on the hills (added 29 Dec 2026): I am in: my colour, centre 70 610, radius 170. Buddy in: their colour, centre 342 610, radius 170.

## Layout, from the top (sizes of 29 Dec 2026)
All y values are from the top of a 376 x 835 screen, status bar (41) included. The code uses the safe area and the gaps, never these positions.
The header's own box ends at 145 and the nav bar starts at 749 on that screen (measured).
1. Header as it is today (avatar, coins, level bar), from y 41. Right side: the climb button, then the bell. The filter button leaves the header.
   Climb button: 48 high pill with two overlapping 32 dp faces of my first two buddies, each with their ring colour. Label "Your climb".
2. Number at 145: the streak, 80 bold cream on a 72 line, then "day streak" 24 beside it on the same line. Left aligned at 24.
3. Ring at 229: 200 across, centred, stroke as today scaled up. Inside: a disc and the face, scaled with it (196 and 164 in a ring of 224). The favourite star stays at the top right, as today.
   My half is on the left. Coach Max's half is 67E8F9, the colour of his light.
   The buddies before and after: 64 across, fully on screen, 12 from each edge, centred on the ring's height, 75 % visible. Swipe or tap to change. Coach Max at the side keeps a small AI tag.
   Nameplate: 36 high pill over the bottom edge of the ring, 14 below it. Name in 16 bold, one line, cut with "…", at most 280 wide. A tick when the buddy is in. A small shield instead of the tick when the buddy is on a break. Coach Max shows his AI tag. Nickname wins over name.
   Time left after the name, for example "Smoke One · 3 h left", and minutes in the last hour. It shows while the streak is above 0 and one of the two still needs to check in today; someone on a break does not need to, and Coach Max never does. Only I am missing: down to my midnight. Only my buddy: to theirs. Both: the sooner one. It opens at 18:00 for whoever the countdown is for.
4. Calendar card (glass) at 462, 128 high. See Calendar.
5. Two glass boxes at 606, 56 high, radius 20, 16 apart, 156 wide each: workout on the left, Coach Max on the right. See The two boxes.
6. Check In at 678, 64 high, full width, radius 24, 24 bold. One of: "Check In" (orange), "Checked In" with a tick (green), "On a break" (glass, words only; a tap opens the sheet "On a break today", see Calendar). Never a second line, never a Nudge button.
7. Nav bar as it is today.
Update card (when it shows): a glass pill under the header at 145, 48 high, radius 16, "You have 2 more updates" and "View". The number moves down to 201 and the ring to 277, 160 across. The rest stays.
"Add a buddy" in the middle: "Start a streak" (24 bold) and "Add a buddy and climb together." (16) instead of the number. The ring is a see-through circle with a 2 dp dashed cream border at 45 % and an add-person icon at 48, no halves and no star. Nameplate "Add Buddy". A tap goes to Buddies. An empty place at the side shows a small add-person icon on dark glass (103026 at 80 %), because it lies on the snow; the one in the middle stays see-through (29 Dec 2026).
Taller or wider screens: the ring is 53 % of the width (200 at 376), at most 224, and extra height goes above the calendar card. Shorter screens: the gaps round the ring shrink (12 to 4 above it, down to 24 below it), then the ring, down to 160, then the page scrolls.

## Loading, no internet, a new day (approved 29 Dec 2026)
Loading: the real header and, on the scene, each part's shape where the part will be. The number, the ring, the two faces at the side shimmer; the nameplate, calendar, two boxes and button are empty. A screen reader hears "Loading your streaks". The climb opens once the streaks are there. Reduced motion: no shimmer. No slide-up afterwards.
Nothing loaded and nothing saved: a glass card, radius 24, 24 inside. "Couldn't load your streaks" (24 bold), "Check your internet and try again." (16), a cream button "Try again" (16 bold), 56 high, radius 20. Coins not known: "–".
A new day: yesterday's check-ins, breaks and workout leave the screen at midnight, or when the app is opened again, also without internet. A buddy's check-in and break go at the buddy's own midnight. The workout box then says "Couldn't load" until it knows.
Screen reader, from top to bottom: header, who is in, the number, the star ("Star Sam", or "Unstar Sam" when starred; the same in the star list), the ring, nameplate, calendar, the two boxes, the button.
Coach Max is read out with "AI coach", also at the side and on the climb. "Take a break" without internet: "Couldn't load. Check your internet and try again."

## Calendar
Row 1: next milestone name (16 bold) and "2 days to go" (12). On the right the pill "2 breaks left" with the shield; it opens the break sheet. Hidden once I am in or on a break.
Row 2: progress bar, 8 high, cream.
Row 3: seven days, symbol 28 x 36, letter under it in 12. Today's letter is bold.
- done (I checked in): the lit flame
- today, not done: cream outline flame
- days to come: flame shape, cream at 20 %
- break day: the shield, 38 across, no circle
- forgotten: logs with smoke. No red, no X
- before I joined: letter only, faint, no symbol
- not loaded: as a day to come. A day is forgotten only when the check-ins and the breaks were both loaded after it ended
Checking in or taking a break pops the new symbol in, once nothing covers Home any more.
Words added 29 Dec 2026: "Add a buddy" in the middle: "No streak yet", "Your week still counts", empty bar. 365 days or more: "Immortal", "Every milestone reached", full bar. Pill with none left: "0 breaks left"; number not loaded: "Take a break". Sheet with none left: "You've used all your break days this week. Check back Monday!", the yes button off.
A break given back by a check-in does not count as used, in the pill and the sheet, as on the server.
The card is 128 high at normal text size; larger text makes it grow and the page scroll.
Break sheet: big shield, "Take a break day?", "2 left until next week", "Taking a break counts as your workout for today without breaking your streak. Feel like training later? Just check in and you get the break day back.", "Yes, take a break", "Cancel".
On a break day (approved 29 Dec 2026):
- A tap on "On a break" opens a sheet like the break sheet: shield 72, "On a break today" (24 bold), "Your streak is safe" (16, soft), "Feel like training after all? Check in and you get the break day back." (16), "Check In" (full width, 56 high, radius 20, the orange of Check In, 111827, bold), "Stay on break" (text, 48 high). "Check In" closes it and starts the check-in. A workout that is already running opens at once, without the sheet. Screen reader on the button: "On a break. Opens options".
- Only a check-in that counts ends the break. Starting a workout does not, and cancelling one leaves the break as it was.
- From the moment the server answers, today is no break any more: "Checked In", the flame instead of the shield, one more break left. A failed or late reload, or the saved copy, does not bring the break back. A finish after midnight counts for the day the workout started.
- When the celebration has closed, once: a toast "You checked in", "Your break day is back". Not after a normal check-in, and not for a check-in the server made by itself. With reduced motion the toast stays 3 seconds and does not move.

## Symbols (48 x 48 space; day symbols are cropped to x 11 to 37, y 7 to 40)
Flame outer: M24 9C30 17 34.5 21 34.5 28A10.5 10.5 0 0 1 13.5 28C13.5 23 16.5 20 18.5 17C19.5 20 21 21.5 22.5 21.5C24 18 23 13 24 9Z
  gradient from the bottom FBBF24, F97316, EA580C; right half 22 % darker
Flame core, FFF1CC: M24 24C27 28 29 29.5 29 32.5A5 5 0 0 1 19 32.5C19 29.5 22 28 24 24Z
Shield: M24 2.5C30 7 36.5 8.5 42.5 8.5V23C42.5 34.5 34.5 42 24 46C13.5 42 5.5 34.5 5.5 23V8.5C11.5 8.5 18 7 24 2.5Z
  gradient 2F7A66 to 123A30, 3 wide cream rim, inside: flame outer in FFF1CC with the core shape in FBBF24, right half 14 % darker
Logs: two round-ended lines 4.5 wide, 15,37 to 33,31.5 in 8A7460 and 33,37 to 15,31.5 in A78D74
Smoke: M24 27C20.5 23.5 27.5 21 24 17C21.5 14 25 12 24 9, D6E5DC at 55 %, 2.2 wide

## The two boxes
Sizes of 29 Dec 2026, for 376 x 835 like the Layout.
Both: top 606, 56 high, radius 20, left edge 24, 16 apart. Normally 156 wide each.
Workout, same order of importance as today: active workout, invite, planned, nothing. Small line on top (time or who), bold line below.
Active: the planned look, "In progress" over the type.
Invite: gold border, a cross and a cream tick button. The box is 240 wide, and Coach Max's box is 72 with only his face and the small AI tag on it. An invite its sender cancelled does not show.
Nothing planned: "No invites today" over "Plan workout", each on one line, a plus icon, dashed border. When today's workouts are not known: "Couldn't load" instead of "No invites today".
Lines: 12 from the box's sides, 8 between icon and text. A line that does not fit shrinks, to 80 % at most, then it is cut with "…". "invites you" is never cut. System text above 115 %: the two boxes go below each other at full width and grow with their text.
Coach Max: face, "Coach Max · AI", "Today's tip". Tap: he crouches, jumps out of the box, and the box grows into a speech bubble with the tip appearing word by word while his mouth moves. A tap while he moves jumps to the end; the next tap, the cross or Back closes. Another tab, or anything that opens on top, closes it at once. The AI tag is always visible.
Speech bubble: left 24, top 406, 328 x 144, growing upward for long tips. Tail 36 x 24 at left 84, top 549. Coach Max stands at left 16, top 546. The page behind dims, the nav bar too.
The code places these from his box, never from the numbers: the bubble ends 56 above it, he starts 60 above it. On top of the bubble: "Coach Max · AI · " and the tip's category. It grows up to 8 below the status bar, then it scrolls inside.

## Your climb (sheet, 688 high, radius 32, opened from the header)
Sizes approved 29 Dec 2026 for 376 x 835.
Title "Your climb" (24), filter button, close button. A mountain with a flag at the top and a tent at the bottom.
Five places, 72 dp faces, centre x and y inside the sheet: 119 172 | 274 276 | 102 380 | 274 484 | 102 588. A dotted cream path joins them.
The people are the same as in the wheel: 4 buddies by the active filter, and Coach Max.
Places 1 to 4: my 4 buddies, longest current streak at the top; equal streaks keep the filter's order. Place 5: Coach Max, always, not ranked, also when his streak is the longest.
Next to each face, on the free side: "33 days" (24 bold) and the name (16 bold, up to two lines, then "…"). Both ring halves, and a green tick when in. Not in yet: face at 60 %. No stars.
Empty place: dashed circle with a plus, "Add a buddy"; it goes where the wheel's empty place goes. With the Favorites filter it says "Star a buddy" and opens the star list.
Star list: all my buddies with a star beside each, in the look of the Custom picker. A tap on a star saves it straight away. Closing goes back to the climb, with Favorites updated. No Coach Max in it.
Tap a face: Home shows that streak.
Closes with the back button, a swipe down, a tap outside and the cross.
Filter sheet "Who climbs with you?", "4 buddies at a time. Coach Max always comes along." Four choices, each with the 4 faces it gives: Highest Streak ("Longest streak right now"), Most Workouts ("Most workouts together"), Favorites ("Buddies you starred"), Custom ("Pick your own 4"). The filter decides who; the current streak decides how high. After choosing, back to the climb.
Favorites: starred buddies, longest current streak at the top. More than 4: the 4 longest. Fewer: the empty places say "Star a buddy".
Best All-Time is gone. Who had it saved gets Highest Streak.
Stars are per person: only I see and change mine.
Under the title, only when there is something to say: "Couldn't save. Showing Favorites for now. ..." and what the Custom picker has to say (12).
Custom's 4 faces come from the saved order; never set up: no faces.
Taking a star away on Home while Favorites is on: the buddy leaves the wheel once that is saved. No stars at all: Coach Max and "Add a buddy" places.
Profile's All Streaks with Favorites: starred buddies first, then everybody else.
Climb button: the first two buddies in the wheel. One buddy: one face. None: Coach Max.
Other phones: the sheet stays 688 high and the places spread over the width; a shorter screen scrolls.

## Moves
Sheet up: 380 ms, ease out. Sheet down, always, also on close: 340 ms.
Climb opens: faces pop in one after another from the top, 70 ms apart, 420 ms each with a little bounce.
Filter opens over the climb: the climb stays, shrinks to 95 % and goes dark. Choosing a filter: the filter slides away, then the faces pop in again.
Tap a face: it leaves the mountain, grows and lands in the ring on Home in 620 ms while the sheet slides down. Then the ring halves draw in over 900 ms and the number and nameplate fade in over 300 ms.
The face in the ring breathes slowly, as today.
Added 29 Dec 2026 (step 7):
The first face pops in 120 ms after the climb opens, and once the filter is gone (340 ms) after a choice. Each comes with its days and name; empty places too. A face takes taps once it is there. No pop-in after closing the filter without a choice, or after the star list.
The ring and the words start together when the face lands. The buddy's light goes out at the tap and comes back once the words are in, 300 ms after landing. My own light stays.
A sheet swiped down follows the finger; only the rest of the way is timed.
While a sheet moves or a face flies, taps do nothing. Back during the flight, or another tab, jumps to the end.
A short phone scrolls Home to the top for the landing, so the whole ring is in view.
While another tab is open nothing on Home animates.
