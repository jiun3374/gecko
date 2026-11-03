// lib/features/capture/widgets/capture_feedback_banner.dart
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../services/ar_capture/shot_trigger.dart';

String feedbackMessage(CaptureFeedback f) {
  switch (f) {
    case CaptureFeedback.initializing:
      return '폰을 좌우로 천천히 움직여 공간을 인식시켜 주세요';
    case CaptureFeedback.ok:
      return '좋아요, 빨간 곳 쪽으로 한 걸음 옮겨 주세요';
    case CaptureFeedback.holdStill:
      return '잠깐 멈춰 주세요 — 멈추면 찍혀요';
    case CaptureFeedback.lowTexture:
      return '무늬 없는 면이 많아요. 가구·모서리가 함께 보이게 비춰 주세요';
    case CaptureFeedback.trackingLost:
      return '공간을 다시 찾는 중이에요. 천천히 움직여 주세요';
    case CaptureFeedback.trackingLostLong:
      return '마지막으로 찍은 곳 쪽으로 천천히 돌아가 보세요';
    case CaptureFeedback.tooDark:
      return '너무 어두워요. 조명을 켜 주세요';
    case CaptureFeedback.tooFast:
      return '조금 더 천천히 움직여 주세요';
    case CaptureFeedback.rotatingInPlace:
      return '돌기만 하지 말고 휴대폰을 옆으로 옮겨 주세요';
    case CaptureFeedback.blurry:
      return '사진이 흐려서 다시 찍을게요. 폰을 안정적으로 들어 주세요';
    case CaptureFeedback.paused:
      return '일시정지됨 · 자동 촬영이 멈춰 있어요';
    case CaptureFeedback.maxReached:
      return '최대 장수에 도달했어요. 완료를 눌러 주세요';
  }
}

Color _tone(CaptureFeedback f) {
  switch (f) {
    case CaptureFeedback.ok:
      return GeckoColors.success;
    case CaptureFeedback.initializing:
    case CaptureFeedback.holdStill:
    case CaptureFeedback.paused:
    case CaptureFeedback.maxReached:
      return GeckoColors.info;
    case CaptureFeedback.trackingLostLong:
      return GeckoColors.error;
    case CaptureFeedback.trackingLost:
    case CaptureFeedback.tooDark:
    case CaptureFeedback.tooFast:
    case CaptureFeedback.rotatingInPlace:
    case CaptureFeedback.lowTexture:
    case CaptureFeedback.blurry:
      return GeckoColors.warning;
  }
}

/// 촬영 피드백 한 줄. 한 번에 하나만 보여준다.
class CaptureFeedbackBanner extends StatelessWidget {
  const CaptureFeedbackBanner({
    super.key,
    required this.feedback,
    this.error,
    this.message,
  });

  final CaptureFeedback feedback;
  final String? error;

  /// 단계 안내(공간 인식·계획 촬영). 위험 피드백(트래킹·어두움·속도)이 없을 때만 보인다.
  final String? message;

  static const _blocking = {
    CaptureFeedback.trackingLost,
    CaptureFeedback.trackingLostLong,
    CaptureFeedback.tooDark,
    CaptureFeedback.tooFast,
    CaptureFeedback.blurry,
  };

  @override
  Widget build(BuildContext context) {
    final useMessage =
        error == null && message != null && !_blocking.contains(feedback);
    final text = error ?? (useMessage ? message! : feedbackMessage(feedback));
    final tone =
        error != null
            ? GeckoColors.error
            : useMessage
            ? GeckoColors.info
            : _tone(feedback);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Container(
        key: ValueKey(text),
        padding: const EdgeInsets.symmetric(
          horizontal: GeckoDimensions.md,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: GeckoColors.darkBackground.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
          border: Border.all(color: tone.withValues(alpha: 0.9), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
            ),
            const SizedBox(width: GeckoDimensions.sm),
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: GeckoColors.glassText,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
