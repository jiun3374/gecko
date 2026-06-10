import 'project_status.dart';
import 'site_record.dart';
import 'stage.dart';

/// 현장(프로젝트) — 최상위 단위. 업체가 생성하고 고객과 공유한다.
/// 아래에 공정(Stage)들이, 각 공정 아래에 기록(SiteRecord)들이 들어간다.
class Project {
  final String id;
  String name; // 현장명 (예: "강남 ㅇㅇ아파트 리모델링")

  String? address;
  String? clientName; // 고객명
  String? clientContact; // 고객 연락처
  String? companyName; // 시공 업체명

  final DateTime createdAt;
  ProjectStatus status;

  /// 대표 썸네일 경로
  String? thumbnailPath;

  /// 공정 단계 목록 (order 순)
  List<Stage> stages;

  Project({
    required this.id,
    required this.name,
    this.address,
    this.clientName,
    this.clientContact,
    this.companyName,
    required this.createdAt,
    this.status = ProjectStatus.inProgress,
    this.thumbnailPath,
    List<Stage>? stages,
  }) : stages = stages ?? [];

  /// 모든 공정의 기록을 합친 것
  List<SiteRecord> get allRecords =>
      stages.expand((s) => s.records).toList();

  int get recordCount => allRecords.length;

  /// 완료된 공정 비율 (0.0~1.0). 공정이 없으면 0.
  double get progress {
    if (stages.isEmpty) return 0.0;
    final done = stages.where((s) => s.isCompleted).length;
    return done / stages.length;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'address': address,
        'clientName': clientName,
        'clientContact': clientContact,
        'companyName': companyName,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'thumbnailPath': thumbnailPath,
        'stages': stages.map((s) => s.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> json) => Project(
        id: json['id'] as String,
        name: json['name'] as String,
        address: json['address'] as String?,
        clientName: json['clientName'] as String?,
        clientContact: json['clientContact'] as String?,
        companyName: json['companyName'] as String?,
        createdAt: DateTime.parse(json['createdAt'] as String),
        status: ProjectStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => ProjectStatus.inProgress,
        ),
        thumbnailPath: json['thumbnailPath'] as String?,
        stages: (json['stages'] as List?)
                ?.map((e) => Stage.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );
}
