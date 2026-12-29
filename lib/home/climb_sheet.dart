import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/ai_disclosure_tag.dart';
import '../widgets/avatars/animated_coach_max.dart';
import '../widgets/user_avatar.dart';
import 'buddy_wheel.dart';
import 'checkin_ring.dart';
import 'home_sheet.dart';
import 'mountain_scene.dart';
import 'scene_colors.dart';

/// Somebody on the mountain, and the streak we have.
typedef Climber = ({WheelBuddy buddy, int days});

/// "Your climb": my buddies on the mountain, the longest streak at the top, and
/// Coach Max in the camp. [buddies] come in that order, four at most; the
/// places they leave free are [emptyLabel].
class ClimbSheet extends StatefulWidget {
  const ClimbSheet({
    super.key,
    required this.buddies,
    required this.coachMax,
    required this.emptyLabel,
    required this.onTap,
    required this.onEmpty,
    required this.onFilter,
    this.note,
    this.gone,
    this.wave = 0,
  });

  final List<Climber> buddies;
  final Climber? coachMax;
  final String emptyLabel;

  /// A tap on a face, with its streak and where the face is on the screen.
  final void Function(String streakId, Rect face) onTap;
  final VoidCallback onEmpty;
  final VoidCallback onFilter;

  /// What there is to say about the filter, for example that it was not saved.
  final ({String text, Color color})? note;

  /// The streak whose face has left the mountain.
  final String? gone;

  /// Another one makes the faces pop in again.
  final int wave;

  static const height = 688.0;

  /// The faces' centres on a phone 376 wide, from the top.
  static const places = [
    Offset(119, 172),
    Offset(274, 276),
    Offset(102, 380),
    Offset(274, 484),
    Offset(102, 588),
  ];

  static const _face = 72.0;

  @override
  State<ClimbSheet> createState() => _ClimbSheetState();
}

class _ClimbSheetState extends State<ClimbSheet> with SingleTickerProviderStateMixin {
  /// In ms: the first face when the climb opens, or once the filter has slid
  /// away; then one after another, from the top.
  static const _first = 120, _again = 340, _apart = 70, _each = 420;
  static const _bounce = Cubic(.34, 1.3, .64, 1);

  late final _pop = AnimationController(vsync: this);
  int? _lead;

  void _play(int lead) {
    _lead = lead;
    _pop.duration =
        Duration(milliseconds: lead + (ClimbSheet.places.length - 1) * _apart + _each);
    if (MediaQuery.disableAnimationsOf(context)) {
      _pop.value = 1;
    } else {
      _pop.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lead == null) _play(_first);
  }

