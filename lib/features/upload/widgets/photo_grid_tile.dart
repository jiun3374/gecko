import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

class PhotoGridTile extends StatelessWidget {
  final String filePath;
  final int index;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const PhotoGridTile({
    super.key,
    required this.filePath,
    required this.index,
    this.isSelected = false,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          // 1. 메인 사진 이미지
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border:
                    isSelected
                        ? Border.all(
                          color: GeckoColors.primary,
                          width: 3,
                        ) // 선택 시 초록 테두리
                        : Border.all(color: Colors.black.withOpacity(0.05)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Image.file(File(filePath), fit: BoxFit.cover),
              ),
            ),
          ),

          // 2. 선택 시 어두운 오버레이
          if (isSelected)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: GeckoColors.primary.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),

          // 3. 우측 상단 선택 체크 아이콘
          if (isSelected)
            const Positioned(
              top: 4,
              right: 4,
              child: CircleAvatar(
                radius: 10,
                backgroundColor: GeckoColors.primary,
                child: Icon(Icons.check, size: 14, color: Colors.white),
              ),
            ),

          // 4. 삭제 버튼 (선택되지 않았을 때만 보이게 하거나 항상 보이게 조절 가능)
          if (!isSelected)
            Positioned(
              top: 2,
              right: 2,
              child: GestureDetector(
                onTap: onDelete,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
