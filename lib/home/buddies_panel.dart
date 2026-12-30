import 'dart:ui' show ImageFilter, clampDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/tab_refresh.dart';
import 'buddies_search.dart';
import 'glass_card.dart' show GlassShadow;
import 'scene_colors.dart';

/// What lies under the header of Buddies: the [headline] on the scene, and the
/// midnight panel over it. The panel rests at [top] and opens to the header:
/// by a drag, its handle or, to close, the back button. While it rests, a pull
/// down on the scene or the list refreshes.
class BuddiesPanel extends StatefulWidget {
  /// [moves] cannot change: give another key for that.
  const BuddiesPanel({
    super.key,
    required this.top,
    required this.height,
    required this.moves,
    required this.search,
    required this.onRefresh,
    required this.headline,
    required this.builder,
  });

  final double top, height;

  /// False with no buddies, or no room to open: the panel stands still and has
  /// no handle.
  final bool moves;

  /// Opens the panel; cleared when the panel closes.
  final BuddiesSearch search;
  final RefreshCallback onRefresh;
  final Widget headline;

  /// What lies on the panel, under the midnight theme. Its list takes the
  /// controller, or the panel cannot move; null when it stands still. [open] is
  /// 0 at rest and 1 when up, and 1 when the panel stands still.
  final Widget Function(BuildContext context, ScrollController? list, ValueListenable<double> open) builder;

  static const moveTime = Duration(milliseconds: 380);

  @override
  State<BuddiesPanel> createState() => _BuddiesPanelState();
}

class _BuddiesPanelState extends State<BuddiesPanel> {
  static const _curve = Cubic(.22, 1, .36, 1);

  final _sheet = DraggableScrollableController();
  ScrollController? _list;

  /// 0 at rest, 1 when up.
  final _open = ValueNotifier<double>(0);

  /// Kept: a new one would give the list a new position, and that stops the
  /// panel wherever it is.
  late ThemeData _theme;

  double get _rest => 1 - widget.top / widget.height;

  @override
  void initState() {
    super.initState();
    _sheet.addListener(_follow);
    widget.search.addListener(_searchAsked);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _theme = midnightTheme(context);
  }