  @override
  void didUpdateWidget(ClimbSheet old) {
    super.didUpdateWidget(old);
    if (old.wave != widget.wave) _play(_again);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  /// Place [i] from the top pops in, out of its face. Until it is there it
  /// takes no tap.
  Widget _popIn(int i, {required bool onTheRight, required Widget child}) => AnimatedBuilder(
        animation: _pop,
        builder: (_, child) {
          final at = _pop.value * _pop.duration!.inMilliseconds - _lead! - i * _apart;
          final t = (at / _each).clamp(0.0, 1.0);
          final p = _bounce.transform(t);
          return IgnorePointer(
            ignoring: t < 1,
            child: Opacity(
              opacity: p.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: .3 + .7 * p,
                alignment: onTheRight ? Alignment.centerLeft : Alignment.centerRight,
                origin: Offset(ClimbSheet._face / 2 * (onTheRight ? 1 : -1), 0),
                child: child,
              ),
            ),
          );
        },
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final ClimbSheet(:note, :coachMax, :buddies, :onFilter) = widget;
    const places = ClimbSheet.places, height = ClimbSheet.height;
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final at = [for (final p in places) Offset(p.dx * width / 376, p.dy)];
      return Stack(
        children: [
          SingleChildScrollView(
            child: SizedBox(
              height: height,
              width: width,
              child: CustomPaint(
                painter: _Mountain(at),
                child: Stack(
                  children: [
                    for (var i = 0; i < places.length; i++)
                      if (i < places.length - 1 || coachMax != null)
                        _place(i, at[i], width, switch (i) {
                          _ when i == places.length - 1 => coachMax,
                          _ when i < buddies.length => buddies[i],
                          _ => null,
                        }),
                    if (note != null)
                      Positioned(
                        left: 24,
                        right: 24,
                        top: 64,
                        height: 64,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topLeft,
                          child: SizedBox(
                            width: width - 48,
                            child: Semantics(
                              liveRegion: true,
                              container: true,
                              child: Text(note.text,
                                  style: TextStyle(
                                    color: note.color,
                                    shadows: SceneColors.textHalo,
                                    fontSize: 12,
                                    height: 16 / 12,
                                  )),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // Stays at the top of a short screen, where the mountain scrolls: a
          // swipe down on it always closes the sheet.
          Listener(
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 16, 12, 0),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    SceneColors.climbSky.first,
                    SceneColors.climbSky.first.withValues(alpha: 0),
                  ],
                  stops: const [.8, 1],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: SheetTitle('Your climb', actions: [
                (icon: Icons.tune_rounded, label: 'Choose who climbs', onTap: onFilter),
                (
                  icon: Icons.close_rounded,
                  label: 'Close',
                  onTap: () => Navigator.pop(context)
                ),
              ]),
            ),
          ),
        ],
      );
    });
  }

  /// A face at [center] with its words on the free side; [who] null is free.
  Widget _place(int i, Offset center, double width, Climber? who) {
    const face = ClimbSheet._face;
    final ClimbSheet(:emptyLabel, :onEmpty, :onTap, :gone) = widget;
    final onTheRight = i.isEven;
    final buddy = who?.buddy;
    final isIn = buddy != null && buddy.ring.isNotEmpty && buddy.ring.first.checkedIn;
    final days = who == null ? '' : '${who.days} ${who.days == 1 ? 'day' : 'days'}';
    void tap(BuildContext place) {
      if (buddy == null) return onEmpty();
      final box = place.findRenderObject()! as RenderBox;
      final corner = Offset(onTheRight ? 0 : box.size.width - face, (box.size.height - face) / 2);
      onTap(buddy.streakId, box.localToGlobal(corner) & const Size.square(face));
    }

    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: onTheRight ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        if (buddy != null)
          Text(days, style: _words.copyWith(fontSize: 24, height: 28 / 24)),
        Text(
          buddy?.name ?? emptyLabel,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: onTheRight ? TextAlign.left : TextAlign.right,
          style: _words,
        ),
        if (buddy != null && buddy.isCoachMax) const AiInlinePill(),
      ],
    );
    final row = [
      if (buddy == null)
        const _FreeFace()
      else if (buddy.streakId == gone)
        const SizedBox.square(dimension: face)
      else
        _Face(buddy: buddy, isIn: isIn),
      const SizedBox(width: 12),
      Expanded(
        // Very large text is drawn smaller, so nobody covers the next one.
        child: LayoutBuilder(
          builder: (_, box) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: onTheRight ? Alignment.centerLeft : Alignment.centerRight,
            child: SizedBox(width: box.maxWidth, child: words),
          ),
        ),
      ),
    ];
    return Positioned(
      left: onTheRight ? center.dx - face / 2 : 16,
      right: onTheRight ? 16 : width - center.dx - face / 2,
      top: center.dy - 52,
      height: 104, // up to the next place
      child: _popIn(
        i,
        onTheRight: onTheRight,
        child: Builder(
          builder: (place) => Semantics(
            container: true,
            button: true,
            label: buddy == null
                ? emptyLabel
                : '${buddy.spoken}, $days, ${isIn ? 'checked in' : 'not in yet'}',
            onTap: () => tap(place),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => tap(place),
              child: Row(children: onTheRight ? row : row.reversed.toList()),
            ),
          ),
        ),
      ),
    );
  }

  static const _words = TextStyle(
    color: SceneColors.cream,
    shadows: [Shadow(color: SceneColors.climbTextShadow, offset: Offset(0, 1), blurRadius: 6)],
    fontSize: 16,
    height: 20 / 16,
    letterSpacing: 0,
    fontWeight: FontWeight.bold,
  );
}

class _Face extends StatelessWidget {
  const _Face({required this.buddy, required this.isIn});

