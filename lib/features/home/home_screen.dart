import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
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
    // 화면 진입 시 세션 새로고침
    Future.microtask(() {
      if (mounted) context.read<HomeProvider>().loadSessions();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<HomeProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Gecko',
          style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1),
        ),
        actions: [
          // Unity 직접 실행 테스트 (나중에 제거)
          IconButton(
            icon: const Icon(Icons.view_in_ar),
            onPressed: () async {
              try {
                await const MethodChannel('gecko/unity')
                    .invokeMethod('launchUnity');
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Unity 실행 실패: $e')),
                  );
                }
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: provider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : provider.sessions.isEmpty
              ? _buildEmptyState(context)
              : ListView.builder(
                  padding: const EdgeInsets.all(GeckoDimensions.md),
                  itemCount: provider.sessions.length,
                  itemBuilder: (context, index) {
                    final session = provider.sessions[index];
                    return Padding(
                      padding:
                          const EdgeInsets.only(bottom: GeckoDimensions.sm),
                      child: ScanCard(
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
                        onDelete: () => _confirmDelete(session.id, session.name),
                      ),
                    );
                  },
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showNewScanDialog(),
        backgroundColor: GeckoColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.camera_alt),
        label: const Text('새 스캔'),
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
          title: const Text('새 스캔'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: '스캔 이름을 입력하세요',
                  border: OutlineInputBorder(),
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
                    color: GeckoColors.textSecondary,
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
              child: const Text('취소'),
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
              ? GeckoColors.primary.withValues(alpha: 0.1)
              : Colors.transparent,
          border: Border.all(
            color: isSelected ? GeckoColors.primary : Colors.grey.shade300,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        ),
        child: Column(
          children: [
            Icon(icon,
                size: 28,
                color: isSelected
                    ? GeckoColors.primary
                    : GeckoColors.textSecondary),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isSelected ? GeckoColors.primary : null,
              ),
            ),
            Text(
              description,
              style: const TextStyle(
                  fontSize: 11, color: GeckoColors.textSecondary),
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
        title: const Text('스캔 삭제'),
        content: Text('"$name" 스캔과 모든 사진을 삭제하시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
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

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.view_in_ar_outlined,
            size: 80,
            color: GeckoColors.textSecondary.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          const Text(
            '아직 스캔이 없습니다',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: GeckoColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '카메라 버튼을 눌러 첫 번째 공간을 스캔해보세요',
            style: TextStyle(fontSize: 14, color: GeckoColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
