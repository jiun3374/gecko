import 'alert_target.dart';

/// 시공 단계 변경 등 고객/전체에 보낸 알림 레코드(로컬).
class ProjectAlert {
  final String id;
  final String projectId;
  String stageName;
  AlertTarget target;
  String message;
  final DateTime sentAt;

  ProjectAlert({
    required this.id,
    required this.projectId,
    required this.stageName,
    required this.target,
    required this.message,
    required this.sentAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'stageName': stageName,
        'target': target.name,
        'message': message,
        'sentAt': sentAt.toIso8601String(),
      };
  factory ProjectAlert.fromJson(Map<String, dynamic> j) => ProjectAlert(
        id: j['id'] as String,
        projectId: j['projectId'] as String,
        stageName: j['stageName'] as String,
        target: alertTargetFromName(j['target'] as String?),
        message: j['message'] as String,
        sentAt: DateTime.parse(j['sentAt'] as String),
      );
}
