import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/project.dart';

/// Firestore 기반 프로젝트 저장소. 프로젝트 1개 = 문서 1개
/// (`Project.toJson()` + `members:[uid]` + `ownerUid`).
/// 멤버(시공사+고객)만 읽기/쓰기 → 보안 규칙으로 강제.
class ProjectRepository {
  final FirebaseFirestore _db;
  ProjectRepository({FirebaseFirestore? db})
      : _db = db ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('projects');

  /// 내가 멤버인 프로젝트 실시간 스트림(최신순).
  Stream<List<Project>> streamForMember(String uid) => _col
      .where('members', arrayContains: uid)
      .snapshots()
      .map((s) => s.docs.map((d) => Project.fromJson(d.data())).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  /// 프로젝트 문서 upsert. members/ownerUid는 기존 값 보존(없으면 selfUid).
  Future<void> upsert(Project p, {required String selfUid}) async {
    final ref = _col.doc(p.id);
    final snap = await ref.get();
    final existing = snap.data();
    final members = existing != null && existing['members'] != null
        ? (existing['members'] as List).cast<String>()
        : <String>[selfUid];
    final ownerUid =
        existing != null ? (existing['ownerUid'] as String? ?? selfUid) : selfUid;
    final data = p.toJson()
      ..addAll({'members': members, 'ownerUid': ownerUid});
    await ref.set(data);
  }

  Future<Project?> get(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? Project.fromJson(d.data()!) : null;
  }

  Future<void> delete(String id) async => _col.doc(id).delete();

  Future<void> addMember(String projectId, String uid) async =>
      _col.doc(projectId).update({
        'members': FieldValue.arrayUnion([uid])
      });

  // ── 초대코드 (시공사↔고객 연결) ──

  CollectionReference<Map<String, dynamic>> get _invites =>
      _db.collection('invites');

  /// 6자리 초대코드 생성 → invites/{code} = {projectId, used:false}.
  Future<String> createInvite(String projectId, String code) async {
    await _invites.doc(code).set({
      'projectId': projectId,
      'used': false,
      'createdAt': DateTime.now().toIso8601String(),
    });
    return code;
  }

  /// 코드 사용 → 프로젝트 members에 uid 추가. 성공 시 projectId, 실패 시 null.
  Future<String?> redeemInvite(String code, String uid) async {
    final doc = await _invites.doc(code).get();
    if (!doc.exists) return null;
    final data = doc.data()!;
    final projectId = data['projectId'] as String?;
    if (projectId == null) return null;
    await addMember(projectId, uid);
    await _invites.doc(code).update({'used': true});
    return projectId;
  }
}
