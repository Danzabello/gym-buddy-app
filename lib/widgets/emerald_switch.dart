import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 52x32 track. ON: accent fill, dark knob. OFF: 2px outline, subtle knob.
/// A switch that turns on after a delay (the staggered flip on grant) is just
/// this widget receiving `on: true` with a later start; the state, not the
/// caller, owns the timer. Colour and transform only.
class EmeraldSwitch extends StatefulWidget {
  final bool on;
  final Duration delay;
  const EmeraldSwitch({super.key, required this.on, this.delay = Duration.zero});

  @override
  State<EmeraldSwitch> createState() => _EmeraldSwitchState();
}

class _EmeraldSwitchState extends State<EmeraldSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: widget.on ? 1 : 0);
  Timer? _timer;

  @override
  void didUpdateWidget(EmeraldSwitch old) {
    super.didUpdateWidget(old);
    if (old.on == widget.on) return;
    _timer?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = widget.on ? 1 : 0;
    } else if (widget.on) {
      _timer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = AppColors.of(context);
    // No dedicated outline token yet; statusInfo (info) is the closest hue.
    final outline = c.info;
    final knobOff = c.subtleText;
    final knobOn = Theme.of(context).scaffoldBackgroundColor;
    return ExcludeSemantics(
      child: SizedBox(
        width: 52,
        height: 48,
        child: Center(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = Curves.easeOut.transform(_c.value);
              final slide = Curves.easeOutBack.transform(_c.value);
              return Container(
                width: 52,
                height: 32,
                decoration: BoxDecoration(
                  color: Color.lerp(Colors.transparent, cs.primary, t),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: Color.lerp(outline, cs.primary, t)!, width: 2),
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Transform.translate(
                    offset: Offset(2 + 20 * slide, 0),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Color.lerp(knobOff, knobOn, t),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
