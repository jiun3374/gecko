/// 기능 플래그 - 아직 준비되지 않은 기능을 조건부로 활성화
abstract class FeatureFlags {
  /// 새 서버 업로드 계약(/scans, 배치 업로드·이어 올리기) 사용 여부.
  /// 서버 주소가 그대로(api.9ecko.com)라 URL로 구분할 수 없어 플래그로 전환한다.
  /// 서버팀이 새 API를 올리는 날 true로 바꿔 배포하고, 이후 옛 /jobs 경로를 지운다.
  /// 계약: docs/superpowers/specs/2026-09-27-ar-photo-capture-design.md §4.3
  /// ⚠️ 켜기 전 선행조건: 영상 업로드도 새 계약으로 옮기거나, 상태 조회가
  /// 업로드한 계약(/jobs 또는 /scans)을 따르도록 고칠 것. 지금은 켜면 영상의
  /// 상태 조회가 /scans/{jobId}/status로 가서 실패한다. (2026-09-27 리뷰)
  static const bool scanApiV2 = false;
}
