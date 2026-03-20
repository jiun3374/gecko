import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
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
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('새 스캔'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '스캔 이름을 입력하세요',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _createScan(ctx, controller),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => _createScan(ctx, controller),
            child: const Text('시작'),
          ),
        ],
      ),
    );
  }

  Future<void> _createScan(
    BuildContext dialogContext,
    TextEditingController controller,
  ) async {
    final name = controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(dialogContext);

    final scanId = await context.read<HomeProvider>().createSession(name);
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
