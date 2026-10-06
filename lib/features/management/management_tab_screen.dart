import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/project_status.dart';
import '../projects/project_provider.dart';

/// ⑯ 관리 탭(시공사) — 전체 현황 + 프로젝트별 관리 진입.
class ManagementTabScreen extends StatelessWidget {
  const ManagementTabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    int countOf(ProjectStatus s) => projects.where((p) => p.status == s).length;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('관리')),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.xxl,
          ),
          children: [
            FadeSlideIn(
              index: 0,
              child: SoftCard(
                child: Row(
                  children: [
                    _stat(
                      context,
                      '진행 중',
                      countOf(ProjectStatus.inProgress),
                      GeckoColors.info,
                    ),
                    _stat(
                      context,
                      '완료',
                      countOf(ProjectStatus.completed),
                      GeckoColors.success,
                    ),
                    _stat(
                      context,
                      '보류',
                      countOf(ProjectStatus.onHold),
                      GeckoColors.warning,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: GeckoDimensions.lg),
            Text(
              '프로젝트별 관리',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            if (projects.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: GeckoDimensions.xl),
                child: Center(child: Text('프로젝트가 없습니다')),
              )
            else
              for (var i = 0; i < projects.length; i++) ...[
                FadeSlideIn(
                  index: 1 + i,
                  child: SoftCard(
                    onTap:
                        () => context.push('/project/${projects[i].id}/manage'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            projects[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '예산 집행 ${projects[i].budgetTotal == 0 ? 0 : ((projects[i].budgetSpent / projects[i].budgetTotal) * 100).round()}%',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.chevron_right,
                          color: cs.onSurface.withValues(alpha: 0.4),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: GeckoDimensions.sm),
              ],
          ],
        ),
      )),
    );
  }

  Widget _stat(BuildContext context, String label, int n, Color color) =>
      Expanded(
        child: Column(
          children: [
            Text(
              '$n',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      );
}
