import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/chat_message.dart';
import 'chat_provider.dart';

enum _Kind { all, image, doc, etc }

/// ⑮ 파일 보관함 — 채팅 첨부 전체 집계 + 종류 필터.
class FileVaultScreen extends StatefulWidget {
  const FileVaultScreen({super.key});
  @override
  State<FileVaultScreen> createState() => _FileVaultScreenState();
}

class _FileVaultScreenState extends State<FileVaultScreen> {
  _Kind _filter = _Kind.all;

  bool _match(ChatMessage m) {
    if (_filter == _Kind.all) return true;
    final n = (m.attachmentName ?? '').toLowerCase();
    final isImg =
        n.endsWith('.jpg') ||
        n.endsWith('.jpeg') ||
        n.endsWith('.png') ||
        n.endsWith('.gif');
    final isDoc =
        n.endsWith('.pdf') ||
        n.endsWith('.doc') ||
        n.endsWith('.docx') ||
        n.endsWith('.xls') ||
        n.endsWith('.xlsx') ||
        n.endsWith('.ppt') ||
        n.endsWith('.pptx');
    return switch (_filter) {
      _Kind.image => isImg,
      _Kind.doc => isDoc,
      _Kind.etc => !isImg && !isDoc,
      _Kind.all => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final all = context.watch<ChatProvider>().attachments();
    final list = all.where(_match).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('파일 보관함')),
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
                  _chip('전체', _Kind.all),
                  _chip('이미지', _Kind.image),
                  _chip('문서', _Kind.doc),
                  _chip('기타', _Kind.etc),
                ],
              ),
            ),
            Expanded(
              child:
                  list.isEmpty
                      ? const Center(child: Text('공유된 파일이 없습니다'))
                      : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          GeckoDimensions.md,
                          GeckoDimensions.sm,
                          GeckoDimensions.md,
                          GeckoDimensions.xxl,
                        ),
                        itemCount: list.length,
                        separatorBuilder:
                            (_, __) =>
                                const SizedBox(height: GeckoDimensions.sm),
                        itemBuilder: (context, i) {
                          final m = list[i];
                          final cs = Theme.of(context).colorScheme;
                          return SoftCard(
                            child: Row(
                              children: [
                                Icon(
                                  Icons.insert_drive_file_outlined,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: GeckoDimensions.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        m.attachmentName!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        '${m.senderName} · ${m.sentAt.year}-${m.sentAt.month.toString().padLeft(2, '0')}-${m.sentAt.day.toString().padLeft(2, '0')}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: cs.onSurface.withValues(
                                            alpha: 0.55,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, _Kind k) => Padding(
    padding: const EdgeInsets.only(right: GeckoDimensions.xs),
    child: ChoiceChip(
      label: Text(label),
      selected: _filter == k,
      onSelected: (_) => setState(() => _filter = k),
    ),
  );
}
