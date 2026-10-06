/// 주석 처리 상태.
enum AnnotationStatus { unresolved, inProgress, resolved }

extension AnnotationStatusLabel on AnnotationStatus {
  String get label => switch (this) {
        AnnotationStatus.unresolved => '미해결',
        AnnotationStatus.inProgress => '진행중',
        AnnotationStatus.resolved => '완료',
      };
}

AnnotationStatus annotationStatusFromName(String? name) =>
    AnnotationStatus.values.firstWhere((s) => s.name == name,
        orElse: () => AnnotationStatus.unresolved);
