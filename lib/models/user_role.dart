/// 앱 사용자 역할. MVP는 시공사/고객 2종 (관리자/직원 구분은 2차).
enum UserRole { contractor, client }

extension UserRoleLabel on UserRole {
  String get label => switch (this) {
        UserRole.contractor => '시공사',
        UserRole.client => '고객',
      };
}

/// 저장된 name 문자열 → UserRole. 없거나 불명이면 contractor.
UserRole userRoleFromName(String? name) => UserRole.values.firstWhere(
      (r) => r.name == name,
      orElse: () => UserRole.contractor,
    );
