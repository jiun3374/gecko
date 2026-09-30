import 'dart:ui';

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_dimensions.dart';

/// 다크 글래스모피즘 카드.
/// BackdropFilter blur + 반투명 화이트 오버레이 + 1px 보더.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double blur;
  final double radius;
  final bool strong;
  final VoidCallback? onTap;
  final Color? tint;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(GeckoDimensions.md),
    this.blur = 20,
    this.radius = GeckoDimensions.radiusLg,
    this.strong = false,
    this.onTap,
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final fill = tint ??
        (strong ? GeckoColors.glassFillStrong : GeckoColors.glassFill);
    final border =
        strong ? GeckoColors.glassBorderStrong : GeckoColors.glassBorder;

    Widget content = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: border, width: 1),
            // 위쪽 하이라이트 + 아래쪽 그림자로 입체감
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          padding: padding,
          child: child,
        ),
      ),
    );

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: content,
        ),
      );
    }

    return content;
  }
}

/// 앱 전역 배경. 딥 네이비 그라데이션 + 모서리 컬러 글로우.
/// Scaffold body 안에 Stack으로 깔거나, 단독 위젯으로 전체 화면을 감쌀 수 있습니다.
class GlassBackdrop extends StatelessWidget {
  final Widget child;
  final bool showGlows;

  const GlassBackdrop({
    super.key,
    required this.child,
    this.showGlows = true,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: GeckoColors.appBackdrop),
      child: Stack(
        children: [
          if (showGlows) ...[
            Positioned(
              top: -120,
              left: -80,
              child: Container(
                width: 360,
                height: 360,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: GeckoColors.tealGlow,
                ),
              ),
            ),
            Positioned(
              bottom: -160,
              right: -100,
              child: Container(
                width: 420,
                height: 420,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: GeckoColors.orangeGlow,
                ),
              ),
            ),
          ],
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

/// 테마 적응형 배경. 라이트=웜 화이트 + 로즈/골드 코너 글로우,
/// 다크=네이비 그라데이션 + 블루 글로우. Scaffold를 투명으로 두고
/// body를 이 위젯으로 감싸면 모든 화면이 은은한 깊이감을 얻는다.
class GeckoBackdrop extends StatelessWidget {
  final Widget child;
  final bool showGlows;

  const GeckoBackdrop({
    super.key,
    required this.child,
    this.showGlows = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return GlassBackdrop(showGlows: showGlows, child: child);
    }
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: GeckoColors.lightBackdrop),
      child: Stack(
        children: [
          if (showGlows) ...[
            Positioned(
              top: -140,
              right: -120,
              child: Container(
                width: 380,
                height: 380,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: GeckoColors.lightGlowRose,
                ),
              ),
            ),
            Positioned(
              bottom: -180,
              left: -120,
              child: Container(
                width: 420,
                height: 420,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: GeckoColors.lightGlowGold,
                ),
              ),
            ),
          ],
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}
