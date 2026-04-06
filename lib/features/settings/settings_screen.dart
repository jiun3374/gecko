import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../services/api_service.dart';
import '../../services/local_storage_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final LocalStorageService _storage = LocalStorageService();
  String _serverUrl = ApiConstants.baseUrl;

  @override
  void initState() {
    super.initState();
    _loadServerUrl();
  }

  Future<void> _loadServerUrl() async {
    final saved = await _storage.loadServerUrl();
    if (saved != null && mounted) {
      setState(() => _serverUrl = saved);
    }
  }

  /// URL 정규화: http:// 추가, /v1 추가, 후행 / 제거
  String _normalizeUrl(String input) {
    var url = input.trim();
    if (url.isEmpty) return ApiConstants.baseUrl;

    // http:// 없으면 추가
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    // 후행 / 제거
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    // /v1 없으면 추가
    if (!url.endsWith('/v1')) {
      url = '$url/v1';
    }
    return url;
  }

  void _showServerUrlDialog() {
    // 표시용: /v1 제거해서 보여줌
    final displayUrl = _serverUrl.endsWith('/v1')
        ? _serverUrl.substring(0, _serverUrl.length - 3)
        : _serverUrl;
    final controller = TextEditingController(text: displayUrl);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('서버 주소 변경'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '서버팀에게 받은 IP 주소와 포트를 입력하세요.',
              style: TextStyle(fontSize: 13, color: GeckoColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                hintText: 'http://192.168.0.100:8000',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.dns_outlined),
              ),
              onSubmitted: (_) => _saveUrl(ctx, controller),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => _saveUrl(ctx, controller),
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveUrl(
    BuildContext dialogContext,
    TextEditingController controller,
  ) async {
    final normalized = _normalizeUrl(controller.text);
    Navigator.pop(dialogContext);

    await _storage.saveServerUrl(normalized);
    if (mounted) {
      context.read<ApiService>().updateBaseUrl(normalized);
      setState(() => _serverUrl = normalized);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('서버 주소가 변경되었습니다')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // 표시용: /v1 제거
    final displayUrl = _serverUrl.endsWith('/v1')
        ? _serverUrl.substring(0, _serverUrl.length - 3)
        : _serverUrl;

    return Scaffold(
      appBar: const GeckoAppBar(title: '설정'),
      body: ListView(
        padding: const EdgeInsets.all(GeckoDimensions.md),
        children: [
          _buildSection('서버', [
            _buildSettingTile(
              icon: Icons.dns_outlined,
              title: '서버 주소',
              subtitle: displayUrl,
              onTap: _showServerUrlDialog,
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
