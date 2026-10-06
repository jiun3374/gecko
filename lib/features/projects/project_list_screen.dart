import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../models/project.dart';
import '../../models/project_status.dart';
import '../auth/auth_provider.dart';
import 'project_provider.dart';
import 'widgets/new_project_dialog.dart';
import 'widgets/project_card.dart';

/// ⑤ 프로젝트 목록 — 상태 필터 + 카드 리스트.
class ProjectListScreen extends StatefulWidget {
  const ProjectListScreen({super.key});
  @override
  State<ProjectListScreen> createState() => _ProjectListScreenState();
}

class _ProjectListScreenState extends State<ProjectListScreen> {
  ProjectStatus? _filter; // null = 전체

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final role = context.watch<AuthProvider>().currentUser?.role;
    final canCreate = role?.canCreateProject ?? false;
    final all = provider.projects;
    final list =
        _filter == null ? all : all.where((p) => p.status == _filter).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('프로젝트 목록')),
      body: GeckoBackdrop(
        child: Column(
          children: [
            _FilterBar(
              selected: _filter,
              onSelect: (f) => setState(() => _filter = f),
            ),
            Expanded(
              child:
                  list.isEmpty
                      ? const Center(child: Text('해당 상태의 프로젝트가 없습니다'))
                      : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          GeckoDimensions.md,
                          GeckoDimensions.sm,
                          GeckoDimensions.md,
                          GeckoDimensions.xxl + GeckoDimensions.xl,
                        ),
                        itemCount: list.length,
                        separatorBuilder:
                            (_, __) =>
                                const SizedBox(height: GeckoDimensions.md),
                        itemBuilder:
                            (context, i) => FadeSlideIn(
                              index: i,
                              child: ProjectCard(
                                project: list[i],
                                onTap:
                                    () =>
                                        context.push('/project/${list[i].id}'),
                                onDelete:
                                    canCreate
                                        ? () => _confirmDelete(context, list[i])
                                        : null,
                              ),
                            ),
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

  Future<void> _confirmDelete(BuildContext context, Project project) async {
    final ok = await showGeckoConfirm(
      context: context,
      title: '현장 삭제',
      message: '"${project.name}" 현장과 모든 공정·기록을 삭제하시겠습니까?',
      confirmText: '삭제',
      destructive: true,
    );
    if (ok && context.mounted) {
      context.read<ProjectProvider>().deleteProject(project.id);
    }
  }
}

class _FilterBar extends StatelessWidget {
  final ProjectStatus? selected;
  final ValueChanged<ProjectStatus?> onSelect;
  const _FilterBar({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final items = <(String, ProjectStatus?)>[
      ('전체', null),
      ('진행중', ProjectStatus.inProgress),
      ('완료', ProjectStatus.completed),
      ('보류', ProjectStatus.onHold),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: GeckoDimensions.md,
          vertical: GeckoDimensions.sm,
        ),
        children: [
          for (final (label, status) in items)
            Padding(
              padding: const EdgeInsets.only(right: GeckoDimensions.xs),
              child: ChoiceChip(
                label: Text(label),
                selected: selected == status,
                onSelected: (_) => onSelect(status),
              ),
            ),
        ],
      ),
    );
  }
}
