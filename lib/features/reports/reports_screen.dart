import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/alert_target.dart';
import '../../models/project_alert.dart';
import '../../models/report.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

/// ⑲ 알림 및 보고서 — 시공사 전송·생성, 양 역할 열람.
class ReportsScreen extends StatelessWidget {
  final String projectId;
  const ReportsScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final user = context.watch<AuthProvider>().currentUser;
    final canSend = user?.role.canEditBudgetSchedule ?? false;
    if (project == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('알림·보고서')),
        body: const Center(child: Text('현장을 찾을 수 없습니다')),
      );
    }
    final history = context.watch<ProjectProvider>().commsHistory(projectId);

    return Scaffold(
      appBar: AppBar(title: const Text('알림·보고서')),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.xxl + GeckoDimensions.lg,
          ),
          children: [
            if (canSend) ...[
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _cardTitle(context, '단계별 알림 전송'),
                    const SizedBox(height: GeckoDimensions.sm),
                    FilledButton.icon(
                      onPressed:
                          () => _alertDialog(
                            context,
                            project.stages.map((s) => s.name).toList(),
                          ),
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: const Text('알림 작성'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: GeckoDimensions.md),
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _cardTitle(context, '보고서 생성'),
                    const SizedBox(height: GeckoDimensions.sm),
                    FilledButton.icon(
                      onPressed:
                          () => _reportDialog(
                            context,
                            user!.name,
                            project.progress,
                          ),
                      icon: const Icon(Icons.description_outlined),
                      label: const Text('보고서 생성'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: GeckoDimensions.md),
            ],
            _cardTitle(context, '최근 생성 보고서'),
            const SizedBox(height: GeckoDimensions.sm),
            if (project.reports.isEmpty)
              const _Muted('생성된 보고서가 없습니다')
            else
              for (final r in project.reports.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: GeckoDimensions.sm),
                  child: SoftCard(
                    onTap:
                        () =>
                            context.push('/project/$projectId/report/${r.id}'),
                    child: Row(
                      children: [
                        Icon(
                          Icons.picture_as_pdf_outlined,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: GeckoDimensions.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${_d(r.createdAt)} 생성 · ${r.format}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurface
                                      .withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: GeckoDimensions.md),
            _cardTitle(context, '전송 및 생성 이력'),
            const SizedBox(height: GeckoDimensions.sm),
            if (history.isEmpty)
              const _Muted('이력이 없습니다')
            else
              SoftCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final h in history)
                      ListTile(
                        leading: Icon(
                          Icons.history,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        title: Text(
                          h.title,
                          style: const TextStyle(fontSize: 14),
                        ),
                        subtitle: Text(
                          h.subtitle,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Text(
                          relativeTime(h.at),
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cardTitle(BuildContext context, String t) => Text(
    t,
    style: Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
  );
  String _d(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _alertDialog(BuildContext context, List<String> stages) {
    final stageCtl = TextEditingController(
      text: stages.isNotEmpty ? stages.first : '',
    );
    final msg = TextEditingController();
    AlertTarget target = AlertTarget.client;
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setLocal) => GeckoDialog(
                  title: '단계별 알림 전송',
                  icon: Icons.notifications_active_outlined,
                  iconColor: GeckoColors.roseGold,
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: stageCtl,
                        decoration: const InputDecoration(
                          labelText: '알림 대상 단계',
                        ),
                      ),
                      const SizedBox(height: GeckoDimensions.sm),
                      Wrap(
                        spacing: GeckoDimensions.xs,
                        children: [
                          for (final t in AlertTarget.values)
                            ChoiceChip(
                              label: Text(t.label),
                              selected: target == t,
                              onSelected: (_) => setLocal(() => target = t),
                            ),
                        ],
                      ),
                      const SizedBox(height: GeckoDimensions.sm),
                      TextField(
                        controller: msg,
                        maxLines: 2,
                        decoration: const InputDecoration(labelText: '알림 메시지'),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (stageCtl.text.trim().isEmpty) return;
                        context.read<ProjectProvider>().sendAlert(
                          projectId,
                          ProjectAlert(
                            id: const Uuid().v4(),
                            projectId: projectId,
                            stageName: stageCtl.text.trim(),
                            target: target,
                            message: msg.text.trim(),
                            sentAt: DateTime.now(),
                          ),
                        );
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('알림을 전송했습니다')),
                        );
                      },
                      child: const Text('즉시 전송'),
                    ),
                  ],
                ),
          ),
    );
  }

  void _reportDialog(BuildContext context, String author, double progress) {
    final type = TextEditingController(text: '진행 현황 보고서');
    bool includePhotos = true;
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setLocal) => GeckoDialog(
                  title: '보고서 생성',
                  icon: Icons.description_outlined,
                  iconColor: GeckoColors.roseGold,
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: type,
                        decoration: const InputDecoration(labelText: '보고서 유형'),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('사진 포함'),
                        value: includePhotos,
                        onChanged: (v) => setLocal(() => includePhotos = v),
                      ),
                      const Text('파일 형식: PDF', style: TextStyle(fontSize: 13)),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final t =
                            type.text.trim().isEmpty
                                ? '진행 현황 보고서'
                                : type.text.trim();
                        context.read<ProjectProvider>().addReport(
                          projectId,
                          Report(
                            id: const Uuid().v4(),
                            projectId: projectId,
                            title: t,
                            type: t,
                            format: 'PDF',
                            authorName: author,
                            includePhotos: includePhotos,
                            summary:
                                '전체 진행률 ${(progress * 100).round()}% 기준 자동 생성 보고서입니다.',
                            createdAt: DateTime.now(),
                          ),
                        );
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('보고서를 생성했습니다')),
                        );
                      },
                      child: const Text('생성'),
                    ),
                  ],
                ),
          ),
    );
  }
}

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: GeckoDimensions.md),
    child: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
      ),
    ),
  );
}
