import 'package:flutter/foundation.dart';

import '../../models/chat_message.dart';
import '../../services/local_storage_service.dart';

/// 채팅 상태 관리(로컬). 채팅방 = projectId 기준.
class ChatProvider extends ChangeNotifier {
  final LocalStorageService _storage;
  List<ChatMessage> _items = [];

  ChatProvider({LocalStorageService? storage})
    : _storage = storage ?? LocalStorageService();

  Future<void> loadAll() async {
    _items = await _storage.loadChatMessages();
    notifyListeners();
  }

  List<ChatMessage> forProject(String projectId) =>
      _items.where((m) => m.projectId == projectId).toList()
        ..sort((a, b) => a.sentAt.compareTo(b.sentAt));

  ChatMessage? lastFor(String projectId) {
    final list = forProject(projectId);
    return list.isEmpty ? null : list.last;
  }

  List<ChatMessage> attachments() =>
      _items
          .where(
            (m) => m.attachmentName != null && m.attachmentName!.isNotEmpty,
          )
          .toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));

  Future<void> send(ChatMessage m) async {
    _items.add(m);
    await _storage.saveChatMessages(_items);
    notifyListeners();
  }
}
