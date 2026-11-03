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
      .map(
        (s) =>
            s.docs.map((d) => Project.fromJson(d.data())).toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );

  /// 새 프로젝트 생성. members=[ownerUid] 로 전체 문서 작성(읽기 불필요).
  Future<void> create(Project p, String ownerUid) async {
    final data =
        p.toJson()..addAll({
          'members': [ownerUid],
          'ownerUid': ownerUid,
        });
    await _col.doc(p.id).set(data);
  }

  /// 기존 프로젝트 수정. merge로 써서 members/ownerUid(=toJson에 없는 필드)는
  /// 그대로 보존된다. (사전 get 없음 → 새 문서 읽기 거부 문제 회피)
  Future<void> update(Project p) async {
    await _col.doc(p.id).set(p.toJson(), SetOptions(merge: true));
  }

  Future<Project?> get(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? Project.fromJson(d.data()!) : null;
  }

  Future<void> delete(String id) async => _col.doc(id).delete();

  Future<void> addMember(String projectId, String uid) async =>
      _col.doc(projectId).update({
        'members': FieldValue.arrayUnion([uid]),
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
