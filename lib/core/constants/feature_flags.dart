/// 기능 플래그 - 아직 준비되지 않은 기능을 조건부로 활성화
abstract class FeatureFlags {
  /// Inline UnityWidget 임베드.
  /// 김은서 export #3에 FlutterUnityIntegration 소스가 들어있고, pub-cache의
  /// flutter_unity_widget 2022.2.1과 중복돼서 unityLibrary 측 사본을 삭제하는
  /// 패치 적용 후 활성화. 자세한 내용은 docs/UNITY_INTEGRATION_KR.md 참조.
  static const bool unityViewerEnabled = true;
}
