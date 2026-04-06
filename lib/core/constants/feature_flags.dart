/// 기능 플래그 - 아직 준비되지 않은 기능을 조건부로 활성화
abstract class FeatureFlags {
  /// Inline UnityWidget 임베드 (FlutterUnityIntegration 플러그인 export 필요).
  /// 현재 unityLibrary는 vanilla export라 inline 임베드 불가 → false.
  /// 검증은 home_screen 상단의 큐브 아이콘 → 별도 액티비티 풀스크린 실행으로 진행.
  static const bool unityViewerEnabled = false;
}
