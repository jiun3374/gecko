import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/schedule_status.dart';
import '../projects/project_provider.dart';

/// ⑳ 보고서 상세 — 정보/요약/공정 진행률/다운로드(목업).
class ReportDetailScreen extends StatelessWidget {
  final String projectId;
  final String reportId;
  const ReportDetailScreen({
    super.key,
    required this.projectId,
    required this.reportId,
  });

  String _d(DateTime d) =>
      '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final project = provider.getProject(projectId);
    final report = provider.findReport(projectId, reportId);
    if (project == null || report == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('보고서')),
        body: const Center(child: Text('보고서를 찾을 수 없습니다')),
      );
    }
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('보고서 상세')),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.xxl + GeckoDimensions.lg,
          ),
          children: [
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          report.title,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(
                            GeckoDimensions.radiusFull,
                          ),
                        ),
                        child: Text(
                          report.format,
                          style: TextStyle(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: GeckoDimensions.sm),
                  _kv(context, '작성일', _d(report.createdAt)),
                  _kv(context, '작성자', report.authorName),
                  _kv(context, '사진 포함', report.includePhotos ? '예' : '아니오'),
                ],
              ),
            ),
            const SizedBox(height: GeckoDimensions.md),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '보고서 요약',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(report.summary, style: const TextStyle(height: 1.5)),
                ],
              ),
            ),
            const SizedBox(height: GeckoDimensions.md),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '공정 진행률',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: GeckoDimensions.sm),
                  _progRow(context, '전체', project.scheduleProgress),
                  for (final s in project.scheduleItems)
                    _progRow(
                      context,
                      s.name,
                      s.status == ScheduleStatus.completed
                          ? 1.0
                          : s.status == ScheduleStatus.inProgress
                          ? 0.5
                          : 0.0,
                    ),
                ],
              ),
            ),
            const SizedBox(height: GeckoDimensions.lg),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                onPressed:
                    () => ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('다운로드는 준비 중입니다')),
                    ),
                icon: const Icon(Icons.download_outlined),
                label: const Text('저장 / 다운로드'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _progRow(BuildContext context, String label, double v) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 6,
                backgroundColor: cs.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${(v * 100).round()}%',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(
          width: 88,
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
}
