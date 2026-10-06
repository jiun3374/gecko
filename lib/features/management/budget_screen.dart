import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/budget_category.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

/// ⑰ 예산 대시보드 — 요약 + 카테고리별 지출 + 초과 표시. 시공사만 편집.
class BudgetScreen extends StatelessWidget {
  final String projectId;
  const BudgetScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final canEdit =
        context.watch<AuthProvider>().currentUser?.role.canEditBudgetSchedule ??
        false;
    if (project == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('예산')),
        body: const Center(child: Text('현장을 찾을 수 없습니다')),
      );
    }
    final cats = project.budgetCategories;
    final overCount = cats.where((c) => c.over).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('예산 대시보드'),
        actions: [
          if (canEdit && cats.isEmpty)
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '예산 요약',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: GeckoDimensions.sm),
                  _sumRow(context, '총 예산', wonFmt(project.budgetTotal), null),
                  _sumRow(context, '집행액', wonFmt(project.budgetSpent), null),
                  _sumRow(
                    context,
                    '잔여',
                    wonFmt(project.budgetRemaining),
                    project.budgetRemaining < 0
                        ? GeckoColors.error
                        : GeckoColors.success,
                  ),
                  if (overCount > 0) ...[
                    const SizedBox(height: GeckoDimensions.sm),
                    Text(
                      '예산 초과 $overCount건',
                      style: const TextStyle(
                        color: GeckoColors.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: GeckoDimensions.md),
            if (cats.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: GeckoDimensions.xl),
                child: Center(child: Text('등록된 예산 항목이 없습니다')),
              )
            else
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '카테고리별 지출 현황',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: GeckoDimensions.sm),
                    for (var i = 0; i < cats.length; i++)
                      _catRow(
                        context,
                        cats[i],
                        canEdit ? () => _editDialog(context, i, cats[i]) : null,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      floatingActionButton:
          canEdit
              ? FloatingActionButton.extended(
                onPressed: () => _editDialog(context, null, null),
                icon: const Icon(Icons.add),
                label: const Text('항목 추가'),
              )
              : null,
    );
  }

  Widget _sumRow(BuildContext context, String k, String v, Color? color) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Text(
              k,
              style: TextStyle(
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
            const Spacer(),
            Text(
              v,
              style: TextStyle(fontWeight: FontWeight.w800, color: color),
            ),
          ],
        ),
      );

  Widget _catRow(BuildContext context, BudgetCategory c, VoidCallback? onTap) {
    final cs = Theme.of(context).colorScheme;
    final ratio = c.total == 0 ? 0.0 : (c.spent / c.total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  c.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '${wonFmt(c.spent)} / ${wonFmt(c.total)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 7,
                backgroundColor: cs.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation(
                  c.over ? GeckoColors.error : cs.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _editDialog(BuildContext context, int? index, BudgetCategory? existing) {
    final name = TextEditingController(text: existing?.name ?? '');
    final spent = TextEditingController(text: existing?.spent.toString() ?? '');
    final total = TextEditingController(text: existing?.total.toString() ?? '');
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => GeckoDialog(
            title: index == null ? '예산 항목 추가' : '예산 항목 수정',
            icon: Icons.account_balance_wallet_outlined,
            iconColor: GeckoColors.roseGold,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: '카테고리'),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                TextField(
                  controller: spent,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '집행액 (원)'),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                TextField(
                  controller: total,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '예산 (원)'),
                ),
              ],
            ),
            actions: [
              if (index != null)
                TextButton(
                  onPressed: () {
                    context.read<ProjectProvider>().removeBudgetCategory(
                      projectId,
                      index,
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
                  context.read<ProjectProvider>().setBudgetCategory(
                    projectId,
                    BudgetCategory(
                      name: name.text.trim(),
                      spent: int.tryParse(spent.text.trim()) ?? 0,
                      total: int.tryParse(total.text.trim()) ?? 0,
                    ),
                    index: index,
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('저장'),
              ),
            ],
          ),
    );
  }
}
