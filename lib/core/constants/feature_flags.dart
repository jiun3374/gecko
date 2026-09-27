/// 기능 플래그 - 아직 준비되지 않은 기능을 조건부로 활성화
abstract class FeatureFlags {
  /// Inline UnityWidget 임베드.
  ///
  /// 활성화 조건: unityLibrary export에 `com/xraph/plugin/flutter_unity_widget/`
  /// 폴더(특히 OverrideUnityActivity.kt)가 들어있어야 함. 김은서가
  /// `Flutter → Export Android (Plugin)` 메뉴로 export해야 자동 포함됨.
  /// 일반 `Build → Export Project`로는 이 폴더가 없어서 false 유지.
  ///
  /// false면 viewer screen은 placeholder만 보이고, Unity 진입은 home_screen.dart
  /// 의 큐브 아이콘 → MainActivity의 launchUnity MethodChannel → standalone
  /// UnityPlayerActivity 풀스크린(`:Unity` 별도 프로세스) 방식만 동작.
  ///
  /// 자세한 내용은 docs/UNITY_INTEGRATION_KR.md §1 참조.
  static const bool unityViewerEnabled = false;

  /// 새 서버 업로드 계약(/scans, 배치 업로드·이어 올리기) 사용 여부.
  /// 서버 주소가 그대로(api.9ecko.com)라 URL로 구분할 수 없어 플래그로 전환한다.
  /// 서버팀이 새 API를 올리는 날 true로 바꿔 배포하고, 이후 옛 /jobs 경로를 지운다.
  /// 계약: docs/superpowers/specs/2026-09-27-ar-photo-capture-design.md §4.3
  /// ⚠️ 켜기 전 선행조건: 영상 업로드도 새 계약으로 옮기거나, 상태 조회가
  /// 업로드한 계약(/jobs 또는 /scans)을 따르도록 고칠 것. 지금은 켜면 영상의
  /// 상태 조회가 /scans/{jobId}/status로 가서 실패한다. (2026-09-27 리뷰)
  static const bool scanApiV2 = false;
}
