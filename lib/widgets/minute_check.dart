import 'dart:async';

import 'package:flutter/material.dart';

import '../services/tab_refresh.dart';

/// Calls [onCheck] every minute while [tab] is what the user sees, and once
/// when it comes back into view, for what passed meanwhile. No timer runs with
/// another tab on screen, a page over this one, or the app in the background.
class MinuteCheck extends StatefulWidget {
  const MinuteCheck({super.key, required this.tab, required this.onCheck, required this.child});

  final AppTab tab;
  final VoidCallback onCheck;
  final Widget child;

  @override
  State<MinuteCheck> createState() => _MinuteCheckState();
}

class _MinuteCheckState extends State<MinuteCheck> {
  Timer? _timer;
  bool _covered = false, _away = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    shownTab.addListener(_update);
    _life = AppLifecycleListener(
      onHide: () {
        _away = true;
        _update();
      },
      onShow: () {
        _away = false;
        _update();
      },
    );
  }

  /// A page that covers this one turns its tickers off; a sheet does not.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _covered = !TickerMode.valuesOf(context).enabled;
    _update();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _life.dispose();
    shownTab.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final visible = !_covered && !_away && isShown(widget.tab);
    if (visible == (_timer != null)) return;
    _timer?.cancel();
    _timer = null;
    if (!visible) return;
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => widget.onCheck());
    // Not at once: this may be in the middle of a build.
    scheduleMicrotask(() {
      if (mounted) widget.onCheck();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
