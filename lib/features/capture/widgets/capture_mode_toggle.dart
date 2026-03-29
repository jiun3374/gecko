import 'package:flutter/material.dart';

import '../../../models/capture_mode.dart';

class CaptureModeToggle extends StatelessWidget {
  final CaptureMode mode;
  final bool enabled;
  final VoidCallback onToggle;

  const CaptureModeToggle({
    super.key,
    required this.mode,
    required this.enabled,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.4,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildOption(
              label: '사진',
              icon: Icons.photo_camera,
              isSelected: mode == CaptureMode.photo,
              onTap: enabled && mode != CaptureMode.photo ? onToggle : null,
            ),
            _buildOption(
              label: '동영상',
              icon: Icons.videocam,
              isSelected: mode == CaptureMode.video,
              onTap: enabled && mode != CaptureMode.video ? onToggle : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOption({
    required String label,
    required IconData icon,
    required bool isSelected,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? Colors.white.withValues(alpha: 0.25)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
