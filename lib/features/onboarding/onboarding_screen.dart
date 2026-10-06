import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/constants/app_motion.dart';
import '../../core/widgets/gecko_button.dart';
import '../../services/local_storage_service.dart';

/// 최초 실행 온보딩 — 앱 핵심 가치 3장 소개.
/// 끝까지 보거나 건너뛰면 onboarding_seen 플래그를 저장하고 홈으로 이동.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  static const _pages = <_OnbData>[
    _OnbData(
      icon: Icons.photo_camera_outlined,
      accent: GeckoColors.roseGold,
      title: '시공의 모든 순간을 기록',
      body: '시공 전·중·후 현장을 사진과 영상으로\n빠르고 정확하게 남겨 보세요.',
    ),
    _OnbData(
      icon: Icons.compare_arrows_rounded,
      accent: GeckoColors.gold,
      title: '전·후를 나란히 비교',
      body: '같은 자리의 변화를 슬라이더로 겹쳐 보고\n고객에게 확실하게 증빙하세요.',
    ),
    _OnbData(
      icon: Icons.view_in_ar_outlined,
      accent: GeckoColors.primaryLight,
      title: '공간을 3D로 스캔',
      body: '영상 한 번으로 현장을 3D로 복원해\n언제든 다시 둘러볼 수 있습니다.',
    ),
  ];

  bool get _isLast => _page == _pages.length - 1;

  Future<void> _finish() async {
    await LocalStorageService().setOnboardingSeen();
    if (mounted) context.go('/auth');
  }

  void _next() {
    if (_isLast) {
      _finish();
    } else {
      _controller.nextPage(
        duration: GeckoMotion.base,
        curve: GeckoMotion.standard,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // 상단: 건너뛰기
            Align(
              alignment: Alignment.centerRight,
              child: AnimatedOpacity(
                opacity: _isLast ? 0 : 1,
                duration: GeckoMotion.fast,
                child: TextButton(
                  onPressed: _isLast ? null : _finish,
                  child: const Text('건너뛰기'),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                itemCount: _pages.length,
                itemBuilder: (context, i) => _OnbPage(data: _pages[i]),
              ),
            ),
            // 인디케이터
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_pages.length, (i) {
                final active = i == _page;
                return AnimatedContainer(
                  duration: GeckoMotion.base,
                  curve: GeckoMotion.standard,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color:
                        active
                            ? _pages[_page].accent
                            : GeckoColors.textSecondary.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(
                      GeckoDimensions.radiusFull,
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: GeckoDimensions.xl),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                GeckoDimensions.lg,
                0,
                GeckoDimensions.lg,
                GeckoDimensions.lg,
              ),
              child: GeckoPrimaryButton(
                text: _isLast ? '시작하기' : '다음',
                icon:
                    _isLast ? Icons.check_rounded : Icons.arrow_forward_rounded,
                onPressed: _next,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnbData {
  final IconData icon;
  final Color accent;
  final String title;
  final String body;
  const _OnbData({
    required this.icon,
    required this.accent,
    required this.title,
    required this.body,
  });
}

class _OnbPage extends StatelessWidget {
  final _OnbData data;
  const _OnbPage({required this.data});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: GeckoDimensions.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 히어로 일러스트 — 그라데이션 원 + 글로우 + 아이콘
          Container(
            width: 200,
            height: 200,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  data.accent.withValues(alpha: 0.18),
                  data.accent.withValues(alpha: 0.0),
                ],
              ),
            ),
            child: Center(
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: data.accent.withValues(alpha: 0.14),
                  boxShadow: [
                    BoxShadow(
                      color: data.accent.withValues(alpha: 0.25),
                      blurRadius: 30,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(data.icon, size: 56, color: data.accent),
              ),
            ),
          ),
          const SizedBox(height: GeckoDimensions.xxl),
          Text(
            data.title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: GeckoDimensions.md),
          Text(
            data.body,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.6),
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
