import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';

class CaptureGuideScreen extends StatelessWidget {
  const CaptureGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GeckoAppBar(title: '촬영 가이드'),
      body: SafeArea(top: false, child: ListView(
        padding: const EdgeInsets.all(GeckoDimensions.md),
        children: [
          _buildGuideCard(
            icon: Icons.camera_alt,
            title: '20~150장 촬영',
            description:
                '공간을 다양한 각도에서 충분히 촬영해주세요. 최소 20장 이상이 필요하며 최대 150장까지 가능합니다.',
          ),
          _buildGuideCard(
            icon: Icons.auto_mode,
            title: '자동/수동 모드',
            description:
                '자동 모드에서는 폰을 천천히 회전시키면 일정 각도마다 자동으로 촬영됩니다. 수동 모드에서는 셔터 버튼을 직접 눌러 촬영하세요.',
          ),
          _buildGuideCard(
            icon: Icons.grid_on,
            title: '60~80% 겹침',
            description:
                '인접한 사진끼리 60~80% 이상 겹치도록 촬영하세요. COLMAP 재구성 품질에 직접적으로 영향합니다.',
          ),
          _buildGuideCard(
            icon: Icons.directions_walk,
            title: '천천히 이동',
            description: '급하게 움직이면 사진이 흔들릴 수 있습니다. 한 걸음씩 천천히 이동하며 촬영하세요.',
          ),
          _buildGuideCard(
            icon: Icons.light_mode,
            title: '일정한 조명',
            description: '촬영 중 조명이 변하지 않도록 해주세요. 자연광이 가장 좋습니다.',
          ),
          _buildGuideCard(
            icon: Icons.block,
            title: '반사/투명 물체 피하기',
            description: '거울, 유리, 반짝이는 표면은 3D 재구성을 어렵게 만듭니다.',
          ),
          _buildGuideCard(
            icon: Icons.rotate_right,
            title: '다양한 높이에서',
            description: '같은 높이에서만 찍지 말고, 위/아래 다양한 각도에서 촬영하면 더 좋은 결과를 얻습니다.',
          ),
        ],
      )),
    );
  }

  Widget _buildGuideCard({
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: GeckoDimensions.sm),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(GeckoDimensions.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: GeckoColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
                ),
                child: Icon(icon, color: GeckoColors.primary, size: 22),
              ),
              const SizedBox(width: GeckoDimensions.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 13,
                        color: GeckoColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
