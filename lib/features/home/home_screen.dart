import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../models/capture_mode.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../models/video.dart';
import '../../services/local_storage_service.dart';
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
            // standalone Unity 풀스크린 진입. MainActivity.kt의 launchUnity 핸들러가
            // UnityPlayerActivity를 :Unity 별도 프로세스로 띄우면서, 가장 최근에 완성된
            // 모델 디렉토리 경로(loadPath)를 Intent extras로 전달.
            // UnityPlayerActivity가 3초 후 UnityPlayer.UnitySendMessage로
            // GeckoManager.OnMessage("LOAD_PATH:" + path) 호출 → 모델 로드.
            onPressed: () async {
              // 최신 정렬된 sessions에서 첫 번째 completed + modelPath 있는 항목
              String? loadPath;
              for (final s in provider.sessions) {
                if (s.status == ScanStatus.completed && s.modelPath != null) {
                  loadPath = s.modelPath;
                  break;
                }
              }
              try {
                await const MethodChannel('gecko/unity').invokeMethod(
                  'launchUnity',
                  loadPath != null ? {'loadPath': loadPath} : null,
                );
              } catch (e) {
                debugPrint('launchUnity 실패: $e');
              }
            },
          ),
          if (kDebugMode)
            IconButton(
              icon: const Icon(Icons.science_outlined,
                  color: GeckoColors.glassText),
              tooltip: '샘플 모델 로드 (디버그)',
              onPressed: _loadSampleModel,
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

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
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
                  _createScan(ctx, controller, CaptureMode.photo),
            ),
            const SizedBox(height: 12),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '촬영 방식을 선택하세요. 사진은 여러 장, 영상은 짧은 클립 1개를 보냅니다.',
                style: TextStyle(
                  fontSize: 12,
                  color: GeckoColors.glassTextMuted,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소',
                style: TextStyle(color: GeckoColors.glassTextMuted)),
          ),
          TextButton.icon(
            onPressed: () => _importFromGallery(ctx, controller),
            icon: const Icon(Icons.photo_library_outlined, size: 18),
            label: const Text('갤러리'),
          ),
          TextButton.icon(
            onPressed: () => _createScan(ctx, controller, CaptureMode.video),
            icon: const Icon(Icons.videocam_outlined, size: 18),
            label: const Text('영상'),
          ),
          FilledButton.icon(
            onPressed: () => _createScan(ctx, controller, CaptureMode.photo),
            icon: const Icon(Icons.photo_camera_outlined, size: 18),
            label: const Text('사진'),
          ),
        ],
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

  /// 갤러리/파일에서 영상 1개를 선택해 새 세션으로 생성 + 업로드 화면 직행.
  /// (촬영 단계 건너뜀)
  Future<void> _importFromGallery(
    BuildContext dialogContext,
    TextEditingController controller,
  ) async {
    final name = controller.text.trim();
    if (name.isEmpty) return;

    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(type: FileType.video);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('파일 선택 실패: $e')),
      );
      return;
    }
    if (result == null || result.files.isEmpty) return;
    final pickedPath = result.files.first.path;
    if (pickedPath == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('선택한 영상 경로를 읽을 수 없습니다')),
      );
      return;
    }

    if (!mounted) return;
    Navigator.pop(dialogContext);

    final homeProvider = context.read<HomeProvider>();
    final scanId =
        await homeProvider.createSession(name, CaptureMode.video);

    final storage = LocalStorageService();
    final dir = await storage.getScanDirectory(scanId);
    if (!await dir.exists()) await dir.create(recursive: true);
    final destPath = '${dir.path}/video.mp4';
    try {
      await File(pickedPath).copy(destPath);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('영상 복사 실패: $e')),
      );
      return;
    }

    final video = Video(
      id: const Uuid().v4(),
      scanId: scanId,
      filePath: destPath,
      capturedAt: DateTime.now(),
    );
    await storage.saveVideo(scanId, video);
    await homeProvider.updateSessionVideoPath(scanId, destPath);
    await homeProvider.updateSessionStatus(
        scanId, ScanStatus.readyToUpload);

    if (!mounted) return;
    context.push('/upload/$scanId');
  }

  /// [디버그 전용] assets/sample 의 PLY+cameras.json 을 새 세션 디렉토리로
  /// 복사하고 completed 세션으로 등록한 뒤 뷰어로 바로 진입한다.
  /// 서버/촬영 없이 viewer.html 렌더링을 단독 테스트하기 위한 진입점.
  Future<void> _loadSampleModel() async {
    final messenger = ScaffoldMessenger.of(context);
    final home = context.read<HomeProvider>();
    try {
      final scanId = const Uuid().v4();
      final storage = LocalStorageService();
      final dir = await storage.getScanDirectory(scanId);
      if (!await dir.exists()) await dir.create(recursive: true);

      final modelPath = '${dir.path}/model.ply';
      final camerasPath = '${dir.path}/cameras.json';
      final ply = await rootBundle.load('assets/sample/model.ply');
      await File(modelPath).writeAsBytes(ply.buffer.asUint8List());
      final cams = await rootBundle.load('assets/sample/cameras.json');
      await File(camerasPath).writeAsBytes(cams.buffer.asUint8List());

      await home.addOrUpdateSession(
        ScanSession(
          id: scanId,
          name: '샘플 모델 (디버그)',
          createdAt: DateTime.now(),
          captureMode: CaptureMode.video,
          status: ScanStatus.completed,
          modelPath: modelPath,
          camerasPath: camerasPath,
        ),
      );
      if (!mounted) return;
      context.push('/viewer/$scanId');
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('샘플 로드 실패: $e')),
      );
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
