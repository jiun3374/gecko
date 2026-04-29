import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../models/capture_mode.dart';
import '../../models/scan_status.dart';
import 'home_provider.dart';
import 'widgets/scan_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) context.read<HomeProvider>().loadSessions();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<HomeProvider>();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          'Gecko',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
            color: GeckoColors.glassText,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.view_in_ar,
                color: GeckoColors.glassText),
            onPressed: () => context.push('/viewer/cube_test'),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined,
                color: GeckoColors.glassText),
            onPressed: () => context.push('/settings'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: GlassBackdrop(
        child: provider.isLoading
            ? const Center(
                child: CircularProgressIndicator(
                    color: GeckoColors.primaryLight),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  GeckoDimensions.md,
                  MediaQuery.of(context).padding.top +
                      GeckoDimensions.appBarHeight +
                      GeckoDimensions.sm,
                  GeckoDimensions.md,
                  GeckoDimensions.xxl + GeckoDimensions.lg,
                ),
                children: [
                  _LiveDemoHero(onTap: () => context.push('/live')),
                  const SizedBox(height: GeckoDimensions.md),
                  _SectionHeader(label: '내 스캔'),
                  const SizedBox(height: GeckoDimensions.sm),
                  _DemoScanCard(onTap: () => context.push('/demo')),
                  if (provider.sessions.isNotEmpty) ...[
                    for (final session in provider.sessions) ...[
                      const SizedBox(height: GeckoDimensions.sm),
                      ScanCard(
                        session: session,
                        onTap: () {
                          switch (session.status) {
                            case ScanStatus.completed:
                              context.push('/viewer/${session.id}');
                            case ScanStatus.processing:
                              context.push('/processing/${session.id}');
                            case ScanStatus.readyToUpload:
                            case ScanStatus.uploading:
                              context.push('/upload/${session.id}');
                            case ScanStatus.created:
                            case ScanStatus.capturing:
                              context.push('/capture/${session.id}');
                            case ScanStatus.failed:
                              context.push('/upload/${session.id}');
                          }
                        },
                        onDelete: () =>
                            _confirmDelete(session.id, session.name),
                      ),
                    ],
                  ],
                ],
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showNewScanDialog,
        backgroundColor: GeckoColors.primary,
        foregroundColor: Colors.white,
        elevation: 4,
        icon: const Icon(Icons.camera_alt),
        label: const Text(
          '새 스캔',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  void _showNewScanDialog() {
    final controller = TextEditingController();
    CaptureMode selectedMode = CaptureMode.photo;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF161B2E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
            side: BorderSide(color: GeckoColors.glassBorder),
          ),
          title: const Text('새 스캔',
              style: TextStyle(color: GeckoColors.glassText)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                style: const TextStyle(color: GeckoColors.glassText),
                decoration: const InputDecoration(
                  hintText: '스캔 이름을 입력하세요',
                  hintStyle: TextStyle(color: GeckoColors.glassTextMuted),
                ),
                onSubmitted: (_) =>
                    _createScan(ctx, controller, selectedMode),
              ),
              const SizedBox(height: 16),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '촬영 방식',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: GeckoColors.glassTextMuted,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _buildModeOption(
                      icon: Icons.photo_camera,
                      label: '사진',
                      description: '여러 장 촬영',
                      isSelected: selectedMode == CaptureMode.photo,
                      onTap: () => setDialogState(
                          () => selectedMode = CaptureMode.photo),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildModeOption(
                      icon: Icons.videocam,
                      label: '동영상',
                      description: '영상 촬영',
                      isSelected: selectedMode == CaptureMode.video,
                      onTap: () => setDialogState(
                          () => selectedMode = CaptureMode.video),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소',
                  style: TextStyle(color: GeckoColors.glassTextMuted)),
            ),
            FilledButton(
              onPressed: () => _createScan(ctx, controller, selectedMode),
              child: const Text('시작'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeOption({
    required IconData icon,
    required String label,
    required String description,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? GeckoColors.primary.withValues(alpha: 0.18)
              : GeckoColors.glassFill,
          border: Border.all(
            color: isSelected
                ? GeckoColors.primaryLight
                : GeckoColors.glassBorder,
            width: isSelected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 28,
              color: isSelected
                  ? GeckoColors.primaryLight
                  : GeckoColors.glassTextMuted,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isSelected
                    ? GeckoColors.primaryLight
                    : GeckoColors.glassText,
              ),
            ),
            Text(
              description,
              style: const TextStyle(
                  fontSize: 11, color: GeckoColors.glassTextMuted),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createScan(
    BuildContext dialogContext,
    TextEditingController controller,
    CaptureMode mode,
  ) async {
    final name = controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(dialogContext);

    final scanId =
        await context.read<HomeProvider>().createSession(name, mode);
    if (mounted) {
      context.push('/capture/$scanId');
    }
  }

  void _confirmDelete(String scanId, String name) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161B2E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
          side: BorderSide(color: GeckoColors.glassBorder),
        ),
        title: const Text('스캔 삭제',
            style: TextStyle(color: GeckoColors.glassText)),
        content: Text(
          '"$name" 스캔과 모든 사진을 삭제하시겠습니까?',
          style: const TextStyle(color: GeckoColors.glassTextMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소',
                style: TextStyle(color: GeckoColors.glassTextMuted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: GeckoColors.error,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<HomeProvider>().deleteSession(scanId);
            },
            child: const Text('삭제'),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Hero: 라이브 학습 시연 카드
// ══════════════════════════════════════════════════════════════════════

class _LiveDemoHero extends StatelessWidget {
  final VoidCallback onTap;
  const _LiveDemoHero({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
        child: Container(
          padding: const EdgeInsets.all(GeckoDimensions.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
            gradient: const LinearGradient(
              colors: [
                Color(0xFF008E76),
                Color(0xFF00BFA5),
                Color(0xFF5DF2D6),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: GeckoColors.primary.withValues(alpha: 0.4),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusMd),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.3),
                  ),
                ),
                child: const Icon(
                  Icons.bolt,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: GeckoDimensions.md),
              const Expanded(
                child: Text(
                  '테스트 시연',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const Icon(
                Icons.arrow_forward_rounded,
                color: Colors.white,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Section Header
// ══════════════════════════════════════════════════════════════════════

class _SectionHeader extends StatelessWidget {
  final String label;
  const _SectionHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: GeckoDimensions.sm),
      child: Text(
        label,
        style: const TextStyle(
          color: GeckoColors.glassTextMuted,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.5,
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Demo scan card (글래스 톤)
// ══════════════════════════════════════════════════════════════════════

class _DemoScanCard extends StatelessWidget {
  final VoidCallback onTap;

  const _DemoScanCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
          child: Container(
            decoration: BoxDecoration(
              color: GeckoColors.glassFill,
              borderRadius:
                  BorderRadius.circular(GeckoDimensions.radiusLg),
              border: Border.all(color: GeckoColors.glassBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Image.asset(
                        'assets/images/demo_living_room.jpg',
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: GeckoColors.success
                              .withValues(alpha: 0.95),
                          borderRadius: BorderRadius.circular(
                            GeckoDimensions.radiusFull,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle,
                                color: Colors.white, size: 12),
                            SizedBox(width: 4),
                            Text(
                              '완료',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        height: 70,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.7),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Positioned(
                      bottom: 12,
                      left: 14,
                      child: Text(
                        '거실 스캔',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                          shadows: [
                            Shadow(
                              color: Colors.black54,
                              blurRadius: 4,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Row(
                    children: [
                      const _DemoMeta(
                        icon: Icons.calendar_today,
                        label: '2026.04.25',
                      ),
                      const SizedBox(width: 14),
                      const _DemoMeta(
                        icon: Icons.layers_outlined,
                        label: '587K verts',
                      ),
                      const SizedBox(width: 14),
                      const _DemoMeta(
                        icon: Icons.sd_storage_outlined,
                        label: '14.8 MB',
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.chevron_right,
                        color: GeckoColors.glassTextMuted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoMeta extends StatelessWidget {
  final IconData icon;
  final String label;

  const _DemoMeta({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: GeckoColors.glassTextMuted),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: GeckoColors.glassTextMuted,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
