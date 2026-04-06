import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'dart:io'; // 파일 표시를 위해 필요

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_button.dart';
import '../../models/scan_status.dart';
import '../home/home_provider.dart';
import 'upload_provider.dart';
import 'widgets/photo_grid_tile.dart';
import 'package:chewie/chewie.dart';
import 'package:video_player/video_player.dart';

class UploadScreen extends StatefulWidget {
  final String scanId;
  const UploadScreen({super.key, required this.scanId});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) context.read<UploadProvider>().loadMedia(widget.scanId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<UploadProvider>();
    final canUpload = provider.canUpload;

    return Scaffold(
      appBar: const GeckoAppBar(title: '미디어 검토'),
      body: Column(
        children: [
          Expanded(
            child:
                provider.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(
                      padding: const EdgeInsets.symmetric(
                        vertical: GeckoDimensions.md,
                      ),
                      children: [
                        // --- 1. 영상 섹션 ---
                        if (provider.hasVideo) ...[
                          _buildSectionHeader('촬영된 영상', Icons.videocam),
                          _buildVideoPreviewCard(provider, widget.scanId),
                          const SizedBox(height: GeckoDimensions.lg),
                        ],

                        // --- 2. 사진 섹션 ---
                        if (provider.photos.isNotEmpty) ...[
                          _buildSectionHeader(
                            '촬영된 사진 (${provider.photoCount}장)',
                            Icons.photo_library,
                            trailing:
                                '${provider.selectedPhotoIds.length}개 선택됨',
                          ),
                          _buildPhotoGrid(provider),
                        ],

                        if (provider.photos.isEmpty && !provider.hasVideo)
                          _buildEmptyState(),
                      ],
                    ),
          ),

          // 하단 업로드 섹션
          _buildBottomSection(context, provider, canUpload),
        ],
      ),
    );
  }

  // 섹션 제목 위젯
  Widget _buildSectionHeader(String title, IconData icon, {String? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: GeckoDimensions.md,
        vertical: 8,
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: GeckoColors.textSecondary),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const Spacer(),
          if (trailing != null)
            Text(
              trailing,
              style: const TextStyle(
                fontSize: 13,
                color: GeckoColors.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }

  // 개선된 영상 미리보기 카드
  Widget _buildVideoPreviewCard(UploadProvider provider, String scanId) {
    final video = provider.video;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: GeckoDimensions.md),
      height: 180, // 고정 높이
      decoration: BoxDecoration(
        color: Colors.black, // 썸네일 로딩 전이나 없을 때 배경색
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        child: Stack(
          children: [
            // 1. 실제 썸네일 이미지 표시 영역
            if (video?.thumbnailPath != null &&
                File(video!.thumbnailPath!).existsSync())
              Positioned.fill(
                child: Image.file(
                  File(video.thumbnailPath!),
                  fit: BoxFit.cover, // 카드를 꽉 채우도록 설정
                ),
              )
            else
              // 썸네일이 없을 때 보여줄 배경 디자인
              Positioned.fill(
                child: Container(
                  color: GeckoColors.primary.withOpacity(0.05),
                  child: Center(
                    child: Icon(
                      Icons.videocam_outlined,
                      size: 40,
                      color: GeckoColors.primary.withOpacity(0.3),
                    ),
                  ),
                ),
              ),

            // 2. 이미지 위의 어두운 오버레이 (텍스트 가독성 확보)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withOpacity(0.1),
                      Colors.transparent,
                      Colors.black.withOpacity(0.6),
                    ],
                  ),
                ),
              ),
            ),

            // 3. 중앙 재생 버튼 아이콘
            const Center(
              child: Icon(
                Icons.play_circle_fill,
                size: 60,
                color: Colors.white70,
              ),
            ),

            // 4. 하단 정보 바 (재생 시간 및 상태)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.timer_outlined,
                      color: Colors.white,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      video?.formattedDuration ?? "00:00",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    const Text(
                      '검토 준비 완료',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),

            // 5. 우측 상단 삭제 버튼
            Positioned(
              top: 8,
              right: 8,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => provider.deleteVideo(scanId),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.delete_outline,
                      color: GeckoColors.error,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoGrid(UploadProvider provider) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(GeckoDimensions.md),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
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
          isSelected: provider.selectedPhotoIds.contains(photo.id),
          onTap: () => provider.toggleSelection(photo.id),
          onDelete: () => provider.deletePhoto(widget.scanId, photo.id),
        );
      },
    );
  }

  Widget _buildBottomSection(
    BuildContext context,
    UploadProvider provider,
    bool canUpload,
  ) {
    return Container(
      padding: const EdgeInsets.all(GeckoDimensions.md),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '총 ${provider.photoCount}장',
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
          if (!canUpload && (provider.photoCount > 0 || provider.hasVideo))
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '최소 20장의 사진 또는 영상이 필요합니다.',
                style: TextStyle(fontSize: 12, color: GeckoColors.warning),
              ),
            ),
          const SizedBox(height: GeckoDimensions.md),
          GeckoPrimaryButton(
            text: '서버 업로드 시작',
            icon: Icons.cloud_upload,
            onPressed:
                canUpload
                    ? () async {
                      context.read<HomeProvider>().updateSessionStatus(
                        widget.scanId,
                        ScanStatus.uploading,
                      );
                      final session = context.read<HomeProvider>().getSession(
                        widget.scanId,
                      );
                      final serverId = await provider.uploadToServer(
                        widget.scanId,
                        session!,
                      );
                      if (serverId != null && mounted) {
                        await context
                            .read<HomeProvider>()
                            .updateSessionServerId(widget.scanId, serverId);
                        context.go('/processing/${widget.scanId}');
                      }
                    }
                    : null,
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    /* 기존과 동일 */
    return const SizedBox();
  }
}
