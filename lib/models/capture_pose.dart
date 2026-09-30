// lib/models/capture_pose.dart

/// 사진 1장을 찍은 순간의 카메라 포즈 + intrinsics.
/// position/rotation은 ARCore 원본(OpenGL 규약, 미터, 쿼터니언 [x,y,z,w]).
/// OpenCV 변환은 poses.json을 만들 때 한 번만 한다.
class CapturePose {
  final List<double> position;
  final List<double> rotation;
  final int width;
  final int height;
  final double fx;
  final double fy;
  final double cx;
  final double cy;
  final int segment;
  final int timestampNs;

  const CapturePose({
    required this.position,
    required this.rotation,
    required this.width,
    required this.height,
    required this.fx,
    required this.fy,
    required this.cx,
    required this.cy,
    required this.segment,
    required this.timestampNs,
  });

  Map<String, dynamic> toJson() => {
        'position': position,
        'rotation': rotation,
        'width': width,
        'height': height,
        'fx': fx,
        'fy': fy,
        'cx': cx,
        'cy': cy,
        'segment': segment,
        'timestampNs': timestampNs,
      };

  factory CapturePose.fromJson(Map<String, dynamic> json) => CapturePose(
        position: _doubles(json['position']),
        rotation: _doubles(json['rotation']),
        width: (json['width'] as num).toInt(),
        height: (json['height'] as num).toInt(),
        fx: (json['fx'] as num).toDouble(),
        fy: (json['fy'] as num).toDouble(),
        cx: (json['cx'] as num).toDouble(),
        cy: (json['cy'] as num).toDouble(),
        segment: (json['segment'] as num?)?.toInt() ?? 0,
        timestampNs: (json['timestampNs'] as num?)?.toInt() ?? 0,
      );

  static List<double> _doubles(dynamic v) =>
      (v as List).map((e) => (e as num).toDouble()).toList();
}
