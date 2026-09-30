import '../../models/user_role.dart';

/// 역할별 권한 판정 단일 출처. 화면은 이 값으로 버튼/탭 노출을 분기한다.
/// (명세서 역할표 근거: 1.1/1.4 시공사 전용, 2.2 고객 주석 작성, 2.4 시공사 답변,
///  5.4 고객 예산/일정 읽기 전용, ⑯ 전체현황 시공사 전용)
extension RolePermissions on UserRole {
  bool get _contractor => this == UserRole.contractor;

  bool get canCreateProject => _contractor;
  bool get canEditProject => _contractor;
  bool get canUploadScan => _contractor;
  bool get canRunScan => _contractor;
  bool get canAnswerAnnotation => _contractor;
  bool get canEditBudgetSchedule => _contractor;
  bool get canSeeCompanyDashboard => _contractor;

  /// 주석 작성(질문)은 고객의 핵심 행동.
  bool get canAddAnnotation => this == UserRole.client;
}
