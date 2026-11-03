import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import 'package:uuid/uuid.dart';

import '../../repositories/project_repository.dart';
import '../../models/alert_target.dart';
import '../../models/budget_category.dart';
import '../../models/participant.dart';
import '../../models/project.dart';
import '../../models/project_alert.dart';
import '../../models/project_status.dart';
import '../../models/record_phase.dart';
import '../../models/report.dart';
import '../../models/schedule_item.dart';
import '../../models/schedule_status.dart';
import '../../models/scan_session.dart';
import '../../models/site_record.dart';
import '../../models/stage.dart';
import '../../services/local_storage_service.dart';

/// 새 데이터 계층(현장 → 공정 → 기록)의 상태 관리.
///
/// 기존 [ScanSession] 파이프라인(HomeProvider/촬영/업로드/뷰어)과 **별개**로
/// 동작한다. 파이프라인 결과는 [SiteRecord.fromScanSession] 다리를 통해
/// 기록으로 끌어온다.
class ProjectProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();
  final ProjectRepository _repo;
  final Uuid _uuid = const Uuid();

  String? _uid;
  StreamSubscription<List<Project>>? _sub;
  List<Project> _projects = [];
  bool _isLoading = false;

  ProjectProvider({ProjectRepository? repo})
    : _repo = repo ?? ProjectRepository();

  List<Project> get projects => _projects;
  bool get isLoading => _isLoading;

  /// 현재 로그인 사용자에 바인딩 → 내가 멤버인 프로젝트를 실시간 구독.
  /// (AuthProvider 변화에 따라 main.dart에서 호출)
  void bindUser(String? uid) {
    if (uid == _uid) return;
    _uid = uid;
    _sub?.cancel();
    if (uid == null) {
      _projects = [];
      _isLoading = false;
      notifyListeners();
      return;
    }
    _isLoading = true;
    notifyListeners();
    _sub = _repo
        .streamForMember(uid)
        .listen(
          (list) {
            _projects = list;
            _isLoading = false;
            notifyListeners();
          },
          onError: (e) {
            debugPrint('프로젝트 스트림 오류: $e');
            _isLoading = false;
            notifyListeners();
          },
        );
  }

  /// (호환) 기존 호출부 보존 — 실제 로드는 bindUser가 담당.
  Future<void> loadProjects() async {}

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Project? getProject(String projectId) {
    final idx = _projects.indexWhere((p) => p.id == projectId);
    return idx == -1 ? null : _projects[idx];
  }

  /// 변경된 프로젝트 문서 1개를 Firestore에 저장.
  /// 호출부에서 이미 객체를 수정한 뒤라, 먼저 화면을 즉시 갱신(낙관적)하고
  /// Firestore에 반영한다. (스트림 echo 전에 UI가 바로 새로고침됨)
  Future<void> _persist(String projectId) async {
    notifyListeners();
    if (_uid == null) return;
    final p = getProject(projectId);
    if (p == null) return;
    try {
      await _repo.update(p);
    } catch (e) {
      debugPrint('프로젝트 저장 실패: $e');
    }
  }

  // ── 현장(Project) ──

  Future<String> createProject(
    String name, {
    String? address,
    String? clientName,
    String? clientContact,
    String? companyName,
  }) async {
    final project = Project(
      id: _uuid.v4(),
      name: name,
      address: address,
      clientName: clientName,
      clientContact: clientContact,
      companyName: companyName,
      createdAt: DateTime.now(),
    );
    // 낙관적 추가(스트림이 곧 재동기화) + Firestore 문서 생성(members:[나]).
    _projects = [project, ..._projects];
    notifyListeners();
    if (_uid != null) {
      try {
        await _repo.create(project, _uid!);
      } catch (e) {
        debugPrint('프로젝트 생성 실패: $e');
      }
    }
    return project.id;
  }

  Future<void> updateProjectStatus(
    String projectId,
    ProjectStatus status,
  ) async {
    final project = getProject(projectId);
    if (project == null) return;
    project.status = status;
    await _persist(projectId);
  }

  /// 대표 썸네일이 비어 있을 때만 설정 (첫 사진 기록 등).
  Future<void> setThumbnailIfEmpty(String projectId, String path) async {
    final project = getProject(projectId);
    if (project == null) return;
    if (project.thumbnailPath != null && project.thumbnailPath!.isNotEmpty) {
      return;
    }
    project.thumbnailPath = path;
    await _persist(projectId);
  }

  Future<void> deleteProject(String projectId) async {
    _projects.removeWhere((p) => p.id == projectId);
    notifyListeners();
    await _repo.delete(projectId);
    await _storage.deleteProjectFiles(projectId);
  }

  // ── 공정(Stage) ──

  Future<String?> addStage(String projectId, String name) async {
    final project = getProject(projectId);
    if (project == null) return null;
    final stage = Stage(
      id: _uuid.v4(),
      name: name,
      order: project.stages.length,
      createdAt: DateTime.now(),
    );
    project.stages.add(stage);
    await _persist(projectId);
    return stage.id;
  }

  Future<void> renameStage(
    String projectId,
    String stageId,
    String name,
  ) async {
    final stage = _findStage(projectId, stageId);
    if (stage == null) return;
    stage.name = name;
    await _persist(projectId);
  }

  Future<void> setStageCompleted(
    String projectId,
    String stageId,
    bool completed,
  ) async {
    final stage = _findStage(projectId, stageId);
    if (stage == null) return;
    stage.completedAt = completed ? DateTime.now() : null;
    await _persist(projectId);
  }

  Future<void> deleteStage(String projectId, String stageId) async {
    final project = getProject(projectId);
    if (project == null) return;
    project.stages.removeWhere((s) => s.id == stageId);
    await _persist(projectId);
  }

  // ── 기록(SiteRecord) ──

  Future<void> addRecord(
    String projectId,
    String stageId,
    SiteRecord record,
  ) async {
    final stage = _findStage(projectId, stageId);
    if (stage == null) return;
    stage.records.add(record);
    await _persist(projectId);
  }

  /// 기존 파이프라인의 완료/진행 스캔을 3D 기록으로 끌어와 추가.
  Future<void> addScanRecord(
    String projectId,
    String stageId,
    ScanSession session, {
    SiteRecord? Function(SiteRecord)? phaseSetter,
  }) async {
    final stage = _findStage(projectId, stageId);
    if (stage == null) return;
    var record = SiteRecord.fromScanSession(session);
    record = phaseSetter?.call(record) ?? record;
    stage.records.add(record);
    await _persist(projectId);
  }

  /// 현장 태그가 달린 스캔 1건을 그 공정의 3D 기록으로 등록.
  /// 이미 같은 id의 기록이 있으면 무시(중복 방지). 등록되면 true.
  Future<bool> importScan(ScanSession session) async {
    if (!session.isProjectScan) return false;
    final project = getProject(session.projectId!);
    if (project == null) return false;
    // 이미 등록된 기록인지 (id == session.id)
    final already = project.allRecords.any((r) => r.id == session.id);
    if (already) return false;
    final stage = _findStage(session.projectId!, session.stageId!);
    if (stage == null) return false;

    final phase = RecordPhase.values.firstWhere(
      (p) => p.name == session.recordPhase,
      orElse: () => RecordPhase.during,
    );
    stage.records.add(SiteRecord.fromScanSession(session, phase: phase));
    await _persist(session.projectId!);
    return true;
  }

  /// id로 기록을 찾아 통째로 교체(진행률·상태 갱신 등). 어느 공정에 있든 탐색.
  Future<void> updateRecord(String projectId, SiteRecord updated) async {
    final project = getProject(projectId);
    if (project == null) return;
    for (final stage in project.stages) {
      final idx = stage.records.indexWhere((r) => r.id == updated.id);
      if (idx != -1) {
        stage.records[idx] = updated;
        await _persist(projectId);
        return;
      }
    }
  }

  /// 기록의 클라우드 모델 URL 설정(스캔 결과 Storage 업로드 후).
  Future<void> setRecordModelUrls(
    String projectId,
    String recordId, {
    String? modelUrl,
    String? camerasUrl,
  }) async {
    final project = getProject(projectId);
    if (project == null) return;
    for (final stage in project.stages) {
      final i = stage.records.indexWhere((r) => r.id == recordId);
      if (i != -1) {
        if (modelUrl != null) stage.records[i].modelUrl = modelUrl;
        if (camerasUrl != null) stage.records[i].camerasUrl = camerasUrl;
        await _persist(projectId);
        return;
      }
    }
  }

  Future<void> deleteRecord(String projectId, String recordId) async {
    final project = getProject(projectId);
    if (project == null) return;
    for (final stage in project.stages) {
      final before = stage.records.length;
      stage.records.removeWhere((r) => r.id == recordId);
      if (stage.records.length != before) {
        await _persist(projectId);
        return;
      }
    }
  }

  Stage? _findStage(String projectId, String stageId) {
    final project = getProject(projectId);
    if (project == null) return null;
    final idx = project.stages.indexWhere((s) => s.id == stageId);
    return idx == -1 ? null : project.stages[idx];
  }

  // ── 홈/상세 조회·편집 헬퍼 ──

  /// 진행 중인 현장만.
  List<Project> get inProgressProjects =>
      _projects.where((p) => p.status == ProjectStatus.inProgress).toList();

  /// 최근 활동 피드(현재는 현장 생성 시각 기반 — 백엔드 활동로그는 2차).
  List<ActivityItem> recentActivity({int limit = 5}) {
    final items =
        _projects
            .map(
              (p) => ActivityItem(title: '${p.name} 현장 등록됨', at: p.createdAt),
            )
            .toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    return items.take(limit).toList();
  }

  /// 상세(⑥) 정보 편집. null 인자는 건너뛴다.
  Future<void> updateProjectInfo(
    String projectId, {
    String? ownerName,
    String? contractNo,
    String? contractAmount,
    String? nextMilestone,
    DateTime? startDate,
    DateTime? dueDate,
    List<Participant>? participants,
    List<String>? deliverables,
  }) async {
    final p = getProject(projectId);
    if (p == null) return;
    if (ownerName != null) p.ownerName = ownerName;
    if (contractNo != null) p.contractNo = contractNo;
    if (contractAmount != null) p.contractAmount = contractAmount;
    if (nextMilestone != null) p.nextMilestone = nextMilestone;
    if (startDate != null) p.startDate = startDate;
    if (dueDate != null) p.dueDate = dueDate;
    if (participants != null) p.participants = participants;
    if (deliverables != null) p.deliverables = deliverables;
    await _persist(projectId);
  }

  // ── 예산/일정 (관리) ──

  Future<void> setBudgetCategory(
    String projectId,
    BudgetCategory c, {
    int? index,
  }) async {
    final p = getProject(projectId);
    if (p == null) return;
    if (index == null) {
      p.budgetCategories.add(c);
    } else if (index >= 0 && index < p.budgetCategories.length) {
      p.budgetCategories[index] = c;
    }
    await _persist(projectId);
  }

  Future<void> removeBudgetCategory(String projectId, int index) async {
    final p = getProject(projectId);
    if (p == null) return;
    if (index >= 0 && index < p.budgetCategories.length) {
      p.budgetCategories.removeAt(index);
      await _persist(projectId);
    }
  }

  Future<void> setScheduleItem(String projectId, ScheduleItem item) async {
    final p = getProject(projectId);
    if (p == null) return;
    final i = p.scheduleItems.indexWhere((s) => s.id == item.id);
    if (i == -1) {
      p.scheduleItems.add(item);
    } else {
      p.scheduleItems[i] = item;
    }
    await _persist(projectId);
  }

  Future<void> removeScheduleItem(String projectId, String itemId) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.scheduleItems.removeWhere((s) => s.id == itemId);
    await _persist(projectId);
  }

  /// 데모용 기본 예산/일정 채우기. 이미 있으면 그대로 둔다.
  Future<void> seedSampleManagement(String projectId) async {
    final p = getProject(projectId);
    if (p == null) return;
    var changed = false;
    if (p.budgetCategories.isEmpty) {
      p.budgetCategories.addAll([
        BudgetCategory(name: '철골·구조', spent: 12400000, total: 14000000),
        BudgetCategory(name: '전기·설비', spent: 8100000, total: 8000000),
        BudgetCategory(name: '내장·마감', spent: 6200000, total: 9000000),
        BudgetCategory(name: '외장·방수', spent: 4500000, total: 5500000),
      ]);
      changed = true;
    }
    if (p.scheduleItems.isEmpty) {
      p.scheduleItems.addAll([
        ScheduleItem(
          id: _uuid.v4(),
          name: '기초 공사',
          status: ScheduleStatus.completed,
          startDate: DateTime(2025, 3, 1),
          endDate: DateTime(2025, 3, 21),
        ),
        ScheduleItem(
          id: _uuid.v4(),
          name: '골조 공사',
          status: ScheduleStatus.inProgress,
          startDate: DateTime(2025, 3, 22),
          endDate: DateTime(2025, 4, 18),
        ),
        ScheduleItem(
          id: _uuid.v4(),
          name: '전기·배관 공사',
          status: ScheduleStatus.planned,
          startDate: DateTime(2025, 4, 19),
          endDate: DateTime(2025, 5, 9),
        ),
        ScheduleItem(
          id: _uuid.v4(),
          name: '내장 마감',
          status: ScheduleStatus.planned,
          startDate: DateTime(2025, 5, 10),
          endDate: DateTime(2025, 6, 6),
        ),
      ]);
      changed = true;
    }
    if (changed) await _persist(projectId);
  }

  // ── 보고서/알림 ──

  Future<void> addReport(String projectId, Report r) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.reports.add(r);
    await _persist(projectId);
  }

  Future<void> removeReport(String projectId, String reportId) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.reports.removeWhere((r) => r.id == reportId);
    await _persist(projectId);
  }

  Report? findReport(String projectId, String reportId) {
    final p = getProject(projectId);
    if (p == null) return null;
    final i = p.reports.indexWhere((r) => r.id == reportId);
    return i == -1 ? null : p.reports[i];
  }

  Future<void> sendAlert(String projectId, ProjectAlert a) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.alerts.add(a);
    await _persist(projectId);
  }

  /// 알림 전송 + 보고서 생성 이력을 최신순으로 합친 피드.
  List<CommItem> commsHistory(String projectId) {
    final p = getProject(projectId);
    if (p == null) return [];
    final items = <CommItem>[
      for (final a in p.alerts)
        CommItem(
          title: '${a.stageName} 알림',
          subtitle: '${a.target.label} · 전송 완료',
          at: a.sentAt,
        ),
      for (final r in p.reports)
        CommItem(
          title: '${r.title} 생성',
          subtitle: '${r.format} · 저장 완료',
          at: r.createdAt,
        ),
    ]..sort((x, y) => y.at.compareTo(x.at));
    return items;
  }
}

/// 알림/보고서 합산 이력 항목.
class CommItem {
  final String title;
  final String subtitle;
  final DateTime at;
  const CommItem({
    required this.title,
    required this.subtitle,
    required this.at,
  });
}

/// 최근 활동 피드 항목.
class ActivityItem {
  final String title;
  final DateTime at;
  const ActivityItem({required this.title, required this.at});
}
