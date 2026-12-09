// lib/services/ar_capture/ar_capture_channel.dart
import 'package:flutter/services.dart';

import '../../core/constants/app_colors.dart';
import 'ar_pose_event.dart';
import 'coverage_event.dart';
import 'paint_event.dart';
import 'room_model.dart';

enum ArAvailability { supported, needsInstall, unsupported, checking }

/// 네이티브 AR 촬영 계약. Android(ARCore)·iOS(ARKit) 공통.
/// 테스트에서는 가짜 구현을 주입한다.
abstract class ArCaptureApi {
  Future<ArAvailability> checkAvailability();

  /// 설치가 끝나 바로 쓸 수 있으면 true. 설치 화면으로 넘어갔으면 false.
  Future<bool> requestInstall();

  /// 연속 [burst]개 프레임 중 가장 선명한 것을 [path]에 JPEG로 저장.
  /// 실패 시 [ArCaptureException].
  Future<ArCaptureResult> capture(String path, {int burst = 3});

  Stream<ArPoseEvent> get poseEvents;

  /// 세션 시작 실패 등 치명적 오류 메시지.
  Stream<String> get sessionErrors;

  /// 촬영 커버리지 샘플(약 5Hz) — 화면 격자 칸의 월드 좌표·깊이.
  Stream<CoverageFrame> get coverageEvents;

  /// 공간 인식 평면(약 2Hz) — 바닥·벽·천장.
  Stream<ArPlaneSet> get planeEvents;

  /// 카메라 화면에 벽·바닥 칠하기를 켜고 끈다(네이티브가 매 프레임 그린다).
  Future<void> setPaint(PaintMode mode);

  /// 칠하기 칸 수(약 2Hz) — 채움 % 표시용.
  Stream<PaintStats> get paintEvents;

  /// 화면 비율 좌표(0~1)가 가리키는 3D 지점(모서리 찍기). 못 찾으면 null.
  Future<ArHit?> hitTest(double x, double y);

  /// 사용자가 찍은 모서리로 만든 벽(월드 XZ 선분)과 방 방향을 칠하기에 알린다. 비우면 자동.
  Future<void> setRoom(double angle, List<List<double>> walls);
}

/// hitTest 결과. kind: 'floor' | 'wall' | 'depth'
class ArHit {
  final List<double> position;
  final String kind;
  const ArHit(this.position, this.kind);
}

class MethodChannelArCaptureApi implements ArCaptureApi {
  static const _method = MethodChannel('gecko/ar_capture');
  static const _events = EventChannel('gecko/ar_capture/events');

  Stream<dynamic>? _raw;
  Stream<dynamic> get _rawEvents => _raw ??= _events.receiveBroadcastStream();

  @override
  Future<ArAvailability> checkAvailability() async {
    try {
      final s = await _method.invokeMethod<String>('checkAvailability');
      switch (s) {
        case 'supported':
          return ArAvailability.supported;
        case 'needsInstall':
          return ArAvailability.needsInstall;
        case 'checking':
          return ArAvailability.checking;
        default:
          return ArAvailability.unsupported;
      }
    } on MissingPluginException {
      // iOS 등 아직 구현 안 된 플랫폼
      return ArAvailability.unsupported;
    }
  }

  @override
  Future<bool> requestInstall() async {
    final s = await _method.invokeMethod<String>('requestInstall');
    return s == 'installed';
  }

  @override
  Future<ArCaptureResult> capture(String path, {int burst = 3}) async {
    try {
      final m = await _method.invokeMapMethod<String, dynamic>('capture', {
        'path': path,
        'burst': burst,
      });
      if (m == null) throw const ArCaptureException('NO_IMAGE');
      return ArCaptureResult.fromMap(m);
    } on PlatformException catch (e) {
      throw ArCaptureException(e.code, e.message);
    }
  }

  @override
  Stream<ArPoseEvent> get poseEvents => _rawEvents
      .where((e) => e is Map && e['type'] == 'pose')
      .map((e) => ArPoseEvent.fromMap(e as Map));

  @override
  Stream<ArPlaneSet> get planeEvents => _rawEvents
      .where((e) => e is Map && e['type'] == 'planes')
      .map((e) => ArPlaneSet.fromMap(e as Map));

  @override
  Future<void> setPaint(PaintMode mode) async {
    try {
      await _method.invokeMethod<void>('setPaint', {
        'mode': mode.name,
        // 안 찍힘, 1장, 인식 중 (ARGB)
        'colors': [
          GeckoColors.error.withValues(alpha: 0.4).toARGB32(),
          GeckoColors.warning.withValues(alpha: 0.35).toARGB32(),
          GeckoColors.secondary.withValues(alpha: 0.28).toARGB32(),
        ],
      });
    } on MissingPluginException {
      // 칠하기가 없는 플랫폼 — 무시
    }
  }

  @override
  Future<ArHit?> hitTest(double x, double y) async {
    try {
      final m = await _method.invokeMapMethod<String, dynamic>('hitTest', {'x': x, 'y': y});
      if (m == null) return null;
      final pos = (m['position'] as List).map((e) => (e as num).toDouble()).toList();
      return ArHit(pos, (m['kind'] as String?) ?? 'depth');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> setRoom(double angle, List<List<double>> walls) async {
    try {
      await _method.invokeMethod<void>('setRoom', {'angle': angle, 'walls': walls});
    } on MissingPluginException {
      // 무시
    }
  }

  @override
  Stream<PaintStats> get paintEvents => _rawEvents
      .where((e) => e is Map && e['type'] == 'paint')
      .map((e) => PaintStats.fromMap(e as Map));

  @override
  Stream<CoverageFrame> get coverageEvents => _rawEvents
      .where((e) => e is Map && e['type'] == 'coverage')
      .map((e) => CoverageFrame.fromMap(e as Map));

  @override
  Stream<String> get sessionErrors => _rawEvents
      .where((e) => e is Map && e['type'] == 'error')
      .map(
        (e) => ((e as Map)['message'] ?? e['code'] ?? '알 수 없는 오류').toString(),
      );
}
