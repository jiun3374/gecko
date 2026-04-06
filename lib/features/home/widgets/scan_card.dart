import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../models/scan_session.dart';
import '../../../models/scan_status.dart';

class ScanCard extends StatelessWidget {
  final ScanSession session;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const ScanCard({
    super.key,
    required this.session,
    this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        onLongPress: onDelete,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(GeckoDimensions.md),
          child: Row(
            children: [
              // Thumbnail
              _buildThumbnail(),
              const SizedBox(width: GeckoDimensions.md),
              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_formatDate(session.createdAt)}  |  ${session.photoCount}장',
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.5),
                      ),
                    ),
                  ],
                ),
              ),
              // Status badge
              _buildStatusBadge(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThumbnail() {
    if (session.thumbnailPath != null &&
        File(session.thumbnailPath!).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
        child: Image.file(
          File(session.thumbnailPath!),
          width: 64,
          height: 64,
          fit: BoxFit.cover,
          cacheWidth: 128,
          errorBuilder: (_, __, ___) => Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: GeckoColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
            ),
            child: const Icon(Icons.broken_image, color: GeckoColors.primary),
          ),
        ),
      );
    }
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: GeckoColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
      ),
      child: const Icon(
        Icons.view_in_ar,
        color: GeckoColors.primary,
        size: 28,
      ),
    );
  }

  Widget _buildStatusBadge() {
    final (bgColor, textColor, label, icon) = switch (session.status) {
      ScanStatus.completed => (
          GeckoColors.success.withValues(alpha: 0.1),
          GeckoColors.success,
          '완료',
          Icons.check_circle_outline,
        ),
      ScanStatus.processing => (
          GeckoColors.info.withValues(alpha: 0.1),
          GeckoColors.info,
          '처리중',
          Icons.hourglass_top,
        ),
      ScanStatus.uploading => (
          GeckoColors.warning.withValues(alpha: 0.1),
          GeckoColors.warning,
          '업로드',
          Icons.cloud_upload_outlined,
        ),
      ScanStatus.readyToUpload => (
          GeckoColors.primary.withValues(alpha: 0.1),
          GeckoColors.primary,
          '준비완료',
          Icons.check,
        ),
      ScanStatus.capturing => (
          GeckoColors.secondary.withValues(alpha: 0.1),
          GeckoColors.secondary,
          '촬영중',
          Icons.camera_alt,
        ),
      ScanStatus.failed => (
          GeckoColors.error.withValues(alpha: 0.1),
          GeckoColors.error,
          '실패',
          Icons.error_outline,
        ),
      ScanStatus.created => (
          GeckoColors.textSecondary.withValues(alpha: 0.1),
          GeckoColors.textSecondary,
          '대기',
          Icons.schedule,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: textColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}
