// lib/features/capture/ar_capture_intro_sheet.dart
import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_button.dart';

/// 첫 촬영 전 한 장짜리 체크리스트. '다시 보지 않기'를 골랐으면 true.
Future<bool> showArCaptureIntro(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => const _IntroSheet(),
  );
  return result ?? false;
}

class _IntroSheet extends StatefulWidget {
  const _IntroSheet();
  @override
  State<_IntroSheet> createState() => _IntroSheetState();
}

class _IntroSheetState extends State<_IntroSheet> {
  bool _dontShow = false;

  static const _items = [
    (Icons.lightbulb_outline, '조명을 모두 켜 주세요'),
    (Icons.door_front_door_outlined, '문과 커튼을 열어 두세요'),
    (Icons.add_location_alt_outlined, '먼저 바닥을 비추고, 방 모서리 4곳에 가운데 표시를 맞춰 [모서리 찍기]'),
    (Icons.swipe, '휴대폰을 옆으로 한 뼘씩 옮기고 잠깐 멈추세요. 멈추면 찍혀요'),
    (Icons.straighten, '갈 수 있는 곳에서 벽을 보고 찍으면 돼요. 멀리 걸을 필요 없어요'),
    (Icons.chair_outlined, '흰 벽만 찍지 말고 가구·모서리가 함께 보이게 해 주세요'),
    (Icons.height, '같은 자리라도 허리 높이로 한 번 더 찍으면 3D가 좋아져요'),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          GeckoDimensions.lg,
          GeckoDimensions.lg,
          GeckoDimensions.lg,
          GeckoDimensions.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '촬영 전에 확인해 주세요',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: GeckoDimensions.xs),
            Text(
              '화면의 빨간 곳이 사라지도록 비추며 찍어 주세요. 노란 곳은 한 번 더, 다른 각도에서.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: GeckoColors.textSecondary,
              ),
            ),
            const SizedBox(height: GeckoDimensions.md),
            for (final (icon, text) in _items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(icon, color: GeckoColors.secondary, size: 22),
                    const SizedBox(width: GeckoDimensions.sm),
                    Expanded(child: Text(text)),
                  ],
                ),
              ),
            const SizedBox(height: GeckoDimensions.sm),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _dontShow,
              onChanged: (v) => setState(() => _dontShow = v ?? false),
              title: const Text('다시 보지 않기'),
            ),
            GeckoPrimaryButton(
              text: '시작하기',
              onPressed: () => Navigator.of(context).pop(_dontShow),
            ),
          ],
        ),
      ),
    );
  }
}
