import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;

import '../utils/app_dates.dart';
import '../widgets/press_scale.dart';
import '../widgets/workout_celebration.dart';
import 'glass_card.dart';
import 'home_symbols.dart';
import 'scene_colors.dart';

/// What one day of the calendar shows, and what a screen reader says of it.
enum DayState {
  checkedIn(HomeSymbol.flame, 'checked in'),
  onBreak(HomeSymbol.shield, 'break day'),
  today(HomeSymbol.flameOutline, 'not checked in yet'),
  toCome(HomeSymbol.flameFaint, 'coming up'),
  beforeJoined(null, 'before you joined'),
  notLoaded(HomeSymbol.flameFaint, 'not loaded'),
  forgotten(HomeSymbol.logs, 'forgotten');

  const DayState(this.symbol, this.words);

  final HomeSymbol? symbol;
  final String words;
}

/// What Home knows about my days. All dates are `YYYY-MM-DD` in my own
/// calendar, so they compare as text.
///
/// [loadedOn] is the day on which both [checkIns] and [breaks] were answered,
/// null while either is unknown. Only days before it can be forgotten: a day
/// that was still going on then may have ended with a check-in.
/// [firstDay] is the day the account was made, null when unknown.
typedef MyDays = ({
  Set<String> checkIns,
  Set<String> breaks,
  String? loadedOn,
  String? firstDay,
});

/// The state of [day]. A check-in wins over a break on the same day.
DayState dayState(String day, {required String today, required MyDays days}) {
  if (day.compareTo(today) > 0) return DayState.toCome;
  if (days.checkIns.contains(day)) return DayState.checkedIn;
  if (days.breaks.contains(day)) return DayState.onBreak;
  if (day == today) return DayState.today;
  final first = days.firstDay, loaded = days.loadedOn;
  if (first != null && day.compareTo(first) < 0) return DayState.beforeJoined;
  if (first == null || loaded == null || day.compareTo(loaded) >= 0) return DayState.notLoaded;
  return DayState.forgotten;
}

/// The day an account made at [createdAt] (the auth user's UTC time, empty
/// when unknown) began, on this phone's calendar like the days of the card,
/// or in [zone].
String? firstDayOf(String? createdAt, {tz.Location? zone}) {
  final at = DateTime.tryParse(createdAt ?? '');
  return at == null ? null : localDateString(at, zone: zone);
}

/// Monday to Sunday of [today]'s week. By calendar date, so a week in which
/// the clocks change still has seven different days.
List<DateTime> weekOf(DateTime today) => [
      for (var i = 1; i <= 7; i++) DateTime(today.year, today.month, today.day - today.weekday + i),
    ];

/// Breaks left this week: the weekly [goal] minus the breaks since Monday that
/// still stand (a check-in ends that day's break and gives it back, as the
/// server counts). Null when either is unknown.
int? breaksLeft({required int? goal, required DateTime today, required MyDays days}) {
  if (goal == null || days.loadedOn == null) return null;
  final monday = localDateString(weekOf(today).first);
  final used = days.breaks.where((d) => d.compareTo(monday) >= 0).length;
  return (goal - used).clamp(0, 7);
}

/// Home's calendar card: the next milestone, how far along it is, the breaks
/// left, and this week's seven days.
class WeekCalendar extends StatefulWidget {
  const WeekCalendar({
    super.key,
    required this.milestone,
    required this.today,
    required this.days,
    required this.showBreaks,
    required this.breaksLeft,
    required this.onBreaks,
  });

  final ({String name, String line, double progress}) milestone;
  final DateTime today;
  final MyDays days;

  /// The breaks pill; hidden once I am in or on a break.
  final bool showBreaks;
  final int? breaksLeft;
  final VoidCallback onBreaks;

  /// At normal text size. Larger text makes the card grow.
  static const height = 128.0;

  @override
  State<WeekCalendar> createState() => _WeekCalendarState();
}

