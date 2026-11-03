import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/project.dart';
import '../auth/auth_provider.dart';
import 'invite_dialogs.dart';
import 'project_provider.dart';

/// ⑥ 프로젝트 상세(개요) — 기본정보/진행·일정/산출물/관련 파일/참여자 + 액션.
/// 공정·기록 관리는 '3D 모델·기록 보기'로 /project/:id/stages 진입.
class ProjectDetailScreen extends StatelessWidget {
  final String projectId;
  const ProjectDetailScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    if (project == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('현장')),
        body: SafeArea(top: false, child: const Center(child: Text('현장을 찾을 수 없습니다'))),
      );
    }
    final canEdit =
        context.watch<AuthProvider>().currentUser?.role.canEditProject ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(project.name),
        actions: [
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.person_add_alt_1_outlined),
              tooltip: '고객 초대',
              onPressed: () => showInviteCodeDialog(context, projectId),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            GeckoDimensions.md,
            GeckoDimensions.sm,
            GeckoDimensions.md,
            GeckoDimensions.xxl + GeckoDimensions.lg,
          ),
          children: [
            _HeaderCard(project: project),
            const SizedBox(height: GeckoDimensions.md),
            _InfoCard(project: project),
            const SizedBox(height: GeckoDimensions.md),
            _ProgressCard(project: project),
            if (project.deliverables.isNotEmpty) ...[
              const SizedBox(height: GeckoDimensions.md),
              _DeliverablesCard(items: project.deliverables),
            ],
            const SizedBox(height: GeckoDimensions.md),
            _FilesCard(
              project: project,
              onAll: () => context.push('/project/$projectId/stages'),
            ),
            if (project.participants.isNotEmpty) ...[
              const SizedBox(height: GeckoDimensions.md),
              _ParticipantsCard(project: project),
            ],
            const SizedBox(height: GeckoDimensions.lg),
            _ActionButtons(projectId: projectId, canEdit: canEdit),
          ],
        ),
      )),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  final Project project;
  const _HeaderCard({required this.project});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = project.dDay;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusBadge(status: project.status),
              const Spacer(),
              if (d != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(
                      GeckoDimensions.radiusFull,
                    ),
                  ),
                  child: Text(
                    d >= 0 ? 'D-$d' : 'D+${-d}',
                    style: TextStyle(
                      color: cs.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: GeckoDimensions.sm),
          Text(
            project.name,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (project.contractNo != null) ...[
            const SizedBox(height: 4),
            Text(
              '계약번호 ${project.contractNo}',
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final Project project;
  const _InfoCard({required this.project});
  @override
  Widget build(BuildContext context) {
    final rows =
        <(String, String?)>[
          ('발주처', project.ownerName),
          ('시공사', project.companyName),
          ('계약 금액', project.contractAmount),
          ('현장 위치', project.address),
        ].where((e) => e.$2 != null && e.$2!.isNotEmpty).toList();
    return _CardSection(
      title: '프로젝트 기본 정보',
      child:
          rows.isEmpty
              ? const _Muted('등록된 기본 정보가 없습니다')
              : Column(
                children: [for (final (k, v) in rows) _kv(context, k, v!)],
              ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  final Project project;
  const _ProgressCard({required this.project});
  String _fmt(DateTime? d) =>
      d == null
          ? '—'
          : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _CardSection(
      title: '진행 상태 및 주요 일정',
      child: Column(
        children: [
          Row(
            children: [
              const Text('전체 진행률'),
              const Spacer(),
              Text(
                '${(project.progress * 100).round()}%',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
            child: LinearProgressIndicator(
              value: project.progress,
              minHeight: 7,
              backgroundColor: cs.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: GeckoDimensions.md),
          _kv(context, '착공일', _fmt(project.startDate)),
          _kv(context, '준공 예정일', _fmt(project.dueDate)),
          _kv(context, '현재 공정 단계', project.currentStageLabel ?? '—'),
          _kv(context, '다음 마일스톤', project.nextMilestone ?? '—'),
        ],
      ),
    );
  }
}

class _DeliverablesCard extends StatelessWidget {
  final List<String> items;
  const _DeliverablesCard({required this.items});
  @override
  Widget build(BuildContext context) => _CardSection(
    title: '상세 설명 및 산출물',
    child: Wrap(
      spacing: GeckoDimensions.xs,
      runSpacing: GeckoDimensions.xs,
      children: [for (final d in items) Chip(label: Text(d))],
    ),
  );
}

class _FilesCard extends StatelessWidget {
  final Project project;
  final VoidCallback onAll;
  const _FilesCard({required this.project, required this.onAll});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final records = project.allRecords;
    return _CardSection(
      title: '관련 파일 및 첨부 자료',
      trailing: TextButton(onPressed: onAll, child: const Text('공정·기록 보기')),
      child:
          records.isEmpty
              ? const _Muted('첨부된 기록이 없습니다')
              : Column(
                children: [
                  for (final r in records.take(4))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.insert_drive_file_outlined,
                        color: cs.primary,
                      ),
                      title: Text(
                        r.caption ?? '기록',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${r.type.name} · ${r.capturedAt.year}-${r.capturedAt.month.toString().padLeft(2, '0')}-${r.capturedAt.day.toString().padLeft(2, '0')}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
    );
  }
}

class _ParticipantsCard extends StatelessWidget {
  final Project project;
  const _ParticipantsCard({required this.project});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _CardSection(
      title: '참여자 및 담당자',
      child: Column(
        children: [
          for (final p in project.participants)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: cs.primary.withValues(alpha: 0.14),
                child: Text(
                  p.name.characters.first,
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              title: Text(p.name),
              subtitle: Text(p.role, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class _ActionButtons extends StatelessWidget {
  final String projectId;
  final bool canEdit;
  const _ActionButtons({required this.projectId, required this.canEdit});
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton.icon(
            onPressed: () => context.push('/project/$projectId/timeline'),
            icon: const Icon(Icons.view_in_ar_outlined),
            label: const Text('3D 모델 타임라인'),
          ),
        ),
        const SizedBox(height: GeckoDimensions.sm),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => context.push('/project/$projectId/stages'),
                icon: const Icon(Icons.layers_outlined),
                label: const Text('공정·기록'),
              ),
            ),
            const SizedBox(width: GeckoDimensions.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    () => context.push('/project/$projectId/annotations'),
                icon: const Icon(Icons.comment_outlined),
                label: const Text('주석'),
              ),
            ),
          ],
        ),
        const SizedBox(height: GeckoDimensions.sm),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: OutlinedButton.icon(
            onPressed: () => context.push('/project/$projectId/manage'),
            icon: const Icon(Icons.dashboard_outlined),
            label: const Text('예산·일정 관리'),
          ),
        ),
      ],
    );
  }
}

// ── 공용 헬퍼 ──
class _CardSection extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  const _CardSection({required this.title, required this.child, this.trailing});
  @override
  Widget build(BuildContext context) => SoftCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            if (trailing != null) trailing!,
          ],
        ),
        const SizedBox(height: GeckoDimensions.sm),
        child,
      ],
    ),
  );
}

Widget _kv(BuildContext context, String k, String v) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 96,
        child: Text(
          k,
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.55),
          ),
        ),
      ),
      Expanded(
        child: Text(
          v,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    ],
  ),
);

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
    ),
  );
}
