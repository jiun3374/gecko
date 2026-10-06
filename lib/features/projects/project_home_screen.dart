import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/user_role.dart';
import '../auth/auth_provider.dart';
import '../viewer/open_local_ply.dart';
import 'invite_dialogs.dart';
import 'project_provider.dart';
import 'widgets/new_project_dialog.dart';
import 'widgets/project_card.dart';

/// ④ 프로젝트 홈 — 탭 랜딩. 히어로 + 목록 진입 + 진행 중 + 최근 업데이트.
class ProjectHomeScreen extends StatelessWidget {
  const ProjectHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final role = context.watch<AuthProvider>().currentUser?.role;
    final canCreate = role?.canCreateProject ?? false;
    final inProgress = provider.inProgressProjects;
    final activity = provider.recentActivity(limit: 3);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('홈'),
        actions: [
          if (role == UserRole.client)
            IconButton(
              icon: const Icon(Icons.group_add_outlined),
              tooltip: '초대코드로 참여',
              onPressed: () => showJoinByCodeDialog(context),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            GeckoDimensions.md,
            GeckoDimensions.sm,
            GeckoDimensions.md,
            GeckoDimensions.xxl,
          ),
          children: [
            const FadeSlideIn(index: 0, child: _HeroCard()),
            const SizedBox(height: GeckoDimensions.md),
            FadeSlideIn(
              index: 1,
              child: _ListCta(onTap: () => context.push('/projects')),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            FadeSlideIn(
              index: 2,
              child: _OpenPlyCta(onTap: () => openLocalPly(context)),
            ),
            const SizedBox(height: GeckoDimensions.lg),
            FadeSlideIn(
              index: 2,
              child: _SectionHeader(
                title: '진행 중인 프로젝트',
                count: inProgress.length,
              ),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            if (inProgress.isEmpty)
              const _EmptyHint(text: '진행 중인 프로젝트가 없습니다')
            else
              for (var i = 0; i < inProgress.length; i++) ...[
                FadeSlideIn(
                  index: 3 + i,
                  child: ProjectCard(
                    project: inProgress[i],
                    onTap: () => context.push('/project/${inProgress[i].id}'),
                  ),
                ),
                const SizedBox(height: GeckoDimensions.sm),
              ],
            const SizedBox(height: GeckoDimensions.md),
            _SectionHeader(title: '최근 업데이트', count: activity.length),
            const SizedBox(height: GeckoDimensions.sm),
            if (activity.isEmpty)
              const _EmptyHint(text: '최근 업데이트가 없습니다')
            else
              SoftCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final a in activity)
                      ListTile(
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: GeckoColors.roseGold.withValues(alpha: 0.12),
                          ),
                          child: const Icon(
                            Icons.bolt_outlined,
                            size: 18,
                            color: GeckoColors.roseGold,
                          ),
                        ),
                        title: Text(
                          a.title,
                          style: const TextStyle(fontSize: 14),
                        ),
                        trailing: Text(
                          relativeTime(a.at),
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      floatingActionButton:
          canCreate
              ? FloatingActionButton.extended(
                onPressed: () => showNewProjectDialog(context),
                icon: const Icon(Icons.add),
                label: const Text(
                  '새 현장',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              )
              : null,
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard();
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(GeckoDimensions.lg),
      decoration: BoxDecoration(
        gradient: GeckoColors.brandHero,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusXl),
        boxShadow: [
          BoxShadow(
            color: GeckoColors.primary.withValues(alpha: 0.3),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.architecture, color: Colors.white, size: 30),
          const SizedBox(height: GeckoDimensions.md),
          const Text(
            '현장을 한눈에, 시공을 스마트하게',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '진행 중인 프로젝트 현황과 3D 모델을\n언제 어디서나 확인하세요.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _ListCta extends StatelessWidget {
  final VoidCallback onTap;
  const _ListCta({required this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SoftCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.primary.withValues(alpha: 0.12),
            ),
            child: Icon(Icons.list_alt_outlined, color: cs.primary),
          ),
          const SizedBox(width: GeckoDimensions.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '프로젝트 목록 보기',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  '진행 중인 모든 프로젝트를 확인합니다',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.4)),
        ],
      ),
    );
  }
}

class _OpenPlyCta extends StatelessWidget {
  final VoidCallback onTap;
  const _OpenPlyCta({required this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SoftCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.secondary.withValues(alpha: 0.12),
            ),
            child: Icon(Icons.file_open_outlined, color: cs.secondary),
          ),
          const SizedBox(width: GeckoDimensions.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '3D 모델 파일 열기',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  '다운로드한 .ply를 뷰어로 바로 봅니다',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.4)),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final int count;
  const _SectionHeader({required this.title, required this.count});
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 6),
        Text(
          '$count',
          style: TextStyle(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.4),
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;
  const _EmptyHint({required this.text});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: GeckoDimensions.lg),
    child: Center(
      child: Text(
        text,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
        ),
      ),
    ),
  );
}
