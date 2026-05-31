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
}
