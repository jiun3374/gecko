import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/user_role.dart';
import '../../services/api_service.dart';
import '../../services/local_storage_service.dart';
import '../auth/auth_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final LocalStorageService _storage = LocalStorageService();
  String _serverUrl = ApiConstants.baseUrl;

  /// 테스트용 토글: 서버팀(api.9ecko.com) ↔ 우리 서버(오라클/노트북)
  String _serverTarget = 'team';
  String? _ourServerUrl;

  /// 개발자 옵션: 직접 정한 학습 반복 수·방식 (null = 꺼짐)
  ({int iterations, String strategy})? _customTraining;

  @override
  void initState() {
    super.initState();
    _loadServerUrl();
  }

  Future<void> _loadServerUrl() async {
    final saved = await _storage.loadServerUrl();
    final target = await _storage.loadServerTarget();
    final ours = await _storage.loadOurServerUrl();
    final custom = await _storage.loadCustomTraining();
    if (!mounted) return;
    setState(() {
      _customTraining = custom;
      if (saved != null) _serverUrl = saved;
      _serverTarget = target;
      _ourServerUrl = ours;
    });
  }

  /// 토글 선택 → 그 서버 주소를 실제 사용 주소로 저장.
  Future<void> _selectServer(String target) async {
    if (target == 'ours' && (_ourServerUrl == null || _ourServerUrl!.isEmpty)) {
      _showServerUrlDialog(forOurs: true);
      return;
    }
    final url = target == 'ours' ? _ourServerUrl! : ApiConstants.prodBaseUrl;
    await _storage.saveServerTarget(target);
    await _applyUrl(url);
    if (mounted) setState(() => _serverTarget = target);
  }

  Future<void> _applyUrl(String url) async {
    await _storage.saveServerUrl(url);
    if (!mounted) return;
    context.read<ApiService>().updateBaseUrl(url);
    setState(() => _serverUrl = url);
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

  void _showServerUrlDialog({bool forOurs = false}) {
    final controller = TextEditingController(
      text: forOurs ? (_ourServerUrl ?? '') : _serverUrl,
    );

    showGeckoDialog(
      context: context,
      builder:
          (ctx) => GeckoDialog(
            title: forOurs ? '우리 서버 주소' : '서버 주소 변경',
            icon: Icons.dns_outlined,
            iconColor: GeckoColors.roseGold,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  forOurs
                      ? '오라클 서버 주소 또는 같은 와이파이의 노트북 IP:포트를 입력하세요.'
                      : '서버팀에게 받은 IP 주소와 포트를 입력하세요.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(
                      ctx,
                    ).colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    hintText:
                        forOurs
                            ? 'http://192.168.0.10:8000'
                            : 'https://xxx.trycloudflare.com',
                    prefixIcon: const Icon(Icons.dns_outlined),
                  ),
                  onSubmitted:
                      (_) => _saveUrl(ctx, controller, forOurs: forOurs),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () => _saveUrl(ctx, controller, forOurs: forOurs),
                child: const Text('저장'),
              ),
            ],
          ),
    );
  }

  Future<void> _saveUrl(
    BuildContext dialogContext,
    TextEditingController controller, {
    bool forOurs = false,
  }) async {
    final normalized = _normalizeUrl(controller.text);
    Navigator.pop(dialogContext);

    if (forOurs) {
      await _storage.saveOurServerUrl(normalized);
      await _storage.saveServerTarget('ours');
      if (mounted) {
        setState(() {
          _ourServerUrl = normalized;
          _serverTarget = 'ours';
        });
      }
    }
    await _applyUrl(normalized);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('서버 주소가 변경되었습니다')));
    }
  }

  /// 개발자 옵션: 학습 반복 수·방식 직접 설정. 켜면 업로드 화면 품질 선택에 '직접' 칸이 생긴다.
  void _showCustomTrainingDialog() {
    final c = _customTraining;
    final itCtl = TextEditingController(text: '${c?.iterations ?? 15000}');
    var strategy = c?.strategy ?? 'mcmc';
    showGeckoDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => GeckoDialog(
          title: '학습 직접 설정',
          icon: Icons.tune,
          iconColor: GeckoColors.roseGold,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: itCtl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '학습 반복 수 (500 ~ 100000)',
                  prefixIcon: Icon(Icons.repeat),
                ),
              ),
              const SizedBox(height: GeckoDimensions.md),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'mcmc', label: Text('mcmc')),
                  ButtonSegment(value: 'default', label: Text('default')),
                ],
                selected: {strategy},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setLocal(() => strategy = s.first),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _storage.saveCustomTraining(null, 'mcmc');
                if (mounted) setState(() => _customTraining = null);
              },
              child: const Text('끄기'),
            ),
            FilledButton(
              onPressed: () async {
                final it = int.tryParse(itCtl.text.trim());
                if (it == null || it < 500 || it > 100000) return;
                Navigator.pop(ctx);
                await _storage.saveCustomTraining(it, strategy);
                if (mounted) {
                  setState(() => _customTraining = (iterations: it, strategy: strategy));
                }
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
  }

  /// 서버팀 ↔ 우리 서버 토글 (테스트용)
  Widget _buildServerToggle() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GeckoDimensions.md,
        GeckoDimensions.sm,
        GeckoDimensions.md,
        GeckoDimensions.sm,
      ),
      child: SegmentedButton<String>(
        segments: const [
          ButtonSegment(
            value: 'team',
            label: Text('서버팀'),
            icon: Icon(Icons.cloud_outlined),
          ),
          ButtonSegment(
            value: 'ours',
            label: Text('우리 서버'),
            icon: Icon(Icons.computer_outlined),
          ),
        ],
        selected: {_serverTarget},
        showSelectedIcon: false,
        onSelectionChanged: (s) => _selectServer(s.first),
      ),
    );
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
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => GeckoDialog(
            title: '테마',
            icon: Icons.brightness_6_outlined,
            iconColor: GeckoColors.roseGold,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final mode in ThemeMode.values)
                  ListTile(
                    title: Text(_themeModeLabel(mode)),
                    trailing:
                        provider.mode == mode
                            ? Icon(
                              Icons.check,
                              color: Theme.of(ctx).colorScheme.primary,
                            )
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
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(GeckoDimensions.pagePadding),
          children: [
            FadeSlideIn(index: 0, child: _buildAccountSection()),
            const SizedBox(height: GeckoDimensions.md),
            FadeSlideIn(
              index: 1,
              child: _buildSection('서버', [
                _buildServerToggle(),
                _buildSettingTile(
                  icon: Icons.dns_outlined,
                  title: _serverTarget == 'ours' ? '우리 서버 주소' : '서버팀 주소',
                  subtitle: _serverUrl,
                  onTap:
                      () => _showServerUrlDialog(
                        forOurs: _serverTarget == 'ours',
                      ),
                ),
                _buildSettingTile(
                  icon: Icons.tune,
                  title: '학습 직접 설정 (개발자)',
                  subtitle: _customTraining == null
                      ? '꺼짐 — 업로드 화면에서 빠름·기본·고품질만'
                      : '${_customTraining!.iterations}회 · ${_customTraining!.strategy}',
                  onTap: _showCustomTrainingDialog,
                ),
              ]),
            ),
            const SizedBox(height: GeckoDimensions.md),
            FadeSlideIn(
              index: 2,
              child: _buildSection('화면', [
                _buildSettingTile(
                  icon: Icons.brightness_6_outlined,
                  title: '테마',
                  subtitle: _themeModeLabel(
                    context.watch<ThemeProvider>().mode,
                  ),
                  onTap: _showThemeDialog,
                ),
              ]),
            ),
            const SizedBox(height: GeckoDimensions.md),
            FadeSlideIn(
              index: 3,
              child: _buildSection('저장소', [
                _buildSettingTile(
                  icon: Icons.folder_outlined,
                  title: '캐시 삭제',
                  subtitle: '다운로드된 3D 모델 삭제',
                  onTap: () {
                    // TODO: 캐시 삭제
                  },
                ),
              ]),
            ),
            const SizedBox(height: GeckoDimensions.md),
            FadeSlideIn(
              index: 4,
              child: _buildSection('정보', [
                _buildSettingTile(
                  icon: Icons.info_outline,
                  title: '앱 버전',
                  subtitle: '1.0.0',
                ),
              ]),
            ),
          ],
        ),
      )),
    );
  }

  Widget _buildAccountSection() {
    final user = context.watch<AuthProvider>().currentUser;
    return _buildSection('계정', [
      _buildSettingTile(
        icon: Icons.person_outline,
        title: user?.name ?? '게스트',
        subtitle:
            '${user?.role.label ?? ''}${user?.email != null ? ' · ${user!.email}' : ''}',
      ),
      _buildSettingTile(
        icon: Icons.swap_horiz,
        title: '역할 전환 (개발용)',
        subtitle: user?.role.label ?? '',
        onTap: _showRoleDialog,
      ),
      _buildSettingTile(
        icon: Icons.logout,
        title: '로그아웃',
        subtitle: '계정에서 나갑니다',
        onTap: _logout,
      ),
    ]);
  }

  void _showRoleDialog() {
    final auth = context.read<AuthProvider>();
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => GeckoDialog(
            title: '역할 전환',
            icon: Icons.swap_horiz,
            iconColor: GeckoColors.roseGold,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final r in UserRole.values)
                  ListTile(
                    title: Text(r.label),
                    trailing:
                        auth.currentUser?.role == r
                            ? Icon(
                              Icons.check,
                              color: Theme.of(ctx).colorScheme.primary,
                            )
                            : null,
                    onTap: () {
                      auth.switchRole(r);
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

  Future<void> _logout() async {
    await context.read<AuthProvider>().signOut();
    if (mounted) context.go('/auth');
  }

  Widget _buildSection(String title, List<Widget> children) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: GeckoDimensions.md,
            bottom: GeckoDimensions.sm,
          ),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: cs.onSurface.withValues(alpha: 0.5),
            ),
          ),
        ),
        SoftCard(padding: EdgeInsets.zero, child: Column(children: children)),
      ],
    );
  }

  Widget _buildSettingTile({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: cs.primary.withValues(alpha: 0.12),
        ),
        child: Icon(icon, size: 20, color: cs.primary),
      ),
      title: Text(title, style: const TextStyle(fontSize: 15)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 13)),
      trailing:
          onTap != null
              ? Icon(
                Icons.chevron_right,
                color: cs.onSurface.withValues(alpha: 0.4),
              )
              : null,
      onTap: onTap,
    );
  }
}
