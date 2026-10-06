import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';

/// 아직 구현 전인 탭/화면의 공용 "준비 중" 셸.
class ComingSoonScreen extends StatelessWidget {
  final String title;
  final IconData icon;
  const ComingSoonScreen({super.key, required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 116,
                height: 116,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      GeckoColors.roseGold.withValues(alpha: 0.14),
                      GeckoColors.roseGold.withValues(alpha: 0.0),
                    ],
                  ),
                ),
                child: Icon(
                  icon,
                  size: 52,
                  color: GeckoColors.roseGold.withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(height: GeckoDimensions.md),
              Text(
                '준비 중입니다',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: GeckoDimensions.xs),
              Text(
                '곧 제공될 기능이에요.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: cs.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
      )),
    );
  }
}
