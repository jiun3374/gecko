import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import 'widgets/fake_point_cloud_viewer.dart';

/// 데모 상세 화면 (다크 글래스).
class DemoDetailScreen extends StatelessWidget {
  const DemoDetailScreen({super.key});

  static const String imagePath = 'assets/images/demo_living_room.jpg';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          '거실 스캔',
          style: TextStyle(
            color: GeckoColors.glassText,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined,
                color: GeckoColors.glassText),
            onPressed: () {},
          ),
          IconButton(
            icon: const Icon(Icons.more_vert,
                color: GeckoColors.glassText),
            onPressed: () {},
          ),
        ],
      ),
      body: GlassBackdrop(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              GeckoDimensions.md,
              GeckoDimensions.md,
              GeckoDimensions.md,
              GeckoDimensions.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildPhotoCard(context),
                const SizedBox(height: GeckoDimensions.md),
                _buildMetaRow(),
                const SizedBox(height: GeckoDimensions.lg),
                _buildSectionTitle('3D 모델'),
                const SizedBox(height: GeckoDimensions.sm),
                const AspectRatio(
                  aspectRatio: 16 / 11,
                  child: FakePointCloudViewer(),
                ),
                const SizedBox(height: GeckoDimensions.md),
                _buildModelInfo(),
                const SizedBox(height: GeckoDimensions.lg),
                _buildSectionTitle('처리 정보'),
                const SizedBox(height: GeckoDimensions.sm),
                _buildProcessingLog(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoCard(BuildContext context) {
    return GestureDetector(
      onTap: () => _openFullscreen(context),
      child: Hero(
        tag: 'demo-photo',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
          child: Stack(
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.asset(imagePath, fit: BoxFit.cover),
              ),
              Container(
                decoration: BoxDecoration(
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusLg),
                  border: Border.all(
                    color: GeckoColors.glassBorderStrong,
                  ),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(
                        GeckoDimensions.radiusSm),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.zoom_in,
                          color: Colors.white, size: 14),
                      SizedBox(width: 4),
                      Text(
                        '크게 보기',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetaRow() {
    return const Row(
      children: [
        _MetaChip(icon: Icons.calendar_today, label: '2026.04.25'),
        SizedBox(width: GeckoDimensions.sm),
        _MetaChip(icon: Icons.videocam_outlined, label: '00:42'),
        SizedBox(width: GeckoDimensions.sm),
        _MetaChip(
          icon: Icons.check_circle,
          label: '완료',
          color: GeckoColors.primaryLight,
        ),
      ],
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.5,
          color: GeckoColors.glassTextMuted,
        ),
      ),
    );
  }

  Widget _buildModelInfo() {
    return GlassCard(
      child: Column(
        children: const [
          _InfoRow(label: '포맷', value: 'PLY (Point Cloud)'),
          _InfoRow(label: '정점 수', value: '587,392'),
          _InfoRow(label: '파일 크기', value: '14.8 MB'),
          _InfoRow(label: '처리 엔진', value: 'gsplat'),
        ],
      ),
    );
  }

  Widget _buildProcessingLog() {
    return GlassCard(
      child: Column(
        children: const [
          _StageRow(label: '업로드', duration: '12s', done: true),
          _StageRow(
              label: '전처리 (프레임 추출)', duration: '08s', done: true),
          _StageRow(
              label: '학습 (3,000 iter)', duration: '01m 47s', done: true),
          _StageRow(
              label: 'PLY 추출',
              duration: '04s',
              done: true,
              isLast: true),
        ],
      ),
    );
  }

  void _openFullscreen(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (_, __, ___) => const _FullscreenPhoto(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }
}

class _FullscreenPhoto extends StatelessWidget {
  const _FullscreenPhoto();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(
            child: Hero(
              tag: 'demo-photo',
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5,
                child: Image.asset(DemoDetailScreen.imagePath),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            right: 8,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 28),
              onPressed: () => context.pop(),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _MetaChip({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? GeckoColors.glassTextMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
        border: Border.all(color: c.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: c),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: c,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: GeckoColors.glassTextMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: GeckoColors.glassText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StageRow extends StatelessWidget {
  final String label;
  final String duration;
  final bool done;
  final bool isLast;

  const _StageRow({
    required this.label,
    required this.duration,
    required this.done,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Icon(
              done ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 18,
              color: done
                  ? GeckoColors.primaryLight
                  : GeckoColors.glassTextMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  color: GeckoColors.glassText,
                ),
              ),
            ),
            Text(
              duration,
              style: const TextStyle(
                fontSize: 12,
                color: GeckoColors.glassTextMuted,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (!isLast)
          Padding(
            padding: const EdgeInsets.only(left: 9, top: 4, bottom: 4),
            child: Container(
              width: 1,
              height: 12,
              color: GeckoColors.glassBorder,
            ),
          ),
      ],
    );
  }
}
