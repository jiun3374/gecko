/// 진행 보고서 레코드(로컬 목업 — 실제 PDF 없음).
class Report {
  final String id;
  final String projectId;
  String title;
  String type;
  String format; // 'PDF' 등
  String authorName;
  bool includePhotos;
  String summary;
  final DateTime createdAt;

  Report({
    required this.id,
    required this.projectId,
    required this.title,
    required this.type,
    required this.format,
    required this.authorName,
    required this.includePhotos,
    required this.summary,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'title': title,
        'type': type,
        'format': format,
        'authorName': authorName,
        'includePhotos': includePhotos,
        'summary': summary,
        'createdAt': createdAt.toIso8601String(),
      };
  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: j['id'] as String,
        projectId: j['projectId'] as String,
        title: j['title'] as String,
        type: j['type'] as String,
        format: j['format'] as String,
        authorName: j['authorName'] as String,
        includePhotos: j['includePhotos'] as bool? ?? false,
        summary: j['summary'] as String? ?? '',
        createdAt: DateTime.parse(j['createdAt'] as String),
      );
}
