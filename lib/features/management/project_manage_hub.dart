import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';

/// 프로젝트 관리 허브 — 예산/일정/(보고서 준비중) 진입.
class ProjectManageHub extends StatelessWidget {
  final String projectId;
  const ProjectManageHub({super.key, required this.projectId});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap) =>
        SoftCard(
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
                child: Icon(icon, color: cs.primary),
              ),
              const SizedBox(width: GeckoDimensions.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: cs.onSurface.withValues(alpha: 0.4),
              ),
            ],
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('프로젝트 관리')),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(GeckoDimensions.md),
          children: [
            tile(
              Icons.account_balance_wallet_outlined,
              '예산 대시보드',
              '예산 집행 현황과 카테고리별 지출',
              () => context.push('/project/$projectId/budget'),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            tile(
              Icons.event_note_outlined,
              '일정 관리',
              '시공 단계별 일정과 진행률',
              () => context.push('/project/$projectId/schedule'),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            tile(
              Icons.description_outlined,
              '알림·보고서',
              '단계 알림 전송과 진행 보고서',
              () => context.push('/project/$projectId/reports'),
            ),
          ],
        ),
      )),
    );
  }
}
