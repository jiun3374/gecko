import 'budget_category.dart';
import 'participant.dart';
import 'project_alert.dart';
import 'project_status.dart';
import 'report.dart';
import 'schedule_item.dart';
import 'schedule_status.dart';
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

  // ── 와이어프레임 상세(⑥) 필드 — 전부 옵셔널(시공사가 채움) ──
  String? ownerName; // 발주처
  String? contractNo; // 계약번호
  String? contractAmount; // 계약 금액 (표시용 문자열)
  String? nextMilestone; // 다음 마일스톤
  DateTime? startDate; // 착공일
  DateTime? dueDate; // 준공 예정일
  List<Participant> participants;
  List<String> deliverables; // 산출물 (구조 도면 등)
  List<BudgetCategory> budgetCategories;
  List<ScheduleItem> scheduleItems;
  List<Report> reports;
  List<ProjectAlert> alerts;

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
    this.ownerName,
    this.contractNo,
    this.contractAmount,
    this.nextMilestone,
    this.startDate,
    this.dueDate,
    List<Participant>? participants,
    List<String>? deliverables,
    List<BudgetCategory>? budgetCategories,
    List<ScheduleItem>? scheduleItems,
    List<Report>? reports,
    List<ProjectAlert>? alerts,
    List<Stage>? stages,
  })  : participants = participants ?? [],
        deliverables = deliverables ?? [],
        budgetCategories = budgetCategories ?? [],
        scheduleItems = scheduleItems ?? [],
        reports = reports ?? [],
        alerts = alerts ?? [],
        stages = stages ?? [];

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

  /// 준공 예정일까지 남은 일수(없으면 null). 음수면 초과.
  int? get dDay {
    if (dueDate == null) return null;
    final now = DateTime.now();
    return dueDate!.difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  /// 현재 공정 = 첫 미완료 공정명(없으면 null).
  String? get currentStageLabel {
    for (final s in stages) {
      if (!s.isCompleted) return s.name;
    }
    return null;
  }

  int get budgetTotal => budgetCategories.fold(0, (s, c) => s + c.total);
  int get budgetSpent => budgetCategories.fold(0, (s, c) => s + c.spent);
  int get budgetRemaining => budgetTotal - budgetSpent;

  /// 일정 진행률 = 완료 단계 비율.
  double get scheduleProgress {
    if (scheduleItems.isEmpty) return 0.0;
    final done =
        scheduleItems.where((s) => s.status == ScheduleStatus.completed).length;
    return done / scheduleItems.length;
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
        'ownerName': ownerName,
        'contractNo': contractNo,
        'contractAmount': contractAmount,
        'nextMilestone': nextMilestone,
        'startDate': startDate?.toIso8601String(),
        'dueDate': dueDate?.toIso8601String(),
        'participants': participants.map((e) => e.toJson()).toList(),
        'deliverables': deliverables,
        'budgetCategories': budgetCategories.map((e) => e.toJson()).toList(),
        'scheduleItems': scheduleItems.map((e) => e.toJson()).toList(),
        'reports': reports.map((e) => e.toJson()).toList(),
        'alerts': alerts.map((e) => e.toJson()).toList(),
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
        ownerName: json['ownerName'] as String?,
        contractNo: json['contractNo'] as String?,
        contractAmount: json['contractAmount'] as String?,
        nextMilestone: json['nextMilestone'] as String?,
        startDate: json['startDate'] == null
            ? null
            : DateTime.parse(json['startDate'] as String),
        dueDate: json['dueDate'] == null
            ? null
            : DateTime.parse(json['dueDate'] as String),
        participants: (json['participants'] as List?)
                ?.map((e) => Participant.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        deliverables: (json['deliverables'] as List?)
                ?.map((e) => e as String)
                .toList() ??
            [],
        budgetCategories: (json['budgetCategories'] as List?)
                ?.map((e) =>
                    BudgetCategory.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        scheduleItems: (json['scheduleItems'] as List?)
                ?.map((e) => ScheduleItem.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        reports: (json['reports'] as List?)
                ?.map((e) => Report.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        alerts: (json['alerts'] as List?)
                ?.map((e) => ProjectAlert.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        stages: (json['stages'] as List?)
                ?.map((e) => Stage.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );
}