class _WeekCalendarState extends State<WeekCalendar> {
  /// Today as it is drawn. While something covers Home (a sheet, the
  /// celebration) it waits, so the new symbol pops in where it can be seen.
  (String, DayState)? _shown;

  static const _soft = TextStyle(color: SceneColors.softText, fontSize: 12, height: 16 / 12);

  @override
  Widget build(BuildContext context) {
    final m = widget.milestone;
    final today = localDateString(widget.today);
    // The celebration lies over every page, so the route does not know of it.
    final card = WorkoutCelebration.dismissed;
    card?.whenComplete(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400)); // its exit
      if (mounted) setState(() {});
    });
    if (_shown?.$1 != today || (card == null && (ModalRoute.isCurrentOf(context) ?? true))) {
      _shown = (today, dayState(today, today: today, days: widget.days));
    }
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 24),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Large text sends the pill to a line of its own.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MergeSemantics(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        m.name,
                        style: const TextStyle(
                          color: SceneColors.cream,
                          fontSize: 16,
                          height: 24 / 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(m.line, style: _soft),
                    ],
                  ),
                ),
              ),
              if (widget.showBreaks) _BreaksPill(left: widget.breaksLeft, onTap: widget.onBreaks),
            ],
          ),
          // The line above says the same, so it is for the eye only.
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: m.progress,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: SceneColors.cream,
              backgroundColor: SceneColors.flameFaint,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Flexible: under 346 dp seven times 38 does not fit.
              for (final date in weekOf(widget.today)) Flexible(child: _day(context, date, today)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _day(BuildContext context, DateTime date, String today) {
    const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final name = names[date.weekday - 1];
    final day = localDateString(date);
    final isToday = day == today;
    final state = isToday ? _shown!.$2 : dayState(day, today: today, days: widget.days);
    final symbol = state.symbol;
    final pops = isToday &&
        (state == DayState.checkedIn || state == DayState.onBreak) &&
        !MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [name, if (isToday) 'today', state.words].join(', '),
      child: SizedBox(
        width: 38,
        child: Column(
          children: [
            SizedBox(
              height: 36,
              // The shield is 38 high.
              child: OverflowBox(
                maxHeight: 38,
                // Never on the first frame: only a change pops.
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: pops ? 500 : 0),
                  reverseDuration: Duration.zero,
                  switchInCurve: const Cubic(.34, 1.5, .64, 1),
                  transitionBuilder: (child, pop) => FadeTransition(
                    opacity: pop,
                    child: ScaleTransition(
                        scale: Tween(begin: .3, end: 1.0).animate(pop), child: child),
                  ),
                  child: symbol == null
                      ? const SizedBox.shrink()
                      : HomeSymbolIcon.day(symbol, key: ValueKey((day, state))),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              name[0],
              style: _soft.copyWith(
                color: switch (state) {
                  _ when isToday => SceneColors.cream,
                  DayState.beforeJoined => SceneColors.faintText,
                  _ => null,
                },
                fontWeight: isToday ? FontWeight.bold : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "2 breaks left" with the shield, or "Take a break" while the number is
/// unknown. Opens the break sheet.
class _BreaksPill extends StatelessWidget {
  const _BreaksPill({required this.left, required this.onTap});

  final int? left;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = left == null ? 'Take a break' : '$left ${left == 1 ? 'break' : 'breaks'} left';
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      onTap: onTap,
      label: left == null ? text : '$text. Take a break',
      child: PressScale(
        onTap: onTap,
        // The pill is 32 high, the place to tap 48.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(
            constraints: const BoxConstraints(minHeight: 32),
            padding: const EdgeInsets.fromLTRB(6, 0, 12, 0),
            decoration: BoxDecoration(
              color: SceneColors.pill,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SceneColors.pillEdge),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HomeSymbolIcon.shield(width: 22),
                const SizedBox(width: 4),
                Text(text,
                    style: const TextStyle(
                        color: SceneColors.cream, fontSize: 12, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
