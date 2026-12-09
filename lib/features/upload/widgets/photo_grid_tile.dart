import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';

class PhotoGridTile extends StatelessWidget {
  final String filePath;
  final int index;
  final VoidCallback? onDelete;

  const PhotoGridTile({
    super.key,
    required this.filePath,
    required this.index,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Photo
          Image.file(
            File(filePath),
            fit: BoxFit.cover,
            cacheWidth: 200,
            errorBuilder:
                (_, __, ___) => Container(
                  color: Colors.grey.shade200,
                  child: const Icon(Icons.broken_image, color: Colors.grey),
                ),
          ),
          // Index overlay
          Positioned(
            left: 4,
            top: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          // Long press delete
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(onLongPress: () => _confirmDelete(context)),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context) {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('사진 삭제'),
            content: Text('사진 ${index + 1}을 삭제하시겠습니까?'),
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
                  onDelete?.call();
                },
                child: const Text('삭제'),
              ),
            ],
          ),
    );
  }
}
