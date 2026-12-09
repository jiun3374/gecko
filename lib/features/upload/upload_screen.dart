import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_button.dart';
import '../../models/capture_mode.dart';
import '../../models/scan_status.dart';
import '../../models/training_options.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/import_progress.dart';
import '../../services/local_storage_service.dart';
import '../../services/media_service.dart';
import '../capture/ar_capture_provider.dart';
import '../home/home_provider.dart';
import 'upload_provider.dart';
import 'widgets/photo_grid_tile.dart';
import 'widgets/quality_selector.dart';

class UploadScreen extends StatefulWidget {
  final String scanId;

  const UploadScreen({super.key, required this.scanId});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  static const int minPhotosRequired = ArCaptureProvider.minPhotos;
  static const int minImportedPhotos = 3;

  final _storage = LocalStorageService();

  /// 품질 단계: TrainingPreset.name 또는 'custom'(개발자 옵션)
  String _quality = TrainingPreset.standard.name;
  ({int iterations, String strategy})? _custom;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) context.read<UploadProvider>().loadPhotos(widget.scanId);
    });
    _loadQuality();
  }

  bool _albumSaved = false;
  bool _savingAlbum = false;

  /// 스캔 사진 전부를 폰 앨범(Pictures/Gecko/<스캔 이름>)으로 복사
  Future<void> _saveToAlbum() async {
    final provider = context.read<UploadProvider>();
    final session = context.read<HomeProvider>().getSession(widget.scanId);
    final paths = provider.photos.map((p) => p.filePath).toList();
    if (paths.isEmpty || _savingAlbum) return;
    if (_albumSaved) {
      final again = await showGeckoConfirm(
        context: context,
        title: '이미 앨범에 저장한 스캔이에요',
        message: '다시 저장하면 같은 사진이 한 번 더 들어가요. 그래도 저장할까요?',
        confirmText: '다시 저장',
      );
      if (again != true || !mounted) return;
    }
    setState(() => _savingAlbum = true);
    final progress = ImportProgress.show(context, message: '앨범에 저장 중... (${paths.length}장)');
    final messenger = ScaffoldMessenger.of(context);
    try {
      final stamp = (session?.createdAt ?? DateTime.now());
      final album =
          '${stamp.year}${stamp.month.toString().padLeft(2, '0')}${stamp.day.toString().padLeft(2, '0')} ${session?.name ?? '스캔'}';
      final n = await MediaService().saveToAlbum(paths, album: album);
      await _storage.markAlbumSaved(widget.scanId);
      if (mounted) setState(() => _albumSaved = true);
      messenger.showSnackBar(SnackBar(content: Text('앨범에 $n장 저장했어요 (Pictures/Gecko)')));
    } on MediaSaveException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('앨범 저장 실패: ${e.message}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('앨범 저장 실패: $e')));
    } finally {
      progress.close();
      if (mounted) setState(() => _savingAlbum = false);
    }
  }

  Future<void> _loadQuality() async {
    final saved0 = await _storage.isAlbumSaved(widget.scanId);
    if (mounted) setState(() => _albumSaved = saved0);
    final saved = await _storage.loadTrainingPreset();
    final custom = await _storage.loadCustomTraining();
    if (!mounted) return;
    setState(() {
      _custom = custom;
      final valid = TrainingPreset.values.any((p) => p.name == saved) ||
          (saved == 'custom' && custom != null);
      _quality = valid ? saved : TrainingPreset.standard.name;
    });
  }

  void _setQuality(String q) {
    setState(() => _quality = q);
    _storage.saveTrainingPreset(q);
  }

  /// 고른 품질 → 서버 학습 옵션. '직접'은 기본 단계에 반복 수·방식만 바꾼다.
  TrainingOptions get _trainingOptions {
    final c = _custom;
    if (_quality == 'custom' && c != null) {
      return TrainingPreset.standard.options
          .copyWith(iterations: c.iterations, strategy: c.strategy);
    }
    return TrainingPreset.values
        .firstWhere((p) => p.name == _quality, orElse: () => TrainingPreset.standard)
        .options;
  }

  Future<void> _startUpload() async {
    final homeProvider = context.read<HomeProvider>();
    final uploadProvider = context.read<UploadProvider>();
    final session = homeProvider.getSession(widget.scanId);
    if (session == null) return;

    // 상태 업데이트: uploading
    await homeProvider.updateSessionStatus(
        widget.scanId, ScanStatus.uploading);
    if (!mounted) return;

    await homeProvider.updateSessionPhotos(
      widget.scanId,
      uploadProvider.photoCount,
      uploadProvider.photos.isNotEmpty
          ? uploadProvider.photos.first.filePath
          : null,
    );
    if (!mounted) return;

    // 실제 업로드 실행 — 긴 업로드 중 화면이 꺼져 앱이 백그라운드로 가지 않게 한다.
    await _setWakelock(true);
    final String? serverId;
    try {
      serverId = await uploadProvider.uploadToServer(
        widget.scanId,
        session,
        onUploadScanCreated: (id) =>
            homeProvider.updateSessionUploadScanId(widget.scanId, id),
        training: _trainingOptions,
      );
    } finally {
      await _setWakelock(false);
    }
    if (!mounted) return;

    if (serverId != null) {
      // 성공: serverId 저장 → processing 화면으로 이동
      await homeProvider.updateSessionServerId(widget.scanId, serverId);
      await homeProvider.clearSessionUploadScanId(widget.scanId);
      if (!mounted) return;
      await homeProvider.updateSessionStatus(
          widget.scanId, ScanStatus.processing);
      if (mounted) context.push('/processing/${widget.scanId}');
    } else {
      // 실패: 상태를 failed로 변경 (에러 메시지는 provider가 보유)
      await homeProvider.updateSessionStatus(
          widget.scanId, ScanStatus.failed);
    }
  }

  Future<void> _setWakelock(bool on) async {
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {
      // 미지원 환경에서는 무시
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<UploadProvider>();
    // 갤러리에서 가져온 사진(위치 정보 없음)은 장수 제한을 느슨하게 — 서버 테스트용
    final isImported =
        provider.photos.isNotEmpty && provider.photos.every((p) => p.pose == null);
    final minPhotos = isImported ? minImportedPhotos : minPhotosRequired;
    final hasEnoughPhotos = provider.photoCount >= minPhotos;
    final canUpload =
        (hasEnoughPhotos || provider.hasVideo) && !provider.isUploading;
    final session = context.watch<HomeProvider>().getSession(widget.scanId);
    final interrupted = session?.uploadScanId != null &&
        !provider.isUploading &&
        session!.status != ScanStatus.processing &&
        session.status != ScanStatus.completed;
    final isPhotoSession = session?.captureMode == CaptureMode.photo;

    return Scaffold(
      appBar: GeckoAppBar(
        title: '미디어 검토',
        actions: [
          if (provider.photos.isNotEmpty && !provider.isUploading)
            IconButton(
              key: const ValueKey('save-album'),
              tooltip: _albumSaved ? '앨범에 저장됨 (다시 저장)' : '앨범에 저장',
              icon: Icon(_albumSaved ? Icons.collections_bookmark : Icons.save_alt),
              onPressed: _savingAlbum ? null : _saveToAlbum,
            ),
          if (isPhotoSession && !provider.isUploading)
            TextButton.icon(
              onPressed: () =>
                  context.pushReplacement('/capture/${widget.scanId}'),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('더 찍기'),
            ),
        ],
      ),
      body: SafeArea(top: false, child: Column(
        children: [
          // Photo grid
          Expanded(
            child: provider.isLoading
                ? const Center(child: CircularProgressIndicator())
                : provider.photos.isEmpty && !provider.hasVideo
                    ? _buildEmptyState()
                    : provider.photos.isEmpty && provider.hasVideo
                        ? _buildVideoOnlyState(provider)
                        : GridView.builder(
                        padding: const EdgeInsets.all(GeckoDimensions.md),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: provider.photos.length,
                        itemBuilder: (context, index) {
                          final photo = provider.photos[index];
                          return PhotoGridTile(
                            filePath: photo.filePath,
                            index: index,
                            onDelete: provider.isUploading
                                ? null
                                : () {
                                    provider.deletePhoto(
                                        widget.scanId, photo.id);
                                  },
                          );
                        },
                      ),
          ),

          // Bottom section
          Container(
            padding: const EdgeInsets.fromLTRB(
              GeckoDimensions.md,
              GeckoDimensions.lg,
              GeckoDimensions.md,
              GeckoDimensions.md,
            ),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(GeckoDimensions.radiusXl),
              ),
              boxShadow: [
                BoxShadow(
                  color: GeckoColors.shadowTint.withValues(alpha: 0.10),
                  blurRadius: 24,
                  offset: const Offset(0, -6),
                ),
              ],
            ),
            child: Column(
              children: [
                // 사진 수 + 크기
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '총 ${provider.photoCount}장${provider.hasVideo ? ' + 영상 1개' : ''}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      provider.formattedSize,
                      style: const TextStyle(
                        fontSize: 13,
                        color: GeckoColors.textSecondary,
                      ),
                    ),
                  ],
                ),

                // 최소 사진 수 경고 (영상이 없을 때만)
                if (!provider.isUploading &&
                    !provider.hasVideo &&
                    provider.photoCount < minPhotos &&
                    provider.photoCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '사진만으로 업로드하려면 최소 $minPhotos장이 필요합니다 (현재 ${provider.photoCount}장)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: GeckoColors.warning,
                      ),
                    ),
                  ),

                // 업로드 진행률
                if (provider.isUploading) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius:
                        BorderRadius.circular(GeckoDimensions.radiusFull),
                    child: LinearProgressIndicator(
                      value: provider.uploadProgress,
                      backgroundColor:
                          GeckoColors.primary.withValues(alpha: 0.15),
                      color: GeckoColors.primary,
                      minHeight: 7,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    provider.progressLabel,
                    style: const TextStyle(
                      fontSize: 13,
                      color: GeckoColors.textSecondary,
                    ),
                  ),
                ],

                if (interrupted)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: GeckoColors.warning.withValues(alpha: 0.12),
                      borderRadius:
                          BorderRadius.circular(GeckoDimensions.radiusMd),
                    ),
                    child: const Row(children: [
                      Icon(Icons.cloud_off_outlined,
                          color: GeckoColors.warning, size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '업로드가 중단됐어요. 이어서 올릴 수 있어요.',
                          style: TextStyle(
                              fontSize: 13, color: GeckoColors.warning),
                        ),
                      ),
                    ]),
                  ),

                // 업로드 에러
                if (provider.uploadError != null && !provider.isUploading)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      provider.uploadError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: GeckoColors.error,
                      ),
                    ),
                  ),

                const SizedBox(height: GeckoDimensions.md),

                // 품질 단계 (빠름·기본·고품질 [+ 직접])
                QualitySelector(
                  selected: _quality,
                  onChanged: _setQuality,
                  enabled: !provider.isUploading,
                  customLabel: _custom == null
                      ? null
                      : '${_custom!.iterations ~/ 1000}k·${_custom!.strategy}',
                ),

                const SizedBox(height: GeckoDimensions.md),

                // 업로드 버튼
                GeckoPrimaryButton(
                  text: provider.isUploading
                      ? '${provider.phaseLabel}...'
                      : interrupted
                          ? '이어서 올리기'
                          : '서버에 업로드',
                  icon: Icons.cloud_upload,
                  isLoading: provider.isUploading,
                  onPressed: canUpload ? _startUpload : null,
                ),
              ],
            ),
          ),
        ],
      )),
    );
  }

  Widget _buildVideoOnlyState(UploadProvider provider) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 116,
            height: 116,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  GeckoColors.primary.withValues(alpha: 0.16),
                  GeckoColors.primary.withValues(alpha: 0.0),
                ],
              ),
            ),
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: GeckoColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.videocam,
                  size: 38, color: GeckoColors.primary),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '영상 ${provider.video!.formattedDuration}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          const Text(
            '촬영된 영상이 준비되었습니다',
            style: TextStyle(fontSize: 14, color: GeckoColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 116,
            height: 116,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  GeckoColors.roseGold.withValues(alpha: 0.14),
                  GeckoColors.roseGold.withValues(alpha: 0.0),
                ],
              ),
            ),
            child: Icon(Icons.photo_library_outlined,
                size: 52, color: GeckoColors.roseGold.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: GeckoDimensions.md),
          Text(
            '아직 촬영한 사진이 없습니다',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: GeckoColors.textPrimary.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}
