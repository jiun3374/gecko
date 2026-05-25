import 'package:flutter/material.dart';

import '../../../models/photo_shutter_mode.dart';

class ShutterModeToggle extends StatelessWidget {
  final PhotoShutterMode mode;
  final bool enabled;
  final ValueChanged<PhotoShutterMode> onChanged;

  const ShutterModeToggle({
    super.key,
    required this.mode,
    required this.enabled,
    required this.onChanged,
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
              label: '수동',
              icon: Icons.touch_app,
              isSelected: mode == PhotoShutterMode.manual,
              onTap: enabled && mode != PhotoShutterMode.manual
                  ? () => onChanged(PhotoShutterMode.manual)
                  : null,
            ),
            _buildOption(
              label: '자동',
              icon: Icons.auto_mode,
              isSelected: mode == PhotoShutterMode.auto,
              onTap: enabled && mode != PhotoShutterMode.auto
                  ? () => onChanged(PhotoShutterMode.auto)
                  : null,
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
