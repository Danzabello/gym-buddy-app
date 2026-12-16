import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/level_service.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/theme/tier_style.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart' show kShowChatEntryPoints;
import 'package:gym_buddy_app/widgets/user_avatar.dart';

const _me = 'me';

TeamStreak _streak(String id, List<TeamMember> members, {bool coach = false}) => TeamStreak(
      id: id,
      teamId: 't$id',
      teamName: id,
      teamEmoji: '',
      currentStreak: 1,
      longestStreak: 1,
      totalWorkouts: 1,
      bestStreak: 1,
      lastWorkoutDate: null,
      isCoachMaxTeam: coach,
      members: members,
      todayCheckIns: const [],
    );

TeamMember _m(String id, {bool coach = false}) =>
    TeamMember(userId: id, displayName: id, isCoachMax: coach, avatarId: 'a_$id');

void main() {
  group('tierForLevel', () {
    const tiers = {1: 1, 10: 1, 11: 2, 25: 2, 26: 3, 45: 3, 46: 4, 55: 4, 56: 5, 75: 5, 76: 6, 90: 6, 91: 7, 99: 7};
    tiers.forEach((level, tier) {
      test('level $level is tier $tier', () => expect(tierForLevel(level).tier, tier));
    });
    test('only tier 7 is a solid chip', () {
      expect(tierForLevel(91).solid, isTrue);
      expect(tierForLevel(90).solid, isFalse);
      expect(tierForLevel(1).solid, isFalse);
    });
  });

  group('streakBuddyAvatars', () {
    test('skips me, Coach Max and repeats, and stops at three', () {
      final streaks = [
        _streak('c', [_m(_me), _m('max', coach: true)], coach: true),
        _streak('1', [_m(_me), _m('a')]),
        _streak('2', [_m('a'), _m(_me)]),
        _streak('3', [_m(_me), _m('b'), _m('c'), _m('d')]),
      ];
      expect(streakBuddyAvatars(streaks, _me), ['a_a', 'a_b', 'a_c']);
    });
    test('no friend streaks gives none', () {
      expect(streakBuddyAvatars([_streak('c', [_m(_me)], coach: true)], _me), isEmpty);
    });
  });

  group('ProfileView', () {
    late List<ProfileDestination> opened;
    late int logouts;

    setUp(() {
      ProfileView.eggRuns = 0;
      opened = [];
      logouts = 0;
    });

    Widget app({
      bool shown = true,
      bool Function()? roll,
      bool reduceMotion = false,
      bool? showChat,
      ({int unlocked, int total})? achievements = (unlocked: 3, total: 10),
      List<Map<String, dynamic>> favs = const [
        {'workout_category': 'strength', 'category_count': 3},
        {'workout_category': 'cardio', 'category_count': 1},
      ],
    }) =>
        MaterialApp(
          theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: ProfileView(
            showChat: showChat ?? kShowChatEntryPoints,
            name: 'Sam',
            year: '2026',
            avatarId: 'lion',
            level: LevelInfo(
              level: 12,
              title: 'Beginner',
              currentXp: 10,
              xpForThisLevel: 0,
              xpForNextLevel: 100,
              xpIntoCurrentLevel: 10,
              xpNeededForNext: 90,
              progressPercent: 0.1,
            ),
            ring: kAlwaysCompleteAnimation,
            bestStreak: 5,
            workouts: 7,
            buddies: 2,
            favs: favs,
            activeStreaks: 2,
            buddyAvatars: const ['lion', 'bear'],
            achievements: achievements,
            accent: AccentPalette.emeraldInk,
            shown: shown,
            roll: roll ?? () => false,
            onOpen: (d) async => opened.add(d),
            onLogout: () async => logouts++,
            onRefresh: () async {},
          ),
        );

    Future<void> pumpApp(WidgetTester t, Widget w) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(w);
    }

    testWidgets('opens on Activity, with no Log Out', (t) async {
      await pumpApp(t, app());
      expect(find.text('Best streak'), findsOneWidget);
      expect(find.text('Progress'), findsOneWidget);
      expect(find.text('TOP THIS MONTH'), findsOneWidget);
      expect(find.text('2 active'), findsOneWidget);
      expect(find.text('3 of 10'), findsOneWidget);
      expect(find.text('Beginner'), findsOneWidget);
      expect(find.text('Notifications'), findsNothing);
      expect(find.text('Log Out'), findsNothing);
    });

    testWidgets('Settings shows the rows and Log Out, Activity hides them again', (t) async {
      await pumpApp(t, app());
      await t.tap(find.text('Settings'));
      await t.pump();
      for (final row in ['Notifications', 'Accent Theme', 'Help & Support', 'Account', 'Log Out']) {
        expect(find.text(row), findsOneWidget, reason: row);
      }
      expect(find.text(AccentPalette.emeraldInk.name), findsOneWidget);
      expect(find.text('Progress'), findsNothing);

      await t.tap(find.text('Activity'));
      await t.pump();
      expect(find.text('Progress'), findsOneWidget);
      expect(find.text('Log Out'), findsNothing);
    });

    testWidgets('each tap opens its destination', (t) async {
      await pumpApp(t, app());
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pump();
      }

      await tap(find.text('Progress'));
      await tap(find.text('All Streaks'));
      await tap(find.text('Achievements'));
      await tap(find.byType(UserAvatar).first);
      expect(opened, [
        ProfileDestination.calendar,
        ProfileDestination.allStreaks,
        ProfileDestination.achievements,
        ProfileDestination.wardrobe,
      ]);

      opened.clear();
      await tap(find.text('Settings'));
      await tap(find.text('Notifications'));
      await tap(find.text('Accent Theme'));
      await tap(find.text('Help & Support'));
      await tap(find.text('Account'));
      expect(opened, [
        ProfileDestination.notifications,
        ProfileDestination.accentTheme,
        ProfileDestination.help,
        ProfileDestination.account,
      ]);
      await tap(find.text('Log Out'));
      expect(logouts, 1);
    });

    testWidgets('the Chat row: only with the chat flag on, and it opens Chat', (t) async {
      await pumpApp(t, app(showChat: false));
      await t.tap(find.text('Settings'));
      await t.pump();
      expect(find.text('Chat'), findsNothing);

      await t.pumpWidget(const SizedBox());
      await pumpApp(t, app(showChat: true));
      await t.tap(find.text('Settings'));
      await t.pump();
      await t.tap(find.text('Chat'));
      await t.pump();
      expect(opened, [ProfileDestination.chat]);
    });

    testWidgets('unknown achievements show a plain row; no favourites show a line', (t) async {
      await pumpApp(t, app(achievements: null, favs: const []));
      expect(find.text('Achievements'), findsOneWidget);
      expect(find.textContaining(' of '), findsNothing);
      expect(find.text('Nothing logged yet this month'), findsOneWidget);
    });

    group('easter egg', () {
      testWidgets('a hit plays once, 1.5 s after opening', (t) async {
        await pumpApp(t, app(roll: () => true));
        await t.pump(const Duration(milliseconds: 1400));
        expect(ProfileView.eggRuns, 0);
        await t.pump(const Duration(milliseconds: 200));
        expect(ProfileView.eggRuns, 1);
        await t.pump(const Duration(milliseconds: 4400));
        expect(ProfileView.eggRuns, 1);
      });

      testWidgets('a miss does not play', (t) async {
        await pumpApp(t, app(roll: () => false));
        await t.pump(const Duration(seconds: 7));
        expect(ProfileView.eggRuns, 0);
      });

      testWidgets('reduced motion skips it', (t) async {
        await pumpApp(t, app(roll: () => true, reduceMotion: true));
        await t.pump(const Duration(seconds: 7));
        expect(ProfileView.eggRuns, 0);
      });

      testWidgets('a second open in the same session skips it', (t) async {
        await pumpApp(t, app(roll: () => true));
        await t.pump(const Duration(seconds: 7));
        expect(ProfileView.eggRuns, 1);

        var rolls = 0;
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(app(roll: () {
          rolls++;
          return true;
        }));
        await t.pump(const Duration(seconds: 7));
        expect(ProfileView.eggRuns, 1);
        expect(rolls, 0);
      });

      testWidgets('leaving the screen, switching tabs or opening a card before it starts cancels it', (t) async {
        await pumpApp(t, app(roll: () => true));
        await t.pump(const Duration(milliseconds: 500));
        await t.pumpWidget(app(roll: () => false, shown: false));
        await t.pump(const Duration(seconds: 7));
        expect(ProfileView.eggRuns, 0);

        await t.pumpWidget(app(roll: () => true));
        await t.pump(const Duration(milliseconds: 500));
        await t.tap(find.text('Settings'));
        await t.pump(const Duration(seconds: 7));
        expect(ProfileView.eggRuns, 0);

        // A card that pushes a page covers the screen while the tab is shown.
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(app(roll: () => true));
        await t.pump(const Duration(milliseconds: 500));
        await t.tap(find.text('Progress'));
        await t.pump(const Duration(seconds: 7));
        expect(ProfileView.eggRuns, 0);
      });
    });
  });
}
