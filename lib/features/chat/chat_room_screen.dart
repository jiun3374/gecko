import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../models/chat_message.dart';
import '../../models/user_role.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';
import 'chat_provider.dart';

/// ⑭ 채팅방 — 말풍선 + 입력바(텍스트/첨부/전송).
class ChatRoomScreen extends StatefulWidget {
  final String projectId;
  const ChatRoomScreen({super.key, required this.projectId});
  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final _ctl = TextEditingController();
  String? _pendingName;
  String? _pendingPath;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    final r = await FilePicker.platform.pickFiles();
    if (r != null && r.files.isNotEmpty) {
      setState(() {
        _pendingName = r.files.first.name;
        _pendingPath = r.files.first.path;
      });
    }
  }

  void _send() {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final text = _ctl.text.trim();
    if (text.isEmpty && _pendingName == null) return;
    context.read<ChatProvider>().send(
      ChatMessage(
        id: const Uuid().v4(),
        projectId: widget.projectId,
        senderName: user.name,
        senderRole: user.role,
        text: text,
        sentAt: DateTime.now(),
        attachmentName: _pendingName,
        attachmentPath: _pendingPath,
      ),
    );
    _ctl.clear();
    setState(() {
      _pendingName = null;
      _pendingPath = null;
    });
  }

  String _time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(
      widget.projectId,
    );
    final user = context.watch<AuthProvider>().currentUser;
    final msgs = context.watch<ChatProvider>().forProject(widget.projectId);

    return Scaffold(
      appBar: AppBar(title: Text(project?.name ?? '채팅')),
      body: Column(
        children: [
          Expanded(
            child:
                msgs.isEmpty
                    ? const Center(child: Text('첫 메시지를 보내보세요'))
                    : ListView.builder(
                      padding: const EdgeInsets.all(GeckoDimensions.md),
                      itemCount: msgs.length,
                      itemBuilder:
                          (context, i) => _Bubble(
                            m: msgs[i],
                            mine: msgs[i].senderRole == user?.role,
                            time: _time(msgs[i].sentAt),
                          ),
                    ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.all(GeckoDimensions.sm),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                boxShadow: [
                  BoxShadow(
                    color: GeckoColors.shadowTint.withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_pendingName != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.attach_file, size: 16),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _pendingName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed:
                                () => setState(() {
                                  _pendingName = null;
                                  _pendingPath = null;
                                }),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: _attach,
                      ),
                      Expanded(
                        child: TextField(
                          controller: _ctl,
                          decoration: const InputDecoration(
                            hintText: '메시지를 입력하세요',
                            isDense: true,
                          ),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        icon: const Icon(Icons.send),
                        onPressed: _send,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage m;
  final bool mine;
  final String time;
  const _Bubble({required this.m, required this.mine, required this.time});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = mine ? cs.primary : cs.surfaceContainerHighest;
    final fg = mine ? Colors.white : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment:
            mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(
            '${m.senderName} · ${m.senderRole.label}',
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurface.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(height: 2),
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.72,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m.attachmentName != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.insert_drive_file_outlined,
                        size: 16,
                        color: fg,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          m.attachmentName!,
                          style: TextStyle(
                            color: fg,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (m.text.isNotEmpty)
                  Text(m.text, style: TextStyle(color: fg, height: 1.35)),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            time,
            style: TextStyle(
              fontSize: 10,
              color: cs.onSurface.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }
}
