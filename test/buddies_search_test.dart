import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddies_chats.dart';
import 'package:gym_buddy_app/home/buddies_layout.dart';
import 'package:gym_buddy_app/home/buddies_search.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/home_screen.dart' show GymBuddyNavBar;
import 'package:gym_buddy_app/services/level_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:provider/provider.dart';

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

final _theme = AppTheme.fromAccent(AccentPalette.emeraldInk);
const _violet = Color(0xFFA78BFA);
const _long = 'Alexandra Montgomery-Featherstonehaughs'; // 39, and 40 with its digit
final _surface = find.byKey(const ValueKey('panelSurface'));
final _handle = find.byKey(const ValueKey('panelHandle'));
final _field = find.byType(TextField);
final _rows = find.byType(BuddyChatRow);
final _list = find.descendant(of: find.byType(BuddiesChats), matching: find.byType(ListView));

void main() {
  setUpAll(() async {
    await loadRoboto();
    await FakeSupabaseInstance.init('me');
  });
  late BuddiesSearch search;

  /// The tab in the app's own shell: its Scaffold, which makes the page shorter
  /// for the [keyboard], the real header with its level row, and the nav bar.
  Future<void> pump(
    WidgetTester t, {
    List<String>? names,
    Set<String> unread = const {},
    Size size = const Size(376, 835),
    double statusBar = 41,
    double keyboard = 0,
    double text = 1,
    bool still = false,
    bool atRisk = false,
    Widget? page,
  }) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..padding = FakeViewPadding(top: statusBar, bottom: keyboard > 0 ? 0 : 24)
      ..viewPadding = FakeViewPadding(top: statusBar, bottom: 24)
      ..viewInsets = FakeViewPadding(bottom: keyboard);
    t.platformDispatcher.textScaleFactorTestValue = text;
    t.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    names ??= [for (var i = 0; i < 40; i++) 'Buddy ${10 + i}'];
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(theme: _theme, home: _Shell(names: names, unread: unread, atRisk: atRisk, search: search, page: page)),
    ));
    await t.pump();
  }

  setUp(() => search = BuddiesSearch());
  tearDown(() => search.dispose());

  Future<void> open(WidgetTester t) async {
    search.open();
    await t.pumpAndSettle();
  }

  Future<void> type(WidgetTester t, String text) async {
    await t.enterText(_field, text);
    await t.pumpAndSettle();
  }

  List<String> names(WidgetTester t) => [for (final r in t.widgetList<BuddyChatRow>(_rows)) r.name];
  double top(WidgetTester t) => t.getTopLeft(_surface).dy;
  final rests = closeTo(446, .1), isUp = closeTo(145, .1);

  testWidgets('only when up: no field at rest; under the tabs, 48 high, 16 from the sides, 8 above the rows', (t) async {
    await pump(t);
    expect(_field, findsNothing);
    await t.tap(_handle);
    await t.pumpAndSettle();
    expect(top(t), isUp, reason: 'the real header ends at 145');
    final field = t.getRect(_field);
    expect((field.left, field.right, field.height), (16, 360, 48));
    expect(field.top, closeTo(t.getRect(find.byType(TabBar)).bottom + 4 + 8, .1));
    // The row's card starts at its top.
    expect(t.getTopLeft(_rows.first).dy, closeTo(field.bottom + 8, .1));
    expect(find.text('Search all 40 buddies'), findsOneWidget);
    expect(t.testTextInput.isVisible, isFalse, reason: 'the handle opens the list, not the keyboard');
    final look = t.widget<TextField>(_field);
    expect(look.decoration!.fillColor, MidnightColors.track);
    expect((look.decoration!.border! as OutlineInputBorder).borderRadius, BorderRadius.circular(24));
    expect(look.decoration!.focusedBorder!.borderSide, BorderSide.none);
    expect(look.cursorColor, MidnightColors.text);
    final icon = t.getRect(find.byIcon(Icons.search));
    expect((icon.left, icon.width), (16 + 16, 20));
    expect(t.getRect(find.text('Search all 40 buddies')).left, closeTo(icon.right + 12, .1));
  });

  testWidgets('one buddy: the words fit', (t) async {
    await pump(t, names: ['Sam']);
    await open(t);
    expect(find.text('Search your buddy'), findsOneWidget);
  });

  testWidgets('results replace the list, Coach Max and Invite; the tabs stay', (t) async {
    await pump(t, names: ['Sam', 'Alex', 'Samira']);
    await open(t);
    expect(top(t), isUp);
    expect(t.testTextInput.isVisible, isTrue);
    expect((find.byType(CoachMaxChatRow).evaluate().length, find.text('Invite').evaluate().length), (1, 1));
    await type(t, 'sam');
    expect(names(t), ['Sam', 'Samira']);
    expect((find.byType(CoachMaxChatRow).evaluate().length, find.text('Invite').evaluate().length), (0, 0));
    expect((find.text('Chats').evaluate().length, find.text('Unread').evaluate().length), (1, 1));
    await type(t, '');
    expect(names(t), ['Alex', 'Sam', 'Samira']);
    expect(find.byType(CoachMaxChatRow), findsOneWidget);
  });

  testWidgets('capitals and spaces do not count; a username counts; only spaces is no search', (t) async {
    await pump(t, names: ['Sam  Smith', 'ALEX']);
    await open(t);
    for (final (query, found) in const [
      ('  sAM sm ', ['Sam  Smith']),
      ('sam   smith', ['Sam  Smith']),
      ('alex', ['ALEX']),
      ('USER_B1', ['ALEX']), // the second one's username
    ]) {
      await type(t, query);
      expect(names(t), found, reason: '"$query"');
    }
    await type(t, '   ');
    expect(names(t), hasLength(2));
    expect(find.byType(CoachMaxChatRow), findsOneWidget);
  });

  testWidgets('no match: said on screen and aloud; the clear button brings the list back', (t) async {
    final sem = t.ensureSemantics();
    await pump(t, names: ['Sam']);
    await open(t);
    expect(find.byTooltip('Clear search'), findsNothing);
    expect(t.getSemantics(find.byType(EditableText)), isSemantics(label: 'Search your buddy', isTextField: true));
    await type(t, 'zoe');
    expect(find.text('No buddy with that name.'), findsOneWidget);
    expect(t.getSemantics(find.text('No buddy with that name.')), isSemantics(isLiveRegion: true));
    expect(t.getSemantics(find.byType(EditableText)), isSemantics(label: 'Search your buddy', value: 'zoe', isTextField: true));
    expect(_rows, findsNothing);
    final clear = find.byTooltip('Clear search');
    expect(t.getSize(clear).height, greaterThanOrEqualTo(48));
    expect(t.getSize(clear).width, greaterThanOrEqualTo(48));
    expect(t.getSize(_field).height, 48);
    await t.tap(clear);
    await t.pumpAndSettle();
    expect(names(t), ['Sam']);
    expect(t.testTextInput.isVisible, isTrue, reason: 'to type the next name');
    expect(find.textContaining(RegExp('friend', caseSensitive: false)), findsNothing);
    sem.dispose();
  });

  testWidgets('outside the recent 15: found, with the hint on one line; unread keeps its own', (t) async {
    await pump(t, size: const Size(360, 800));
    await open(t);
    await type(t, 'buddy 49');
    final hint = find.text('Not in your recent 15 · tap to chat');
    expect(hint, findsOneWidget);
    expect(t.getSize(_rows).height, 64 + 8);
    await type(t, 'buddy 10');
    expect(find.text('Tap to chat'), findsOneWidget);
    expect(hint, findsNothing);

    await pump(t, size: const Size(360, 800), unread: {for (var i = 0; i < 20; i++) 'b$i'});
    await type(t, 'buddy 29'); // the 20th unread one
    expect(find.text('New message'), findsOneWidget);
    expect(hint, findsNothing);
  });

  testWidgets('a tap on a tab ends the search and shows that list', (t) async {
    await pump(t, names: ['Sam', 'Alex'], unread: {'b1'});
    await open(t);
    await type(t, 'sam');
    await t.tap(find.text('Unread'));
    await t.pumpAndSettle();
    expect(names(t), ['Alex']);
    expect((search.text.text, t.testTextInput.isVisible), ('', false));
    await type(t, 'sam');
    expect(names(t), ['Sam'], reason: 'everybody, also from Unread');
  });

  for (final still in [false, true]) {
    testWidgets('closing clears it: handle, drag and back${still ? ', reduced motion' : ''}', (t) async {
      await pump(t, still: still);
      for (final (how, close) in <(String, Future<void> Function())>[
        ('handle', () => t.tap(_handle)),
        ('drag', () => t.timedDrag(find.byType(TabBar), const Offset(0, 250), const Duration(milliseconds: 600))),
        ('list', () => t.timedDrag(_list, const Offset(0, 250), const Duration(milliseconds: 600))),
        ('back', () => t.binding.handlePopRoute()),
      ]) {
        await open(t);
        expect((search.focus.hasFocus, t.testTextInput.isVisible), (true, true), reason: how);
        await type(t, 'buddy 1');
        expect(names(t).every((n) => n.startsWith('Buddy 1')), isTrue, reason: how);
        await close();
        await t.pumpAndSettle();
        expect(top(t), rests, reason: how);
        expect((search.text.text, search.focus.hasFocus, t.testTextInput.isVisible), ('', false, false), reason: how);
        expect(_field, findsNothing, reason: how);
      }
    });
  }

  testWidgets('reduced motion: the panel is up at once', (t) async {
    await pump(t, still: true);
    search.open();
    await t.pump();
    await t.pump();
    expect(top(t), isUp);
    expect(t.getSize(_field).height, 48);
  });

  testWidgets('scrolling the results puts the keyboard away; the header button brings it back', (t) async {
    await pump(t);
    await open(t);
    await type(t, 'buddy');
    await t.drag(_list, const Offset(0, -200));
    await t.pumpAndSettle();
    expect((search.text.text, t.testTextInput.isVisible), ('buddy', false));
    await open(t);
    expect((search.text.text, t.testTextInput.isVisible), ('buddy', true));
    t.testTextInput.hide(); // as back does: the focus stays
    expect((search.focus.hasFocus, t.testTextInput.isVisible), (true, false));
    await open(t);
    expect(t.testTextInput.isVisible, isTrue);
  });

  testWidgets('the keyboard moves neither the scene nor the panel, also while it opens', (t) async {
    await pump(t);
    search.open();
    await t.pump();
    for (var k = 60.0; k <= 300; k += 60) {
      await pump(t, keyboard: k);
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
    expect(top(t), isUp);
    expect(t.getRect(_surface).bottom, 835);
    expect((search.focus.hasFocus, t.testTextInput.isVisible), (true, true));
    await type(t, 'buddy');
    for (var i = 0; i < 12; i++) {
      await t.dragFrom(const Offset(188, 500), const Offset(0, -300)); // above the keyboard
      await t.pumpAndSettle();
    }
    expect(t.getRect(find.text('Buddy 49')).bottom, lessThan(835 - 300), reason: 'the last row clears it');
  });

  // Android's own keyboard with its suggestions and the three buttons under it
  // is a little under 300 on such a screen.
  testWidgets('360 x 640 with a 300 high keyboard: the field and the first result are fully visible', (t) async {
    const size = Size(360, 640);
    await pump(t, size: size, statusBar: 24);
    await open(t);
    await pump(t, size: size, statusBar: 24, keyboard: 300);
    await t.pumpAndSettle();
    await type(t, 'buddy 49');
    expect((search.focus.hasFocus, t.testTextInput.isVisible), (true, true));
    expect(find.text('Chats').hitTestable(), findsOneWidget);
    final field = t.getRect(_field);
    expect(field.height, 48);
    final card = t.getRect(_rows).bottom - 8; // 8 is the gap under it
    printOnFailure('field ${field.top} to ${field.bottom}, first card to $card');
    expect(card, lessThanOrEqualTo(640 - 300));
    expect(t.takeException(), isNull);
  });

  testWidgets('the same after 18:00, with streaks at risk: the chip stays, but not outside the recent 15', (t) async {
    const size = Size(360, 640);
    final ids = [for (var i = 10; i < 30; i++) 'b$i'];
    FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
          'friendships' when req.url.queryParameters['status'] != 'eq.pending' => [
              for (final id in ids) {'id': 'f$id', 'user_id': 'me', 'friend_id': id, 'status': 'accepted'},
            ],
          'user_profiles' => [
              for (final id in ids) {'id': id, 'display_name': 'Buddy $id', 'username': id},
            ],
          'get_user_streaks' => [
              for (final id in ids)
                {
                  'team_id': 't$id',
                  'streak_id': 's$id',
                  'team_name': id,
                  'team_emoji': 'x',
                  'current_streak': 5,
                  'best_streak': 5,
                  'is_coach_max_team': false,
                  'members': [
                    {'user_id': 'me', 'display_name': 'Me'},
                    {'user_id': id, 'display_name': id},
                  ],
                  'today_check_ins': [],
                },
            ],
          _ => [],
        };
    final page = FriendsPageModern(now: () => DateTime(2026, 12, 30, 19));
    await pump(t, size: size, statusBar: 24, page: page);
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.search));
    await t.pumpAndSettle();
    await pump(t, size: size, statusBar: 24, page: page, keyboard: 300);
    await t.pumpAndSettle();
    final chip = find.byKey(const ValueKey('atRiskChip'));
    for (final (query, hint, chips) in const [
      ('b29', 'Not in your recent 15 · tap to chat', 0),
      ('b10', 'Tap to chat', 1),
    ]) {
      await type(t, query);
      expect(names(t), ['Buddy $query']);
      expect(find.text(hint), findsOneWidget);
      expect(chip, findsNWidgets(chips), reason: query);
      expect(find.bySemanticsLabel(RegExp('Streak at risk')), findsNWidgets(chips), reason: query);
      expect(t.getRect(_rows).bottom - 8, lessThanOrEqualTo(640 - 300), reason: query);
    }
    expect(t.testTextInput.isVisible, isTrue);
    expect(t.takeException(), isNull);
  });

  for (final size in const [Size(360, 640), Size(360, 800), Size(835, 376)]) {
    for (final text in const [1.0, 2.0, 3.2]) {
      testWidgets('${size.width.toInt()} x ${size.height.toInt()}, text x$text, 40 letters: nothing overflows',
          (t) async {
        final names = [for (var i = 0; i < 9; i++) '$_long$i'];
        expect(names.first.length, 40);
        await pump(t, size: size, statusBar: 24, text: text, names: names, atRisk: true);
        await open(t);
        await pump(t, size: size, statusBar: 24, text: text, names: names, atRisk: true, keyboard: 260);
        await t.pumpAndSettle();
        expect(t.getSize(_field).height, greaterThanOrEqualTo(48));
        for (final query in [names[3].toUpperCase(), 'nobody at all with such a name']) {
          await type(t, query);
          expect(t.takeException(), isNull);
        }
      });
    }
  }
}

