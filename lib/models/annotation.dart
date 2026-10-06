import 'annotation_status.dart';
import 'user_role.dart';

/// 3D 모델/현장에 대한 주석. 고객이 작성(질문), 시공사가 답변.
class Annotation {
  final String id;
  final String projectId;
  String title;
  String body;
  String? locationTag; // 예: '1F', '옥상'
  AnnotationStatus status;
  final String authorName;
  final UserRole authorRole;
  final DateTime createdAt;
  String? reply;
  DateTime? replyAt;

  Annotation({
    required this.id,
    required this.projectId,
    required this.title,
    required this.body,
    this.locationTag,
    this.status = AnnotationStatus.unresolved,
    required this.authorName,
    required this.authorRole,
    required this.createdAt,
    this.reply,
    this.replyAt,
  });

  Annotation copyWith(
          {String? reply, AnnotationStatus? status, DateTime? replyAt}) =>
      Annotation(
        id: id,
        projectId: projectId,
        title: title,
        body: body,
        locationTag: locationTag,
        status: status ?? this.status,
        authorName: authorName,
        authorRole: authorRole,
        createdAt: createdAt,
        reply: reply ?? this.reply,
        replyAt: replyAt ?? this.replyAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'title': title,
        'body': body,
        'locationTag': locationTag,
        'status': status.name,
        'authorName': authorName,
        'authorRole': authorRole.name,
        'createdAt': createdAt.toIso8601String(),
        'reply': reply,
        'replyAt': replyAt?.toIso8601String(),
      };

  factory Annotation.fromJson(Map<String, dynamic> j) => Annotation(
        id: j['id'] as String,
        projectId: j['projectId'] as String,
        title: j['title'] as String,
        body: j['body'] as String,
        locationTag: j['locationTag'] as String?,
        status: annotationStatusFromName(j['status'] as String?),
        authorName: j['authorName'] as String,
        authorRole: userRoleFromName(j['authorRole'] as String?),
        createdAt: DateTime.parse(j['createdAt'] as String),
        reply: j['reply'] as String?,
        replyAt: j['replyAt'] == null
            ? null
            : DateTime.parse(j['replyAt'] as String),
      );
}
