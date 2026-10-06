import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/schedule_item.dart';
import '../../models/schedule_status.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

/// ⑱ 일정 관리 — 전체 진행률 + 단계별 일정(상태). 시공사만 편집.
class ScheduleScreen extends StatelessWidget {
  final String projectId;
  const ScheduleScreen({super.key, required this.projectId});

  Color _color(ScheduleStatus s) => switch (s) {
    ScheduleStatus.completed => GeckoColors.success,
    ScheduleStatus.inProgress => GeckoColors.info,
    ScheduleStatus.planned => GeckoColors.warning,
  };
  String _fmt(DateTime? d) =>
      d == null
          ? ''
          : '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final canEdit =
        context.watch<AuthProvider>().currentUser?.role.canEditBudgetSchedule ??
        false;
    if (project == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('일정')),
        body: const Center(child: Text('현장을 찾을 수 없습니다')),
      );
    }
    final items = project.scheduleItems;

    return Scaffold(
      appBar: AppBar(
        title: const Text('일정 관리'),
        actions: [
          if (canEdit && items.isEmpty)
            TextButton(
              onPressed:
                  () => context.read<ProjectProvider>().seedSampleManagement(
                    projectId,
                  ),
              child: const Text('샘플 채우기'),
            ),
        ],
      ),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.xxl + GeckoDimensions.xl,
          ),
          children: [
            SoftCard(
              child: Row(
                children: [
                  const Text(
                    '전체 진행률',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    '${(project.scheduleProgress * 100).round()}%',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: GeckoDimensions.md),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: GeckoDimensions.xl),
                child: Center(child: Text('등록된 일정이 없습니다')),
              )
            else
              for (final s in items) _itemCard(context, s, canEdit),
          ],
        ),
      ),
      floatingActionButton:
          canEdit
              ? FloatingActionButton.extended(
                onPressed: () => _editDialog(context, null),
                icon: const Icon(Icons.add),
                label: const Text('단계 추가'),
              )
              : null,
    );
  }

  Widget _itemCard(BuildContext context, ScheduleItem s, bool canEdit) {
    final color = _color(s.status);
    final range = [
      _fmt(s.startDate),
      _fmt(s.endDate),
    ].where((e) => e.isNotEmpty).join(' – ');
    return Padding(
      padding: const EdgeInsets.only(bottom: GeckoDimensions.sm),
      child: SoftCard(
        onTap: canEdit ? () => _editDialog(context, s) : null,
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: GeckoDimensions.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (range.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      range,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
              ),
              child: Text(
                s.status.label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _editDialog(BuildContext context, ScheduleItem? existing) {
    final name = TextEditingController(text: existing?.name ?? '');
    ScheduleStatus status = existing?.status ?? ScheduleStatus.planned;
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setLocal) => GeckoDialog(
                  title: existing == null ? '단계 추가' : '단계 수정',
                  icon: Icons.event_outlined,
                  iconColor: GeckoColors.roseGold,
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: name,
                        decoration: const InputDecoration(
                          labelText: '단계명 (예: 골조 공사)',
                        ),
                      ),
                      const SizedBox(height: GeckoDimensions.sm),
                      Wrap(
                        spacing: GeckoDimensions.xs,
                        children: [
                          for (final s in ScheduleStatus.values)
                            ChoiceChip(
                              label: Text(s.label),
                              selected: status == s,
                              onSelected: (_) => setLocal(() => status = s),
                            ),
                        ],
                      ),
                    ],
                  ),
                  actions: [
                    if (existing != null)
                      TextButton(
                        onPressed: () {
                          context.read<ProjectProvider>().removeScheduleItem(
                            projectId,
                            existing.id,
                          );
                          Navigator.pop(ctx);
                        },
                        child: const Text(
                          '삭제',
                          style: TextStyle(color: GeckoColors.error),
                        ),
                      ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (name.text.trim().isEmpty) return;
                        context.read<ProjectProvider>().setScheduleItem(
                          projectId,
                          ScheduleItem(
                            id: existing?.id ?? const Uuid().v4(),
                            name: name.text.trim(),
                            status: status,
                            startDate: existing?.startDate,
                            endDate: existing?.endDate,
                          ),
                        );
                        Navigator.pop(ctx);
                      },
                      child: const Text('저장'),
                    ),
                  ],
                ),
          ),
    );
  }
}