class _Shell extends StatefulWidget {
  const _Shell({required this.names, required this.unread, required this.atRisk, required this.search, this.page});

  final List<String> names;
  final Set<String> unread;
  final bool atRisk;
  final BuddiesSearch search;

  /// In place of the bare layout: the app's own Buddies page.
  final Widget? page;

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> with TickerProviderStateMixin {
  late final _motion = HeaderMotion(this)
    ..init(
        LevelInfo(
          level: 7,
          title: 'T',
          currentXp: 30,
          xpForThisLevel: 0,
          xpForNextLevel: 100,
          xpIntoCurrentLevel: 30,
          xpNeededForNext: 70,
          progressPercent: .3,
        ),
        120,
        sweep: false);
  final _avatar = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _motion.dispose();
    _avatar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        extendBody: true,
        bottomNavigationBar: GymBuddyNavBar(selectedIndex: 1, onTabSelected: (_) {}),
        body: AppHeaderScope(
          motion: _motion,
          avatarId: _avatar,
          onAvatarTap: () {},
          onCoinsTap: () {},
          child: PageView(children: [
            widget.page ?? BuddiesLayout(
              // The level row of the shared header has no room for more on 360.
              header: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 2,
                child: const AppHeader(title: 'Buddies', actions: []),
              ),
              search: widget.search,
              row: (_, id, recent) => BuddyChatRow(
                name: widget.names[int.parse(id.substring(1))],
                avatar: const SizedBox.square(dimension: 40),
                streak: 12,
                meIn: false,
                buddyIn: true,
                meColor: _violet,
                buddyColor: _violet,
                unread: widget.unread.contains(id),
                atRisk: widget.atRisk,
                recent: recent,
                onTap: () {},
              ),
              trailing: (_) => const [CoachMaxChatRow(), Text('Invite')],
              emptyPanel: (_) => const SizedBox.shrink(),
              onRefresh: () async {},
              loading: false,
              friends: [
                for (final (i, name) in widget.names.indexed)
                  {'id': 'b$i', 'friendship_id': 'f$i', 'display_name': name, 'username': 'User_b$i'},
              ],
              inToday: const {},
              onBreak: const {},
              streaks: const {},
              unread: widget.unread,
              newest: const {},
              ringColors: const {},
              myId: 'me',
              clock: () => DateTime(2026, 12, 29, 22),
            ),
          ]),
        ),
      );
}
