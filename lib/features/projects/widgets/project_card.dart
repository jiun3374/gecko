import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/widgets/soft_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../models/project.dart';
import '../../../models/project_status.dart';

/// 프로젝트 목록/홈 공용 카드. onDelete가 null이면 더보기 메뉴를 숨긴다(고객).
class ProjectCard extends StatelessWidget {
  final Project project;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const ProjectCard({
    super.key,
    required this.project,
    required this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final subtitle = [
      if (project.clientName?.isNotEmpty ?? false) '고객: ${project.clientName}',
      if (project.address?.isNotEmpty ?? false) project.address!,
    ].join(' · ');

    return SoftCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Thumbnail(path: project.thumbnailPath, color: cs.primary),
              const SizedBox(width: GeckoDimensions.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              StatusBadge(status: project.status),
              if (onDelete != null)
                PopupMenuButton<String>(
                  icon: Icon(
                    Icons.more_vert,
                    color: cs.onSurface.withValues(alpha: 0.5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      GeckoDimensions.radiusMd,
                    ),
                  ),
                  onSelected: (v) {
                    if (v == 'delete') onDelete!.call();
                  },
                  itemBuilder:
                      (_) => const [
                        PopupMenuItem(value: 'delete', child: Text('삭제')),
                      ],
                ),
            ],
          ),
          const SizedBox(height: GeckoDimensions.md),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    GeckoDimensions.radiusFull,
                  ),
                  child: LinearProgressIndicator(
                    value: project.progress,
                    minHeight: 7,
                    backgroundColor: cs.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation(
                      project.status == ProjectStatus.completed
                          ? GeckoColors.success
                          : cs.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: GeckoDimensions.sm),
              Text(
                '${(project.progress * 100).round()}%',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          const SizedBox(height: GeckoDimensions.xs),
          Text(
            '공정 ${project.stages.length} · 기록 ${project.recordCount}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: cs.onSurface.withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final String? path;
  final Color color;
  const _Thumbnail({required this.path, required this.color});

  @override
  Widget build(BuildContext context) {
    const size = 52.0;
    if (path != null && File(path!).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        child: Image.file(
          File(path!),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.18),
            color.withValues(alpha: 0.08),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
      ),
      child: Icon(Icons.home_work_outlined, color: color),
    );
  }
}
