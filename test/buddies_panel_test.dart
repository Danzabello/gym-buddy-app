import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddies_chats.dart';
import 'package:gym_buddy_app/home/buddies_layout.dart';
import 'package:gym_buddy_app/home/buddies_panel.dart';
import 'package:gym_buddy_app/home/buddies_search.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart';
import 'package:gym_buddy_app/widgets/pair_ring.dart';
import 'package:provider/provider.dart';

import 'support/roboto.dart';

final _theme = AppTheme.fromAccent(AccentPalette.emeraldInk); // the app keeps one too
const _violet = Color(0xFFA78BFA);
final _surface = find.byKey(const ValueKey('panelSurface'));
final _handle = find.byKey(const ValueKey('panelHandle'));
final _list = find.descendant(of: find.byType(BuddiesChats), matching: find.byType(ListView));

void main() {
  setUpAll(loadRoboto); // real widths, for the chip on a row
  var refreshed = 0;
  setUp(() => refreshed = 0);

  /// The page as the owner's phone has it: status bar 41, and a header that ends
  /// at 145 unless [header] says otherwise.
  Future<void> pump(
    WidgetTester t, {
    int n = 20,
    Set<String> unread = const {},
    Size size = const Size(376, 835),
    double text = 1,
    bool still = false,
    double header = 104,
    String name = 'Buddy',
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: _theme,
        builder: (context, child) => MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: const EdgeInsets.only(top: 41, bottom: 86),
            textScaler: TextScaler.linear(text),
            disableAnimations: still,
          ),
          child: child!,
        ),
        home: BuddiesLayout(
          header: SizedBox(height: header),
          search: BuddiesSearch(),
          row: (_, id, _) => BuddyChatRow(
            name: '$name $id',
            avatar: const SizedBox.square(dimension: 40),
            streak: 12,
            meIn: false,
            buddyIn: true,
            meColor: _violet,
            buddyColor: _violet,
            unread: unread.contains(id),
            atRisk: true,
            onBreak: true,
            onTap: () {},
          ),
          trailing: (_) => [CoachMaxChatRow(onTap: () {}), const Text('Invite')],
          emptyPanel: (_) => const SingleChildScrollView(child: SizedBox(height: 900, child: Text('Nobody'))),
          onRefresh: () async => refreshed++,
          loading: false,
          friends: [
            for (var i = 0; i < n; i++)
              {'id': 'b${10 + i}', 'friendship_id': 'f$i', 'display_name': '$name b${10 + i}'},
          ],
          inToday: const {'b10'},
          onBreak: const {},
          streaks: const {},
          unread: unread,
          newest: const {},
          ringColors: const {},
          myId: 'me',
          clock: () => DateTime(2026, 12, 29, 22),
        ),
      ),
    ));
    await t.pump();
  }

  double top(WidgetTester t) => t.getTopLeft(_surface).dy;
  double offset(WidgetTester t) =>
      t.state<ScrollableState>(find.descendant(of: _list, matching: find.byType(Scrollable))).position.pixels;
  final rests = closeTo(446, .1), isUp = closeTo(145, .1);

  Future<void> tapHandle(WidgetTester t) async {
    await t.tap(_handle);
    await t.pumpAndSettle();
  }

  group('the panel', () {
    testWidgets('rests at 446; the handle opens it to just under the header, and closes it', (t) async {
      final sem = t.ensureSemantics();
      await pump(t);
      expect(top(t), rests);
      expect(t.getSize(_handle), const Size(376, 24));
      expect(t.getSemantics(find.bySemanticsLabel('Open the chat list')),
          isSemantics(isButton: true, hasTapAction: true));
      await t.tap(_handle);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(top(t), allOf(greaterThan(146), lessThan(300)), reason: 'on its way, fast first');
      await t.pump(BuddiesPanel.moveTime);
      expect(top(t), isUp);
      expect(t.getRect(_surface).bottom, 835);
      expect(find.bySemanticsLabel('Open the chat list'), findsNothing);
      t.semantics.tap(find.semantics.byLabel('Close the chat list'));
      await t.pumpAndSettle();
      expect(top(t), rests);
      sem.dispose();
    });

    testWidgets('a drag on the handle, the tabs or the list opens it; the list scrolls only when up', (t) async {
      await pump(t);
      for (final grip in [_handle, find.byType(TabBar), _list]) {
        await t.timedDrag(grip, const Offset(0, -220), const Duration(milliseconds: 600));
        await t.pumpAndSettle();
        expect(top(t), isUp, reason: '$grip');
        expect(offset(t), 0, reason: 'the drag moved the panel, not the list');
        await t.timedDrag(grip, const Offset(0, 220), const Duration(milliseconds: 600));
        await t.pumpAndSettle();
        expect(top(t), rests, reason: '$grip');
      }
      await tapHandle(t);
      await t.timedDrag(_list, const Offset(0, -200), const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(top(t), isUp);
      expect(offset(t), greaterThan(100));
    });

    testWidgets('a slow short drag goes back, a quick one goes on', (t) async {
      await pump(t);
      await t.timedDrag(_handle, const Offset(0, -80), const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(top(t), rests);
      await t.fling(_handle, const Offset(0, -80), 1500);
      await t.pumpAndSettle();
      expect(top(t), isUp);
    });

    testWidgets('closed with a scrolled list: the list goes back to its top', (t) async {
      await pump(t);
      await tapHandle(t);
      await t.drag(_list, const Offset(0, -300));
      await t.pumpAndSettle();
      expect(offset(t), greaterThan(0));
      await tapHandle(t);
      expect(top(t), rests);
      expect(offset(t), 0);
    });

    testWidgets('the headline fades out, and the solid panel turns see-through', (t) async {
      await pump(t);
      double headline() => t
          .widget<Opacity>(find.ancestor(of: find.byType(BuddiesHeadline), matching: find.byType(Opacity)).first)
          .opacity;
      Color? colour() => (t.widget<DecoratedBox>(_surface).decoration as BoxDecoration).color;
      expect((headline(), colour()), (1, MidnightColors.panel));
      await tapHandle(t);
      expect((headline(), colour()), (0, MidnightColors.panelUp));
      expect(MidnightColors.panelUp.a, closeTo(kBuddiesGlass ? .38 : .82, .003));
    });

    testWidgets('reduced motion: it jumps, by the handle and after a drag', (t) async {
      await pump(t, still: true);
      await t.tap(_handle);
      await t.pump();
      expect(top(t), isUp);
      await t.tap(_handle);
      await t.pump();
      expect(top(t), rests);
      for (final grip in [_handle, _list]) {
        await t.timedDrag(grip, const Offset(0, -220), const Duration(milliseconds: 600));
        await t.pump();
        await t.pump(const Duration(milliseconds: 11));
        expect(top(t), isUp, reason: '$grip');
        await tapHandle(t);
      }
    });

    testWidgets('new data while it moves: it still arrives', (t) async {
      await pump(t);
      await t.tap(_handle);
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      await pump(t, n: 21, unread: {'b12'});
      await t.pumpAndSettle();
      expect(top(t), isUp);
    });

    testWidgets('a header that grows late: the panel still rests at 446, also after a move', (t) async {
      await pump(t, header: 68);
      expect(top(t), rests);
      await tapHandle(t);
      await tapHandle(t);
      await pump(t, header: 104);
      await t.pumpAndSettle();
      expect(top(t), rests);
      await pump(t, header: 68);
      await t.pumpAndSettle();
      expect(top(t), rests);
      await tapHandle(t);
      await pump(t, header: 104);
      await t.pumpAndSettle();
      expect(top(t), isUp);
    });

    testWidgets('no buddies: no handle, no tabs, and it stands still', (t) async {
      await pump(t, n: 0);
      expect((_handle.evaluate().length, find.byType(TabBar).evaluate().length), (0, 0));
      await t.drag(_surface, const Offset(0, -200));
      await t.pumpAndSettle();
      expect(top(t), rests);
    });
  });

  group('back', () {
    tearDown(() => shownTab.value = null);

    /// True when the app itself was left.
    Future<bool> back(WidgetTester t) async {
      var left = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') left = true;
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      return left;
    }

    testWidgets('closes an open panel; at rest it leaves as before', (t) async {
      shownTab.value = AppTab.friends;
      await pump(t);
      await tapHandle(t);
      expect(await back(t), isFalse);
      expect(top(t), rests);
      expect(await back(t), isTrue);
    });

    testWidgets('on another tab the open panel behind it holds nothing back', (t) async {
      shownTab.value = AppTab.friends;
      await pump(t);
      await tapHandle(t);
      shownTab.value = AppTab.dashboard;
      await t.pump();
      expect(await back(t), isTrue);
      expect(top(t), isUp, reason: 'nor does it move');
    });
  });

  group('pull to refresh', () {
    Future<void> pull(WidgetTester t, Offset from, double by) async {
      await t.timedDragFrom(from, Offset(0, by), const Duration(milliseconds: 500));
      await t.pumpAndSettle();
    }

    testWidgets('at rest: down on the scene, on the headline or on the list', (t) async {
      await pump(t);
      await pull(t, const Offset(300, 380), 300);
      expect(refreshed, 1);
      await pull(t, t.getCenter(find.byType(BuddiesHeadline)), 300);
      expect(refreshed, 2);
      await pull(t, const Offset(188, 600), 230);
      expect(refreshed, 3);
      expect(top(t), rests);
    });

    testWidgets('no buddies: the scene and the panel refresh too', (t) async {
      await pump(t, n: 0);
      await pull(t, const Offset(300, 200), 300);
      await pull(t, const Offset(188, 500), 300);
      expect(refreshed, 2);
    });

    testWidgets('closing never refreshes, however far the drag goes', (t) async {
      await pump(t);
      // Opened by a drag on the list, which starts as a pull might.
      await pull(t, const Offset(188, 700), -400);
      expect(top(t), isUp);
      await pull(t, const Offset(188, 250), 560);
      expect(top(t), rests);
      expect(refreshed, 0);
      await pull(t, const Offset(300, 380), 300);
      expect(refreshed, 1, reason: 'and the next real pull does');
    });
  });

  group('the tabs', () {
    List<String> names(WidgetTester t) =>
        [for (final r in t.widgetList<BuddyChatRow>(find.byType(BuddyChatRow, skipOffstage: false))) r.name];

    testWidgets('48 high in a track with 4 around, 16 from the sides; spoken with their state', (t) async {
      final sem = t.ensureSemantics();
      await pump(t, unread: {'b12'});
      final bar = t.getRect(find.byType(TabBar));
      expect((bar.left, bar.width, bar.height.round()), (20, 336, 48));
      expect(bar.top, closeTo(446 + 24 + 4, .1));
      for (final e in find.byType(Tab).evaluate()) {
        expect(e.size!.height, 48);
      }
      expect(t.getSemantics(find.text('Chats')), isSemantics(isSelected: true, hasTapAction: true));
      expect(t.getSemantics(find.text('Unread')).label, contains('Unread messages'));
      sem.dispose();
    });

    testWidgets('more than 15: Chats has the 15 most recent, then Coach Max, then the invite', (t) async {
      await pump(t, n: 40, unread: {'b49'});
      await tapHandle(t);
      final seen = <String>{...names(t)};
      expect(names(t).first, 'Buddy b49', reason: 'unread first');
      for (var i = 0; i < 8; i++) {
        await t.drag(_list, const Offset(0, -200));
        await t.pumpAndSettle();
        seen.addAll(names(t));
      }
      expect(seen, {'Buddy b49', for (var i = 10; i < 24; i++) 'Buddy b$i'});
      final coach = t.getRect(find.byType(CoachMaxChatRow));
      expect(t.getTopLeft(find.text('Invite')).dy, greaterThanOrEqualTo(coach.bottom));
      expect(t.getRect(find.text('Invite')).bottom, lessThanOrEqualTo(835 - 86), reason: 'clear of the nav bar');
    });

    testWidgets('Unread: everybody with an unread message, also more than 15, and nobody else', (t) async {
      final unread = {for (var i = 10; i < 28; i++) 'b$i'};
      await pump(t, n: 40, unread: unread);
      await tapHandle(t);
      await t.drag(_list, const Offset(0, -300));
      await t.pumpAndSettle();
      await t.tap(find.text('Unread'));
      await t.pumpAndSettle();
      expect(offset(t), 0, reason: 'a tab starts at its top');
      final seen = <String>{...names(t)};
      for (var i = 0; i < 8; i++) {
        await t.drag(_list, const Offset(0, -200));
        await t.pumpAndSettle();
        seen.addAll(names(t));
      }
      expect(seen, {for (final id in unread) 'Buddy $id'});
      expect(find.byType(CoachMaxChatRow, skipOffstage: false), findsNothing);
      expect(find.text('No unread messages.'), findsNothing);
    });

    testWidgets('nothing unread: said so, no dot, and the panel still moves by it', (t) async {
      await pump(t, n: 3);
      expect(find.byType(UnreadDot), findsNothing);
      await t.tap(find.text('Unread'));
      await t.pumpAndSettle();
      expect(find.text('No unread messages.'), findsOneWidget);
      expect(find.byType(BuddyChatRow), findsNothing);
      await t.timedDrag(find.text('No unread messages.'), const Offset(0, -220), const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(top(t), isUp);
      await t.tap(find.text('Chats'));
      await t.pumpAndSettle();
      expect(find.byType(BuddyChatRow), findsNWidgets(3));
    });
  });

  group('a row', () {
    testWidgets('64 high, 8 apart, 16 from the sides, radius 20, no border, washed in the ring colour', (t) async {
      for (final width in [376.0, 360.0]) {
        await pump(t, size: Size(width, 835), unread: {'b10'});
        await tapHandle(t);
        final cards = [
          for (final e in find.descendant(of: find.byType(BuddyChatRow), matching: find.byWidgetPredicate(
              (w) => w is DecoratedBox && (w.decoration as BoxDecoration?)?.color == MidnightColors.row)).evaluate())
            t.getRect(find.byElementPredicate((x) => x == e)),
        ];
        expect((cards[0].left, cards[0].right, cards[0].height), (16, width - 16, 64),
            reason: 'with the shield, the dot and the risk chip');
        expect(cards[1].top - cards[0].bottom, 8);
      }
      final boxes = t
          .widgetList<DecoratedBox>(find.descendant(
              of: find.byType(BuddyChatRow).first, matching: find.byType(DecoratedBox)))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>();
      final card = boxes.firstWhere((b) => b.color == MidnightColors.row);
      expect((card.borderRadius, card.border), (BorderRadius.circular(20), null));
      final wash = boxes.firstWhere((b) => b.gradient != null).gradient! as LinearGradient;
      expect(wash.colors, [_violet.withAlpha(0x33), _violet.withAlpha(0)]);
      expect(wash.stops, [0.0, .6]);
      expect(t.getSize(find.byType(PairRing).first), const Size(44, 44));
    });

    testWidgets('Coach Max: the same card without a wash', (t) async {
      await pump(t, n: 1);
      final coach = find.byType(CoachMaxChatRow);
      expect(t.getSize(coach).height, 64 + 8);
      expect(
          t
              .widgetList<DecoratedBox>(find.descendant(of: coach, matching: find.byType(DecoratedBox)))
              .where((b) => (b.decoration as BoxDecoration).gradient is LinearGradient),
          isEmpty);
    });
  });

  for (final size in const [Size(360, 640), Size(360, 800), Size(376, 835), Size(835, 376), Size(800, 1280)]) {
    for (final text in const [1.0, 2.0, 3.2]) {
      testWidgets('${size.width.toInt()} x ${size.height.toInt()}, text x$text: nothing overflows', (t) async {
        await pump(t, size: size, text: text, unread: {'b10'}, name: 'Alexandra Montgomery-Featherstonehaugh');
        expect(t.takeException(), isNull);
        if (_handle.evaluate().isNotEmpty) {
          await tapHandle(t);
          expect(top(t), closeTo(145, .1));
        }
        await t.drag(_list, const Offset(0, -150));
        await t.pumpAndSettle();
        await t.tap(find.text('Unread'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  }
}
