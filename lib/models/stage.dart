import 'site_record.dart';

/// 공정 단계 — 철거/목공/설비/도배/마감 등 업체가 자유롭게 추가.
/// 한 현장(Project) 아래에 여러 개가 순서대로 들어간다.
class Stage {
  final String id;
  String name;

  /// 표시 순서 (0부터)
  int order;

  final DateTime createdAt;
  DateTime? startedAt;
  DateTime? completedAt;

  /// 이 공정에 쌓인 기록들 (사진/영상/3D)
  List<SiteRecord> records;

  Stage({
    required this.id,
    required this.name,
    this.order = 0,
    required this.createdAt,
    this.startedAt,
    this.completedAt,
    List<SiteRecord>? records,
  }) : records = records ?? [];

  bool get isCompleted => completedAt != null;
  int get recordCount => records.length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'order': order,
        'createdAt': createdAt.toIso8601String(),
        'startedAt': startedAt?.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'records': records.map((r) => r.toJson()).toList(),
      };

  factory Stage.fromJson(Map<String, dynamic> json) => Stage(
        id: json['id'] as String,
        name: json['name'] as String,
        order: json['order'] as int? ?? 0,
        createdAt: DateTime.parse(json['createdAt'] as String),
        startedAt: json['startedAt'] == null
            ? null
            : DateTime.parse(json['startedAt'] as String),
        completedAt: json['completedAt'] == null
            ? null
            : DateTime.parse(json['completedAt'] as String),
        records: (json['records'] as List?)
                ?.map((e) => SiteRecord.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );
}
