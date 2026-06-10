import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import 'package:uuid/uuid.dart';

import '../../models/project.dart';
import '../../models/project_status.dart';
import '../../models/record_phase.dart';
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
  final Uuid _uuid = const Uuid();

  List<Project> _projects = [];
  bool _isLoading = false;

  List<Project> get projects => _projects;
  bool get isLoading => _isLoading;

  Future<void> loadProjects() async {
    _isLoading = true;
    notifyListeners();
    try {
      _projects = await _storage.loadProjects();
      _projects.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (e) {
      debugPrint('현장 로드 실패: $e');
      _projects = [];
    }
    _isLoading = false;
    notifyListeners();
  }

  Project? getProject(String projectId) {
    final idx = _projects.indexWhere((p) => p.id == projectId);
    return idx == -1 ? null : _projects[idx];
  }

  Future<void> _persist() async {
    await _storage.saveProjects(_projects);
    notifyListeners();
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
    _projects.insert(0, project);
    await _persist();
    return project.id;
  }

  Future<void> updateProjectStatus(
      String projectId, ProjectStatus status) async {
    final project = getProject(projectId);
    if (project == null) return;
    project.status = status;
    await _persist();
  }

  /// 대표 썸네일이 비어 있을 때만 설정 (첫 사진 기록 등).
  Future<void> setThumbnailIfEmpty(String projectId, String path) async {
    final project = getProject(projectId);
    if (project == null) return;
    if (project.thumbnailPath != null &&
        project.thumbnailPath!.isNotEmpty) {
      return;
    }
    project.thumbnailPath = path;
    await _persist();
  }

  Future<void> deleteProject(String projectId) async {
    _projects.removeWhere((p) => p.id == projectId);
    await _persist();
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
    await _persist();
    return stage.id;
  }

  Future<void> renameStage(
      String projectId, String stageId, String name) async {
    final stage = _findStage(projectId, stageId);
    if (stage == null) return;
    stage.name = name;
    await _persist();
  }

  Future<void> setStageCompleted(
      String projectId, String stageId, bool completed) async {
    final stage = _findStage(projectId, stageId);
    if (stage == null) return;
    stage.completedAt = completed ? DateTime.now() : null;
    await _persist();
  }

  Future<void> deleteStage(String projectId, String stageId) async {
    final project = getProject(projectId);
    if (project == null) return;
    project.stages.removeWhere((s) => s.id == stageId);
    await _persist();
  }

  // ── 기록(SiteRecord) ──

  Future<void> addRecord(
      String projectId, String stageId, SiteRecord record) async {
    final stage = _findStage(projectId, stageId);
    if (stage == null) return;
    stage.records.add(record);
    await _persist();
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
    await _persist();
  }

  /// 현장 태그가 달린 스캔 1건을 그 공정의 3D 기록으로 등록.
  /// 이미 같은 id의 기록이 있으면 무시(중복 방지). 등록되면 true.
  Future<bool> importScan(ScanSession session) async {
    if (!session.isProjectScan) return false;
    final project = getProject(session.projectId!);
    if (project == null) return false;
    // 이미 등록된 기록인지 (id == session.id)
    final already =
        project.allRecords.any((r) => r.id == session.id);
    if (already) return false;
    final stage = _findStage(session.projectId!, session.stageId!);
    if (stage == null) return false;

    final phase = RecordPhase.values.firstWhere(
      (p) => p.name == session.recordPhase,
      orElse: () => RecordPhase.during,
    );
    stage.records.add(
      SiteRecord.fromScanSession(session, phase: phase),
    );
    await _persist();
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
        await _persist();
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
        await _persist();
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
}
