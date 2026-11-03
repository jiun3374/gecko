import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_dimensions.dart';
import '../constants/app_motion.dart';

/// 프리미엄 미니멀 카드 (라이트 모드 기준).
/// 따뜻한 틴트 섀도우 + 넉넉한 radius + 탭 시 살짝 눌리는 press 효과.
/// 다크 모드에서도 자연스럽도록 표면색은 테마에서 가져온다.
class SoftCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;
  final Color? color;
  final bool strong;

  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(GeckoDimensions.md),
    this.onTap,
    this.radius = GeckoDimensions.radiusLg,
    this.color,
    this.strong = false,
  });

  @override
  State<SoftCard> createState() => _SoftCardState();
}

class _SoftCardState extends State<SoftCard> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (widget.onTap == null) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = widget.color ?? Theme.of(context).colorScheme.surface;

    // 라이트: 화이트 + 얇은 보더(플랫, 그림자 없음). 다크: 글래스.
    final List<BoxShadow> shadows =
        isDark
            ? <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: _pressed ? 0.18 : 0.28),
                blurRadius: _pressed ? 12 : 22,
                offset: Offset(0, _pressed ? 4 : 10),
              ),
            ]
            : const <BoxShadow>[];

    final border =
        isDark
            ? Border.all(color: GeckoColors.glassBorder)
            : Border.all(color: GeckoColors.border, width: 1);

    final pressedOverlay =
        !isDark && _pressed ? GeckoColors.surfaceVariant : surface;

    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: GeckoMotion.fast,
      curve: GeckoMotion.standard,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: pressedOverlay,
          borderRadius: BorderRadius.circular(widget.radius),
          border: border,
          boxShadow: shadows,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            onTapDown: (_) => _setPressed(true),
            onTapCancel: () => _setPressed(false),
            onTapUp: (_) => _setPressed(false),
            borderRadius: BorderRadius.circular(widget.radius),
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}
