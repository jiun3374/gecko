import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../projects/project_provider.dart';

/// 고객 '알림·보고서' 탭 — 프로젝트 선택 → 보고서 열람.
class ReportsTabScreen extends StatelessWidget {
  const ReportsTabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    return Scaffold(
      appBar: AppBar(title: const Text('알림·보고서')),
      body: GeckoBackdrop(
        child:
            projects.isEmpty
                ? const Center(child: Text('프로젝트가 없습니다'))
                : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    GeckoDimensions.md,
                    GeckoDimensions.md,
                    GeckoDimensions.md,
                    GeckoDimensions.xxl,
                  ),
                  itemCount: projects.length,
                  separatorBuilder:
                      (_, __) => const SizedBox(height: GeckoDimensions.sm),
                  itemBuilder: (context, i) {
                    final p = projects[i];
                    final cs = Theme.of(context).colorScheme;
                    return FadeSlideIn(
                      index: i,
                      child: SoftCard(
                        onTap: () => context.push('/project/${p.id}/reports'),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: cs.primary.withValues(alpha: 0.12),
                              ),
                              child: Icon(
                                Icons.notifications_outlined,
                                color: cs.primary,
                              ),
                            ),
                            const SizedBox(width: GeckoDimensions.md),
                            Expanded(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Text(
                              '보고서 ${p.reports.length}',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface.withValues(alpha: 0.55),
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
                    );
                  },
                ),
      ),
    );
  }
}
