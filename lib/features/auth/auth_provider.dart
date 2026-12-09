import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../models/app_user.dart';
import '../../models/user_role.dart';

/// Firebase 인증 + Firestore 프로필(users/{uid}).
/// 테스트는 MockFirebaseAuth / FakeFirebaseFirestore 주입.
class AuthProvider extends ChangeNotifier {
  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  AppUser? _user;

  AuthProvider({FirebaseAuth? auth, FirebaseFirestore? db})
    : _auth = auth ?? FirebaseAuth.instance,
      _db = db ?? FirebaseFirestore.instance;

  AppUser? get currentUser => _user;
  bool get isAuthenticated => _user != null;
  String? get uid => _user?.id;

  /// 앱 부팅 시 기존 세션 복원.
  Future<void> loadFromStorage() async {
    final u = _auth.currentUser;
    if (u != null) await _loadProfile(u.uid, u.email ?? '');
    notifyListeners();
  }

  Future<void> _loadProfile(String uid, String email) async {
    final doc = await _db.collection('users').doc(uid).get();
    _user =
        doc.exists
            ? AppUser.fromMap(uid, doc.data()!)
            : AppUser(
              id: uid,
              name: email.split('@').first,
              email: email,
              role: UserRole.contractor,
            );
  }

  Future<void> signUp({
    required String name,
    required String email,
    required String password,
    String? company,
    required UserRole role,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    final uid = cred.user!.uid;
    _user = AppUser(
      id: uid,
      name: name,
      email: email,
      company: company,
      role: role,
    );
    await _db.collection('users').doc(uid).set(_user!.toMap());
    notifyListeners();
  }

  /// 성공 시 null, 실패 시 사용자에게 보여줄 에러 메시지.
  Future<String?> logIn(String email, String password) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      await _loadProfile(cred.user!.uid, email);
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (e) {
      return switch (e.code) {
        'user-not-found' || 'invalid-credential' => '계정 또는 비밀번호가 올바르지 않습니다.',
        'wrong-password' => '비밀번호가 올바르지 않습니다.',
        'invalid-email' => '이메일 형식이 올바르지 않습니다.',
        _ => '로그인에 실패했습니다 (${e.code}).',
      };
    }
  }

  /// 역할 전환(개발/테스트용). 같은 계정의 프로필 역할만 변경.
  Future<void> switchRole(UserRole role) async {
    if (_user == null) return;
    _user = _user!.copyWith(role: role);
    await _db.collection('users').doc(_user!.id).update({'role': role.name});
    notifyListeners();
  }

  Future<void> signOut() async {
    await _auth.signOut();
    _user = null;
    notifyListeners();
  }
}