  @override
  void didUpdateWidget(BuddiesPanel old) {
    super.didUpdateWidget(old);
    if (!widget.moves || (widget.top == old.top && widget.height == old.height)) return;
    // The header grew, or the screen changed: a resting panel rests at the new place.
    final resting = _open.value == 0;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_sheet.isAttached) return;
      if (resting) _sheet.jumpTo(_rest);
      _follow();
    });
  }

  @override
  void dispose() {
    widget.search.removeListener(_searchAsked);
    _sheet.dispose();
    _open.dispose();
    super.dispose();
  }

  void _follow() {
    // The sheet also speaks up while it is being built.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _follow());
      return;
    }
    if (!mounted || !_sheet.isAttached) return;
    final before = _open.value;
    _open.value = clampDouble((_sheet.size - _rest) / (1 - _rest), 0, 1);
    if (_open.value >= before) return;
    // On its way down the keyboard goes, and once closed the text.
    _open.value == 0 ? widget.search.clear() : widget.search.focus.unfocus();
  }

  void _searchAsked() {
    final focus = widget.search.focus;
    if (focus.hasFocus) {
      // Back may have put the keyboard away and left the focus.
      focus.context?.findAncestorStateOfType<EditableTextState>()?.requestKeyboard();
    } else {
      // At rest there is no field yet: it takes the focus when it appears.
      focus.requestFocus();
    }
    _moveTo(up: true);
  }

  void _moveTo({required bool up}) {
    if (!_sheet.isAttached) return;
    final to = up ? 1.0 : _rest;
    // A resting list stands at its top, or the next drag would scroll it.
    final list = up || (_list?.offset ?? 0) == 0 ? null : _list;
    if (MediaQuery.disableAnimationsOf(context)) {
      _sheet.jumpTo(to);
      list?.jumpTo(0);
    } else {
      _sheet.animateTo(to, duration: BuddiesPanel.moveTime, curve: _curve);
      list?.animateTo(0, duration: BuddiesPanel.moveTime, curve: _curve);
    }
  }

  void _dragged(DragUpdateDetails d) {
    if (_sheet.isAttached) _sheet.jumpTo(clampDouble(_sheet.size - d.delta.dy / widget.height, _rest, 1));
  }

  void _released(DragEndDetails d) {
    final speed = d.velocity.pixelsPerSecond.dy;
    _moveTo(up: speed.abs() > 300 ? speed < 0 : _open.value > .5);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: widget.onRefresh,
        color: nightColors.avatarRing,
        backgroundColor: MidnightColors.card,
        // Only a pull that starts at rest. The end always counts, or a drag that
        // opened the panel would stay half a pull.
        notificationPredicate: (n) => n.depth == 0 && (n is ScrollEndNotification || _open.value == 0),
        child: Stack(children: [
          Positioned(left: 0, right: 0, top: 0, height: widget.top, child: _scene()),
          // The clip keeps the shadow off the header.
          Positioned.fill(child: ClipRect(child: widget.moves ? _sheetOnScene(context) : _still())),
        ]),
      );

  Widget _scene() => ValueListenableBuilder(
        valueListenable: _open,
        // Gone before the panel reaches it.
        builder: (_, open, child) => Opacity(opacity: clampDouble(1 - open / .6, 0, 1), child: child),
        child: ScrollConfiguration(
          behavior: const ScrollBehavior().copyWith(overscroll: false, scrollbars: false),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
            child: SizedBox(height: widget.top, child: widget.headline),
          ),
        ),
      );

  Widget _still() => Padding(
        padding: EdgeInsets.only(top: widget.top),
        child: _Surface(open: 0, child: _onPanel(null, const AlwaysStoppedAnimation(1))),
      );

  Widget _onPanel(ScrollController? list, ValueListenable<double> open) => Theme(
        data: _theme,
        child: Material(
          type: MaterialType.transparency,
          child: Builder(builder: (context) => widget.builder(context, list, open)),
        ),
      );

  Widget _sheetOnScene(BuildContext context) => Stack(children: [
        ListenableBuilder(
          listenable: Listenable.merge([_open, shownTab]),
          // Kept alive behind the other tabs: back is theirs there.
          builder: (_, _) => PopScope(
            canPop: _open.value == 0 || !isShown(AppTab.friends),
            onPopInvokedWithResult: (popped, _) {
              if (!popped && isShown(AppTab.friends)) _moveTo(up: false);
            },
            child: const SizedBox.shrink(),
          ),
        ),
        DraggableScrollableSheet(
          controller: _sheet,
          initialChildSize: _rest,
          minChildSize: _rest,
          maxChildSize: 1,
          snap: true,
          // It cannot be zero: this is over in the next frame.
          snapAnimationDuration:
              MediaQuery.disableAnimationsOf(context) ? const Duration(milliseconds: 1) : null,
          builder: (_, list) {
            _list = list;
            return ValueListenableBuilder(
              valueListenable: _open,
              builder: (_, open, child) => _Surface(open: open, child: child!),
              child: GestureDetector(
                // For the handle and the tabs; on the list, the list's own drag wins.
                excludeFromSemantics: true,
                onVerticalDragUpdate: _dragged,
                onVerticalDragEnd: _released,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _handle(),
                  Expanded(child: _onPanel(list, _open)),
                ]),
              ),
            );
          },
        ),
      ]);

  /// 24 high as in the mockup, over the full width: the owner's exception to 48.
  Widget _handle() => ValueListenableBuilder(
        valueListenable: _open,
        builder: (_, open, child) {
          final up = open >= .5;
          void toggle() => _moveTo(up: !up);
          return Semantics(
            container: true,
            button: true,
            label: up ? 'Close the chat list' : 'Open the chat list',
            onTap: toggle,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: toggle,
              child: child,
            ),
          );
        },
        child: const SizedBox(
          key: ValueKey('panelHandle'),
          height: 24,
          child: Center(
            child: SizedBox(
              width: 40,
              height: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: MidnightColors.muted,
                  borderRadius: BorderRadius.all(Radius.circular(2)),
                ),
              ),
            ),
          ),
        ),
      );
}

/// The panel itself: solid at rest, see-through when up.
class _Surface extends StatelessWidget {
  const _Surface({required this.open, required this.child});

  final double open;
  final Widget child;

  static const _shape = BorderRadius.vertical(top: Radius.circular(28));

  static final _blur = ImageFilter.compose(
    outer: const ColorFilter.matrix([
      // Saturation 1.5.
      1.3937, -.3576, -.0361, 0, 0, //
      -.1063, 1.1424, -.0361, 0, 0, //
      -.1063, -.3576, 1.4639, 0, 0, //
      0, 0, 0, 1, 0, //
    ]),
    inner: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
  );

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: const GlassShadow(_shape, offset: Offset(0, -8)),
        child: ClipRRect(
          borderRadius: _shape,
          child: BackdropFilter(
            enabled: kBuddiesGlass && open > 0,
            filter: _blur,
            child: DecoratedBox(
              key: const ValueKey('panelSurface'),
              decoration: BoxDecoration(
                color: Color.lerp(MidnightColors.panel, MidnightColors.panelUp, open),
                border: kBuddiesGlass
                    ? Border(top: BorderSide(color: MidnightColors.text.withValues(alpha: .2 * open)))
                    : null,
              ),
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      );
}
