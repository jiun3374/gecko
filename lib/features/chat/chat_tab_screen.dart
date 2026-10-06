import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../projects/project_provider.dart';
import 'chat_provider.dart';

/// ⑫⑬ 채팅 탭 — 프로젝트별 채팅방 목록 + 파일 보관함 진입.
class ChatTabScreen extends StatelessWidget {
  const ChatTabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    final chat = context.watch<ChatProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('채팅'),
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_outlined),
            tooltip: '파일 보관함',
            onPressed: () => context.push('/files'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: GeckoBackdrop(
        child:
            projects.isEmpty
                ? const Center(child: Text('채팅할 프로젝트가 없습니다'))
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
                    final last = chat.lastFor(p.id);
                    final cs = Theme.of(context).colorScheme;
                    final preview =
                        last == null
                            ? '대화를 시작하세요'
                            : last.text.isNotEmpty
                            ? last.text
                            : '📎 ${last.attachmentName ?? '파일'}';
                    return FadeSlideIn(
                      index: i,
                      child: SoftCard(
                        onTap: () => context.push('/project/${p.id}/chat'),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: cs.primary.withValues(
                                alpha: 0.14,
                              ),
                              child: Text(
                                p.name.characters.first,
                                style: TextStyle(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: GeckoDimensions.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    preview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurface.withValues(
                                        alpha: 0.6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (last != null)
                              Text(
                                relativeTime(last.sentAt),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurface.withValues(alpha: 0.45),
                                ),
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
