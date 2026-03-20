import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_button.dart';
import '../../models/scan_status.dart';
import '../home/home_provider.dart';
import 'upload_provider.dart';
import 'widgets/photo_grid_tile.dart';

class UploadScreen extends StatefulWidget {
  final String scanId;

  const UploadScreen({super.key, required this.scanId});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  static const int minPhotosRequired = 20;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) context.read<UploadProvider>().loadPhotos(widget.scanId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<UploadProvider>();
    final canUpload = provider.photoCount >= minPhotosRequired;

    return Scaffold(
      appBar: const GeckoAppBar(title: '사진 검토'),
      body: Column(
        children: [
          // Photo grid
          Expanded(
            child: provider.isLoading
                ? const Center(child: CircularProgressIndicator())
                : provider.photos.isEmpty
                    ? _buildEmptyState()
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
                            onDelete: () {
                              provider.deletePhoto(widget.scanId, photo.id);
                            },
                          );
                        },
                      ),
          ),

          // Bottom section
          Container(
            padding: const EdgeInsets.all(GeckoDimensions.md),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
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
                if (!canUpload && provider.photoCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '최소 $minPhotosRequired장이 필요합니다 (현재 ${provider.photoCount}장)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: GeckoColors.warning,
                      ),
                    ),
                  ),
                const SizedBox(height: GeckoDimensions.md),
                GeckoPrimaryButton(
                  text: '준비 완료',
                  icon: Icons.check_circle,
                  onPressed: canUpload
                      ? () {
                          context.read<HomeProvider>().updateSessionStatus(
                                widget.scanId,
                                ScanStatus.readyToUpload,
                              );
                          context.read<HomeProvider>().updateSessionPhotos(
                                widget.scanId,
                                provider.photoCount,
                                provider.photos.isNotEmpty
                                    ? provider.photos.first.filePath
                                    : null,
                              );
                          context.go('/home');
                        }
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.photo_library_outlined, size: 64, color: GeckoColors.textSecondary),
          SizedBox(height: 16),
          Text(
            '아직 촬영한 사진이 없습니다',
            style: TextStyle(fontSize: 16, color: GeckoColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
