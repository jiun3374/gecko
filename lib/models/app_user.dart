import 'user_role.dart';

/// 현재 로그인한 사용자(로컬/목업). 실인증은 2차.
class AppUser {
  final String id;
  String name;
  String email;
  String? company; // 시공사일 때 회사명
  UserRole role;

  AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.company,
    required this.role,
  });

  AppUser copyWith(
          {String? name, String? email, String? company, UserRole? role}) =>
      AppUser(
        id: id,
        name: name ?? this.name,
        email: email ?? this.email,
        company: company ?? this.company,
        role: role ?? this.role,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'company': company,
        'role': role.name,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] as String,
        name: json['name'] as String,
        email: json['email'] as String,
        company: json['company'] as String?,
        role: userRoleFromName(json['role'] as String?),
      );

  // ── Firestore (users/{uid}) ──
  Map<String, dynamic> toMap() => {
        'name': name,
        'email': email,
        'company': company,
        'role': role.name,
      };

  factory AppUser.fromMap(String uid, Map<String, dynamic> m) => AppUser(
        id: uid,
        name: m['name'] as String? ?? '',
        email: m['email'] as String? ?? '',
        company: m['company'] as String?,
        role: userRoleFromName(m['role'] as String?),
      );
}
