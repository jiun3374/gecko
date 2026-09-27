// lib/services/ar_capture/ar_pose_event.dart

enum ArTracking { tracking, paused, stopped }

List<double> _doubles(dynamic v, List<double> fallback) =>
    v is List ? v.map((e) => (e as num).toDouble()).toList() : fallback;

/// 네이티브가 약 10Hz로 보내는 카메라 포즈 이벤트.
/// position/rotation은 ARCore 원본(OpenGL 규약, 미터, [x,y,z,w]).
class ArPoseEvent {
  final ArTracking tracking;
  final String failureReason;
  final List<double> position;
  final List<double> rotation;
  final double? lightIntensity;
  final int timestampNs;
  final int segment;

  /// ARCore가 지금 추적 중인 특징점 수. 적으면 무늬 없는 면(흰 벽·유리)을 보고 있다는 뜻.
  final int? featureCount;

  const ArPoseEvent({
    required this.tracking,
    this.failureReason = 'none',
    required this.position,
    required this.rotation,
    this.lightIntensity,
    required this.timestampNs,
    this.segment = 0,
    this.featureCount,
  });

  bool get isTracking => tracking == ArTracking.tracking;

  ArPoseEvent withSegment(int value) => ArPoseEvent(
        tracking: tracking,
        failureReason: failureReason,
        position: position,
        rotation: rotation,
        lightIntensity: lightIntensity,
        timestampNs: timestampNs,
        segment: value,
        featureCount: featureCount,
      );

  factory ArPoseEvent.fromMap(Map<dynamic, dynamic> m) => ArPoseEvent(
        tracking: ArTracking.values.firstWhere(
          (t) => t.name == m['tracking'],
          orElse: () => ArTracking.stopped,
        ),
        failureReason: (m['failureReason'] as String?) ?? 'none',
        position: _doubles(m['position'], const [0, 0, 0]),
        rotation: _doubles(m['rotation'], const [0, 0, 0, 1]),
        lightIntensity: (m['lightIntensity'] as num?)?.toDouble(),
        timestampNs: (m['timestampNs'] as num?)?.toInt() ?? 0,
        segment: (m['segment'] as num?)?.toInt() ?? 0,
        featureCount: (m['featureCount'] as num?)?.toInt(),
      );
}

/// `capture` 메서드 반환값.
class ArCaptureResult {
  final String path;
  final int width;
  final int height;
  final double fx;
  final double fy;
  final double cx;
  final double cy;
  final List<double> position;
  final List<double> rotation;
  final double sharpness;
  final int timestampNs;
  final int segment;

  const ArCaptureResult({
    required this.path,
    required this.width,
    required this.height,
    required this.fx,
    required this.fy,
    required this.cx,
    required this.cy,
    required this.position,
    required this.rotation,
    required this.sharpness,
    required this.timestampNs,
    required this.segment,
  });

  factory ArCaptureResult.fromMap(Map<dynamic, dynamic> m) => ArCaptureResult(
        path: m['path'] as String,
        width: (m['width'] as num).toInt(),
        height: (m['height'] as num).toInt(),
        fx: (m['fx'] as num).toDouble(),
        fy: (m['fy'] as num).toDouble(),
        cx: (m['cx'] as num).toDouble(),
        cy: (m['cy'] as num).toDouble(),
        position: _doubles(m['position'], const [0, 0, 0]),
        rotation: _doubles(m['rotation'], const [0, 0, 0, 1]),
        sharpness: (m['sharpness'] as num).toDouble(),
        timestampNs: (m['timestampNs'] as num).toInt(),
        segment: (m['segment'] as num?)?.toInt() ?? 0,
      );
}

class ArCaptureException implements Exception {
  final String code;
  final String? message;
  const ArCaptureException(this.code, [this.message]);
  @override
  String toString() => 'ArCaptureException($code, $message)';
}
