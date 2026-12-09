import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_dimensions.dart';
import '../constants/app_motion.dart';

/// 공용 팝업 — 부드러운 scale+fade 등장.
/// 모든 `showDialog(... AlertDialog ...)` 를 이 함수로 교체한다.
/// [child] 는 보통 [GeckoDialog] 위젯.
Future<T?> showGeckoDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: GeckoMotion.base,
    pageBuilder: (ctx, _, __) => Builder(builder: builder),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: GeckoMotion.standard);
      return FadeTransition(
        opacity: curved,
        child: Transform.scale(scale: 0.94 + 0.06 * curved.value, child: child),
      );
    },
  );
}

/// 프리미엄 미니멀 팝업 본문.
/// 선택적 아이콘 + 제목 + 본문 + 액션 버튼 행을 일관된 톤으로 렌더.
class GeckoDialog extends StatelessWidget {
  final String title;
  final String? message;
  final Widget? content;
  final List<Widget> actions;
  final IconData? icon;
  final Color? iconColor;

  const GeckoDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.actions = const [],
    this.icon,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tint = iconColor ?? cs.primary;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: GeckoDimensions.lg,
        vertical: GeckoDimensions.xl,
      ),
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
            // 헤더: 좌측 정렬 제목 + 작은 인라인 아이콘 (와이어프레임 모달 스타일)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(
                        GeckoDimensions.radiusMd,
                      ),
                    ),
                    child: Icon(icon, color: tint, size: 20),
                  ),
                  const SizedBox(width: GeckoDimensions.sm),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            if (message != null) ...[
              const SizedBox(height: GeckoDimensions.sm),
              Text(
                message!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: cs.onSurface.withValues(alpha: 0.65),
                  height: 1.45,
                ),
              ),
            ],
            if (content != null) ...[
              const SizedBox(height: GeckoDimensions.lg),
              content!,
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: GeckoDimensions.lg),
              _ActionFooter(actions: actions),
            ],
          ],
        ),
      ),
    );
  }
}

/// 액션 버튼 푸터. 2개 이하면 꽉 찬 가로 분할(취소|저장), 3개 이상은 우측 정렬.
class _ActionFooter extends StatelessWidget {
  final List<Widget> actions;
  const _ActionFooter({required this.actions});

  @override
  Widget build(BuildContext context) {
    if (actions.length <= 2) {
      final row = <Widget>[];
      for (var i = 0; i < actions.length; i++) {
        if (i > 0) row.add(const SizedBox(width: GeckoDimensions.sm));
        row.add(Expanded(child: actions[i]));
      }
      return Row(children: row);
    }
    final row = <Widget>[];
    for (var i = 0; i < actions.length; i++) {
      if (i > 0) row.add(const SizedBox(width: GeckoDimensions.xs));
      row.add(actions[i]);
    }
    return Row(mainAxisAlignment: MainAxisAlignment.end, children: row);
  }
}

/// 확인/취소 팝업 단축 함수. true=확인.
/// [destructive] 면 확인 버튼이 빨간색(삭제 등).
Future<bool> showGeckoConfirm({
  required BuildContext context,
  required String title,
  String? message,
  String confirmText = '확인',
  String cancelText = '취소',
  IconData? icon,
  bool destructive = false,
}) async {
  final result = await showGeckoDialog<bool>(
    context: context,
    builder:
        (ctx) => GeckoDialog(
          title: title,
          message: message,
          icon: icon ?? (destructive ? Icons.warning_amber_rounded : null),
          iconColor: destructive ? GeckoColors.error : null,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(cancelText),
            ),
            FilledButton(
              style:
                  destructive
                      ? FilledButton.styleFrom(
                        backgroundColor: GeckoColors.error,
                      )
                      : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirmText),
            ),
          ],
        ),
  );
  return result ?? false;
}
