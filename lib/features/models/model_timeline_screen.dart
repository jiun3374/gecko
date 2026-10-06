import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/record_type.dart';
import '../../models/site_record.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

/// ⑩ 3D 모델 타임라인 — 프로젝트의 3D 스캔을 날짜순으로. 탭→뷰어.
class ModelTimelineScreen extends StatelessWidget {
  final String projectId;
  const ModelTimelineScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final canScan =
        context.watch<AuthProvider>().currentUser?.role.canRunScan ?? false;
    final scans =
        (project?.allRecords ?? [])
            .where((r) => r.type == RecordType.scan3d)
            .toList()
          ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

    return Scaffold(
      appBar: AppBar(
        title: const Text('3D 모델 타임라인'),
        actions: [
          IconButton(
            icon: const Icon(Icons.comment_outlined),
            tooltip: '주석',
            onPressed: () => context.push('/project/$projectId/annotations'),
          ),
          IconButton(
            icon: const Icon(Icons.compare_outlined),
            tooltip: '전/후 비교',
            onPressed: () => context.push('/compare/$projectId'),
          ),
        ],
      ),
      body: GeckoBackdrop(
        child:
            scans.isEmpty
                ? const Center(child: Text('아직 3D 스캔이 없습니다'))
                : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    GeckoDimensions.md,
                    GeckoDimensions.md,
                    GeckoDimensions.md,
                    GeckoDimensions.xxl + GeckoDimensions.xl,
                  ),
                  itemCount: scans.length,
                  itemBuilder:
                      (context, i) => FadeSlideIn(
                        index: i,
                        child: _TimelineTile(
                          record: scans[i],
                          isLast: i == scans.length - 1,
                          onTap:
                              scans[i].hasViewableModel
                                  ? () => context.push(
                                    '/record-view/$projectId/${scans[i].id}',
                                  )
                                  : null,
                        ),
                      ),
                ),
      ),
      floatingActionButton:
          canScan
              ? FloatingActionButton.extended(
                onPressed: () => context.push('/project/$projectId/stages'),
                icon: const Icon(Icons.add),
                label: const Text('새 스캔'),
              )
              : null,
    );
  }
}

class _TimelineTile extends StatelessWidget {
  final SiteRecord record;
  final bool isLast;
  final VoidCallback? onTap;
  const _TimelineTile({required this.record, required this.isLast, this.onTap});
  String _date(DateTime d) =>
      '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      record.hasViewableModel
                          ? cs.primary
                          : cs.onSurface.withValues(alpha: 0.25),
                  border: Border.all(color: cs.surface, width: 2),
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    color: cs.primary.withValues(alpha: 0.2),
                  ),
                ),
            ],
          ),
          const SizedBox(width: GeckoDimensions.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: GeckoDimensions.md),
              child: SoftCard(
                onTap: onTap,
                child: Row(
                  children: [
                    _thumb(context, record),
                    const SizedBox(width: GeckoDimensions.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            record.caption ?? '3D 스캔',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_date(record.capturedAt)} · ${record.phase.label}',
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (record.hasViewableModel)
                      Icon(
                        Icons.chevron_right,
                        color: cs.onSurface.withValues(alpha: 0.4),
                      )
                    else
                      Text(
                        '처리 중',
                        style: TextStyle(
                          fontSize: 11,
                          color: GeckoColors.warning,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumb(BuildContext context, SiteRecord r) {
    final cs = Theme.of(context).colorScheme;
    if (r.thumbnailPath != null && File(r.thumbnailPath!).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        child: Image.file(
          File(r.thumbnailPath!),
          width: 48,
          height: 48,
          fit: BoxFit.cover,
        ),
      );
    }
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
      ),
      child: Icon(Icons.view_in_ar, color: cs.primary),
    );
  }
}
