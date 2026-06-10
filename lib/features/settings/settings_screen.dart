import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/theme/theme_provider.dart';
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

  /// URL 정규화: https:// 추가, 후행 / 제거, /v1 제거
  String _normalizeUrl(String input) {
    var url = input.trim();
    if (url.isEmpty) return ApiConstants.baseUrl;

    // https:// 없으면 추가 (Cloudflare 터널 등 기본 HTTPS)
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    // 후행 / 제거
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    // 기존 저장된 URL에 /v1이 남아있으면 제거
    if (url.endsWith('/v1')) {
      url = url.substring(0, url.length - 3);
    }
    return url;
  }

  void _showServerUrlDialog() {
    final controller = TextEditingController(text: _serverUrl);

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
                hintText: 'https://xxx.trycloudflare.com',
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

  String _themeModeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return '라이트';
      case ThemeMode.dark:
        return '다크';
      case ThemeMode.system:
        return '시스템 설정 따름';
    }
  }

  void _showThemeDialog() {
    final provider = context.read<ThemeProvider>();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('테마'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in ThemeMode.values)
              ListTile(
                title: Text(_themeModeLabel(mode)),
                trailing: provider.mode == mode
                    ? const Icon(Icons.check, color: GeckoColors.secondary)
                    : null,
                onTap: () {
                  provider.setMode(mode);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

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
              subtitle: _serverUrl,
              onTap: _showServerUrlDialog,
            ),
          ]),
          const SizedBox(height: GeckoDimensions.md),
          _buildSection('화면', [
            _buildSettingTile(
              icon: Icons.brightness_6_outlined,
              title: '테마',
              subtitle: _themeModeLabel(
                  context.watch<ThemeProvider>().mode),
              onTap: _showThemeDialog,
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