  final WheelBuddy buddy;
  final bool isIn;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: ClimbSheet._face,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            const SizedBox.expand(
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: SceneColors.nameplate),
              ),
            ),
            Opacity(
              opacity: isIn ? 1 : 0.6,
              child: ClipOval(
                child: buddy.isCoachMax
                    ? const AnimatedCoachMax(size: 44, animate: false)
                    : UserAvatar(avatarId: buddy.avatarId ?? 'avatar_1', size: 44, animated: false),
              ),
            ),
            CheckInRing(
              size: ClimbSheet._face,
              stroke: 4.5,
              segmentColors: [for (final half in buddy.ring) half.color],
              checkedIn: [for (final half in buddy.ring) half.checkedIn],
              track: SceneColors.faintLine,
            ),
            if (isIn)
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: SceneColors.checkedIn,
                    border: Border.all(color: SceneColors.sheet, width: 2),
                  ),
                  child: const Icon(Icons.check_rounded, size: 16, color: SceneColors.onButton),
                ),
              ),
          ],
        ),
      );
}

class _FreeFace extends StatelessWidget {
  const _FreeFace();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: SceneColors.nameplate),
        child: CustomPaint(
          painter: DashedCircle(),
          child: SizedBox.square(
            dimension: ClimbSheet._face,
            child: Icon(Icons.add_rounded, size: 24, color: SceneColors.cream),
          ),
        ),
      );
}

/// The mountain of the design, drawn on 412 x 768 and stretched to the sheet,
/// with the dotted path through the faces at [places].
class _Mountain extends CustomPainter {
  const _Mountain(this.places);

  final List<Offset> places;

  static const _stars = [
    (28.0, 112.0, 1.2, .7),
    (96.0, 86.0, 1.0, .5),
    (150.0, 120.0, 1.3, .7),
    (232.0, 96.0, 1.0, .5),
    (300.0, 118.0, 1.4, .8),
    (352.0, 92.0, 1.0, .6),
    (390.0, 140.0, 1.2, .6),
    (60.0, 168.0, 1.0, .4),
    (330.0, 176.0, 1.0, .5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const art = Size(412, 768);
    Paint down(List<Color> colors) => Paint()
      ..shader = LinearGradient(
        colors: colors,
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Offset.zero & art);
    void fill(String d, Color color) => canvas.drawPath(svgPath(d), Paint()..color = color);

    canvas
      ..save()
      ..scale(size.width / art.width, size.height / art.height)
      ..drawRect(Offset.zero & art, down(SceneColors.climbSky));
    for (final (x, y, r, opacity) in _stars) {
      canvas.drawCircle(
          Offset(x, y), r, Paint()..color = SceneColors.cream.withValues(alpha: opacity));
    }
    fill('M0 380L40 330L240 330L318 262L372 318L412 290V768H0Z', SceneColors.farRidge);
    canvas.drawPath(
      svgPath('M130 128L190 206L236 282L318 382L412 500V768H0V300L52 232Z'),
      down(SceneColors.climbMountain),
    );
    fill('M130 128L190 206L236 282L318 382L412 500V768H268L200 540L150 300Z',
        SceneColors.climbShade);
    fill('M130 128L178 190L162 214L144 196L128 222L110 200L92 214L82 192Z',
        SceneColors.climbSnow);
    canvas.drawLine(
      const Offset(130, 160),
      const Offset(130, 100),
      Paint()
        ..color = SceneColors.cream
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    fill('M131 100L162 110L131 121Z', SceneColors.flag);
    fill('M0 700L90 686L200 704L310 684L412 700V768H0Z', SceneColors.lowHill3);
    // The tent.
    fill('M330 644L366 696H294Z', SceneColors.tent);
    fill('M330 644L366 696H342Z', SceneColors.tentShade);
    fill('M330 666L342 696H318Z', SceneColors.flameCore);
    canvas.restore();

    final trail = Path()..moveTo(places.first.dx, places.first.dy);
    for (var i = 1; i < places.length; i++) {
      final a = places[i - 1], b = places[i], middle = (a.dy + b.dy) / 2;
      trail.cubicTo(a.dx, middle, b.dx, middle, b.dx, b.dy);
    }
    final dot = Paint()..color = SceneColors.cream;
    for (final part in trail.computeMetrics()) {
      for (var d = 0.0; d < part.length; d += 13) {
        canvas.drawCircle(part.getTangentForOffset(d)!.position, 2, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_Mountain old) => !listEquals(old.places, places);
}
