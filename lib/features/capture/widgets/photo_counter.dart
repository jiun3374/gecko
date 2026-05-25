import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

class PhotoCounter extends StatelessWidget {
  final int count;
  final int min;
  final int max;

  const PhotoCounter({
    super.key,
    required this.count,
    this.min = 20,
    this.max = 150,
  });

  @override
  Widget build(BuildContext context) {
    final reachedMin = count >= min;
    final reachedMax = count >= max;

    final Color bg;
    if (reachedMax) {
      bg = GeckoColors.warning.withValues(alpha: 0.85);
    } else if (reachedMin) {
      bg = GeckoColors.success.withValues(alpha: 0.85);
    } else {
      bg = Colors.black.withValues(alpha: 0.45);
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: animation,
        child: child,
      ),
      child: Container(
        key: ValueKey(count),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          reachedMin ? '$count / $max장' : '$count / 최소 $min장',
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
      ),
    );
  }
}
