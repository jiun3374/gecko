import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_button.dart';

/// 서버 처리 상태 화면
class ProcessingScreen extends StatelessWidget {
  final String scanId;

  const ProcessingScreen({super.key, required this.scanId});

  @override
  Widget build(BuildContext context) {
    // TODO: Provider 연결 후 실제 상태 폴링
    const progress = 0.45;
    const stage = '밀집 재구성 (Dense Reconstruction)';

    return Scaffold(
      appBar: AppBar(
        title: const Text('처리 중'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.go('/home'),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.lg),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Progress circle
            SizedBox(
              width: 160,
              height: 160,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 160,
                    height: 160,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 8,
                      backgroundColor: GeckoColors.primary.withValues(alpha: 0.15),
                      color: GeckoColors.primary,
                    ),
                  ),
                  Text(
                    '${(progress * 100).toInt()}%',
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      color: GeckoColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: GeckoDimensions.xl),

            const Text(
              '3D 모델 생성 중',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              stage,
              style: const TextStyle(
                fontSize: 14,
                color: GeckoColors.textSecondary,
              ),
            ),
            const SizedBox(height: GeckoDimensions.lg),

            // Processing steps
            _buildStep('사진 업로드', true),
            _buildStep('특징점 추출', true),
            _buildStep('특징점 매칭', true),
            _buildStep('희소 재구성', true),
            _buildStep('밀집 재구성', false, isCurrent: true),
            _buildStep('메시 생성', false),
            _buildStep('모델 변환', false),

            const Spacer(),

            Text(
              '처리가 완료되면 알려드릴게요.\n앱을 닫아도 서버에서 계속 처리됩니다.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: GeckoColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: GeckoDimensions.md),

            // Debug: 뷰어로 이동 (개발용)
            GeckoOutlinedButton(
              text: '뷰어 테스트 (개발용)',
              icon: Icons.view_in_ar,
              onPressed: () => context.push('/viewer/$scanId'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep(String label, bool completed, {bool isCurrent = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            completed
                ? Icons.check_circle
                : isCurrent
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
            size: 20,
            color: completed
                ? GeckoColors.success
                : isCurrent
                    ? GeckoColors.primary
                    : GeckoColors.textSecondary.withValues(alpha: 0.3),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
              color: completed || isCurrent
                  ? null
                  : GeckoColors.textSecondary.withValues(alpha: 0.5),
            ),
          ),
          if (isCurrent) ...[
            const SizedBox(width: 8),
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ],
      ),
    );
  }
}
