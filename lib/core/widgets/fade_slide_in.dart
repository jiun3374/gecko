import 'package:flutter/material.dart';

import '../constants/app_motion.dart';

/// 진입 시 아래에서 살짝 떠오르며 페이드인하는 래퍼.
/// 리스트에서 [index]를 주면 stagger(순차 등장) 효과가 난다.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration duration;

  /// 떠오르는 시작 오프셋(px).
  final double offset;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = GeckoMotion.slow,
    this.offset = 18,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: GeckoMotion.standard,
  );

  @override
  void initState() {
    super.initState();
    final delay = GeckoMotion.staggerStep * widget.index;
    Future.delayed(delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder:
          (context, child) => Opacity(
            opacity: _t.value,
            child: Transform.translate(
              offset: Offset(0, (1 - _t.value) * widget.offset),
              child: child,
            ),
          ),
      child: widget.child,
    );
  }
}
