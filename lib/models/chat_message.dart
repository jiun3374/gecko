import 'user_role.dart';

/// 채팅 메시지(로컬). projectId = 채팅방(프로젝트당 1개).
class ChatMessage {
  final String id;
  final String projectId;
  final String senderName;
  final UserRole senderRole;
  final String text;
  final DateTime sentAt;
  final String? attachmentName;
  final String? attachmentPath;

  ChatMessage({
    required this.id,
    required this.projectId,
    required this.senderName,
    required this.senderRole,
    required this.text,
    required this.sentAt,
    this.attachmentName,
    this.attachmentPath,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'senderName': senderName,
        'senderRole': senderRole.name,
        'text': text,
        'sentAt': sentAt.toIso8601String(),
        'attachmentName': attachmentName,
        'attachmentPath': attachmentPath,
      };
  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        projectId: j['projectId'] as String,
        senderName: j['senderName'] as String,
        senderRole: userRoleFromName(j['senderRole'] as String?),
        text: j['text'] as String,
        sentAt: DateTime.parse(j['sentAt'] as String),
        attachmentName: j['attachmentName'] as String?,
        attachmentPath: j['attachmentPath'] as String?,
      );
}
