import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../models/training_options.dart';

/// 업로드 전 품질 단계 선택(빠름·기본·고품질). [customLabel]이 있으면 개발자 옵션의 '직접' 칸을 더 보여준다.
/// 선택값: TrainingPreset.name 또는 'custom'.
class QualitySelector extends StatelessWidget {
  const QualitySelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.customLabel,
    this.enabled = true,
  });

  final String selected;
  final ValueChanged<String> onChanged;
  final String? customLabel;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final muted = dark ? GeckoColors.darkTextSecondary : GeckoColors.textSecondary;
    final border = dark ? GeckoColors.darkDivider : GeckoColors.border;

    Widget cell(String value, String title, String sub) {
      final on = selected == value;
      return Expanded(
        child: GestureDetector(
          onTap: enabled && !on ? () => onChanged(value) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              color: on
                  ? GeckoColors.secondary.withValues(alpha: dark ? 0.22 : 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
              border: Border.all(
                color: on ? GeckoColors.secondary : border,
                width: on ? 1.5 : 1,
              ),
            ),
            child: Column(
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: on ? GeckoColors.secondary : cs.onSurface)),
                const SizedBox(height: 2),
                Text(sub,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: muted)),
              ],
            ),
          ),
        ),
      );
    }

    final cells = <Widget>[
      for (final p in TrainingPreset.values) ...[
        cell(p.name, p.label, '${p.options.iterations ~/ 1000}k회'),
        const SizedBox(width: GeckoDimensions.sm),
      ],
      if (customLabel != null) cell('custom', '직접', customLabel!),
    ];
    if (customLabel == null) cells.removeLast();

    final desc = selected == 'custom'
        ? '개발자 옵션에서 정한 값으로 학습해요'
        : TrainingPreset.values.firstWhere((p) => p.name == selected,
                orElse: () => TrainingPreset.standard).description;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Text('3D 품질',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cs.onSurface)),
          const SizedBox(width: GeckoDimensions.sm),
          Expanded(
            child: Text(desc,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: muted)),
          ),
        ]),
        const SizedBox(height: GeckoDimensions.sm),
        Row(children: cells),
      ],
    );
  }
}
