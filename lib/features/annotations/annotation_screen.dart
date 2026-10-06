import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/annotation.dart';
import '../../models/annotation_status.dart';
import '../auth/auth_provider.dart';
import 'annotation_provider.dart';

/// ⑪ 주석 관리 — 고객 작성(질문), 시공사 답변·상태변경.
class AnnotationScreen extends StatefulWidget {
  final String projectId;
  const AnnotationScreen({super.key, required this.projectId});
  @override
  State<AnnotationScreen> createState() => _AnnotationScreenState();
}

class _AnnotationScreenState extends State<AnnotationScreen> {
  AnnotationStatus? _filter;

  Color _statusColor(AnnotationStatus s) => switch (s) {
    AnnotationStatus.unresolved => GeckoColors.warning,
    AnnotationStatus.inProgress => GeckoColors.info,
    AnnotationStatus.resolved => GeckoColors.success,
  };

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final canAdd = user?.role.canAddAnnotation ?? false;
    final canAnswer = user?.role.canAnswerAnnotation ?? false;
    final all = context.watch<AnnotationProvider>().forProject(
      widget.projectId,
    );
    final list =
        _filter == null ? all : all.where((a) => a.status == _filter).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('주석 관리')),
      body: GeckoBackdrop(
        child: Column(
          children: [
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: GeckoDimensions.md,
                  vertical: GeckoDimensions.sm,
                ),
                children: [
                  _chip('전체', null),
                  for (final s in AnnotationStatus.values) _chip(s.label, s),
                ],
              ),
            ),
            Expanded(
              child:
                  list.isEmpty
                      ? const Center(child: Text('주석이 없습니다'))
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
                                const SizedBox(height: GeckoDimensions.sm),
                        itemBuilder:
                            (context, i) => FadeSlideIn(
                              index: i,
                              child: _AnnotationCard(
                                a: list[i],
                                color: _statusColor(list[i].status),
                                onTap:
                                    canAnswer
                                        ? () => _replyDialog(list[i])
                                        : null,
                              ),
                            ),
                      ),
            ),
          ],
        ),
      ),
      floatingActionButton:
          canAdd
              ? FloatingActionButton.extended(
                onPressed: _addDialog,
                icon: const Icon(Icons.add_comment_outlined),
                label: const Text('새 주석'),
              )
              : null,
    );
  }

  Widget _chip(String label, AnnotationStatus? s) => Padding(
    padding: const EdgeInsets.only(right: GeckoDimensions.xs),
    child: ChoiceChip(
      label: Text(label),
      selected: _filter == s,
      onSelected: (_) => setState(() => _filter = s),
    ),
  );

  void _addDialog() {
    final title = TextEditingController();
    final body = TextEditingController();
    final loc = TextEditingController();
    final user = context.read<AuthProvider>().currentUser!;
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => GeckoDialog(
            title: '새 주석',
            icon: Icons.add_comment_outlined,
            iconColor: GeckoColors.roseGold,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: '주석 제목'),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                TextField(
                  controller: body,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: '주석 내용'),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                TextField(
                  controller: loc,
                  decoration: const InputDecoration(
                    labelText: '위치 태그 (예: 1F, 옥상)',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () {
                  if (title.text.trim().isEmpty) return;
                  context.read<AnnotationProvider>().add(
                    Annotation(
                      id: const Uuid().v4(),
                      projectId: widget.projectId,
                      title: title.text.trim(),
                      body: body.text.trim(),
                      locationTag:
                          loc.text.trim().isEmpty ? null : loc.text.trim(),
                      authorName: user.name,
                      authorRole: user.role,
                      createdAt: DateTime.now(),
                    ),
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('등록'),
              ),
            ],
          ),
    );
  }

  void _replyDialog(Annotation a) {
    final reply = TextEditingController(text: a.reply ?? '');
    AnnotationStatus status = a.status;
    showGeckoDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setLocal) => GeckoDialog(
                  title: '답변 등록',
                  icon: Icons.reply_outlined,
                  iconColor: GeckoColors.roseGold,
                  message: a.title,
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: reply,
                        maxLines: 3,
                        autofocus: true,
                        decoration: const InputDecoration(labelText: '답변 내용'),
                      ),
                      const SizedBox(height: GeckoDimensions.sm),
                      Wrap(
                        spacing: GeckoDimensions.xs,
                        children: [
                          for (final s in AnnotationStatus.values)
                            ChoiceChip(
                              label: Text(s.label),
                              selected: status == s,
                              onSelected: (_) => setLocal(() => status = s),
                            ),
                        ],
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      onPressed: () {
                        context.read<AnnotationProvider>().reply(
                          a.id,
                          reply.text.trim(),
                          status: status,
                        );
                        Navigator.pop(ctx);
                      },
                      child: const Text('저장'),
                    ),
                  ],
                ),
          ),
    );
  }
}

class _AnnotationCard extends StatelessWidget {
  final Annotation a;
  final Color color;
  final VoidCallback? onTap;
  const _AnnotationCard({required this.a, required this.color, this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SoftCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(
                    GeckoDimensions.radiusFull,
                  ),
                ),
                child: Text(
                  a.status.label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (a.body.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              a.body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: cs.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ],
          const SizedBox(height: GeckoDimensions.sm),
          Row(
            children: [
              if (a.locationTag != null) ...[
                Icon(
                  Icons.place_outlined,
                  size: 14,
                  color: cs.onSurface.withValues(alpha: 0.5),
                ),
                const SizedBox(width: 2),
                Text(
                  a.locationTag!,
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(width: GeckoDimensions.sm),
              ],
              Text(
                '${a.authorName} · ${relativeTime(a.createdAt)}',
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
          if (a.reply != null && a.reply!.isNotEmpty) ...[
            const SizedBox(height: GeckoDimensions.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(GeckoDimensions.sm),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.reply, size: 16, color: cs.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(a.reply!, style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
