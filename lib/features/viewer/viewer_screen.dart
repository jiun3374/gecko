import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';

/// Unity 3D 뷰어 화면 (Phase 4에서 flutter_unity_widget 통합 예정)
class ViewerScreen extends StatelessWidget {
  final String scanId;

  const ViewerScreen({super.key, required this.scanId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('3D 뷰어'),
      ),
      body: Stack(
        children: [
          // Unity viewer placeholder
          Container(
            color: const Color(0xFF1A1A2E),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.view_in_ar,
                    size: 80,
                    color: GeckoColors.primary.withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Unity 3D 뷰어\n(Phase 4에서 구현)',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Scan ID: $scanId',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.3),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom controls overlay
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.only(
                left: GeckoDimensions.md,
                right: GeckoDimensions.md,
                top: GeckoDimensions.md,
                bottom: MediaQuery.of(context).padding.bottom + GeckoDimensions.md,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.7),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildControlButton(
                    icon: Icons.threed_rotation,
                    label: '오빗',
                    isActive: true,
                  ),
                  _buildControlButton(
                    icon: Icons.open_with,
                    label: '이동',
                  ),
                  _buildControlButton(
                    icon: Icons.route,
                    label: '경로',
                  ),
                  _buildControlButton(
                    icon: Icons.restart_alt,
                    label: '리셋',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required String label,
    bool isActive = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: isActive
                ? GeckoColors.primary
                : Colors.white.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
          ),
          child: Icon(
            icon,
            color: isActive ? Colors.white : Colors.white.withValues(alpha: 0.7),
            size: 24,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: isActive ? GeckoColors.primary : Colors.white.withValues(alpha: 0.7),
          ),
        ),
      ],
    );
  }
}
