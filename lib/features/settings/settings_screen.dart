import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GeckoAppBar(title: '설정'),
      body: ListView(
        padding: const EdgeInsets.all(GeckoDimensions.md),
        children: [
          _buildSection('서버', [
            _buildSettingTile(
              icon: Icons.dns_outlined,
              title: '서버 주소',
              subtitle: 'http://localhost:8000',
              onTap: () {
                // TODO: 서버 URL 변경 다이얼로그
              },
            ),
          ]),
          const SizedBox(height: GeckoDimensions.md),
          _buildSection('화면', [
            _buildSettingTile(
              icon: Icons.dark_mode_outlined,
              title: '다크 모드',
              subtitle: '시스템 설정 따름',
              onTap: () {
                // TODO: 테마 설정
              },
            ),
          ]),
          const SizedBox(height: GeckoDimensions.md),
          _buildSection('저장소', [
            _buildSettingTile(
              icon: Icons.folder_outlined,
              title: '캐시 삭제',
              subtitle: '다운로드된 3D 모델 삭제',
              onTap: () {
                // TODO: 캐시 삭제
              },
            ),
          ]),
          const SizedBox(height: GeckoDimensions.md),
          _buildSection('정보', [
            _buildSettingTile(
              icon: Icons.info_outline,
              title: '앱 버전',
              subtitle: '1.0.0',
            ),
          ]),
        ],
      ),
    );
  }

  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: GeckoDimensions.xs,
            bottom: GeckoDimensions.sm,
          ),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: GeckoColors.primary,
            ),
          ),
        ),
        Card(
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _buildSettingTile({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: GeckoColors.textSecondary),
      title: Text(title, style: const TextStyle(fontSize: 15)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 13)),
      trailing: onTap != null
          ? const Icon(Icons.chevron_right, color: GeckoColors.textSecondary)
          : null,
      onTap: onTap,
    );
  }
}
