import 'package:flutter/material.dart';

class PhotoCounter extends StatelessWidget {
  final int count;
  final int max;

  const PhotoCounter({
    super.key,
    required this.count,
    this.max = 50,
  });

  @override
  Widget build(BuildContext context) {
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
          color: Colors.black.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$count / $max장',
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
      ),
    );
  }
}
