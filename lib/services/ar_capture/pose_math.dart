// lib/services/ar_capture/pose_math.dart
import 'dart:math' as math;

/// 두 3D 점 사이 거리(미터).
double distance3(List<double> a, List<double> b) {
  final dx = a[0] - b[0];
  final dy = a[1] - b[1];
  final dz = a[2] - b[2];
  return math.sqrt(dx * dx + dy * dy + dz * dz);
}

/// 두 쿼터니언([x,y,z,w]) 사이 회전 각도(도, 0~180).
double quatAngleDeg(List<double> a, List<double> b) {
  final na = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2] + a[3] * a[3]);
  final nb = math.sqrt(b[0] * b[0] + b[1] * b[1] + b[2] * b[2] + b[3] * b[3]);
  if (na == 0 || nb == 0) return 0;
  final dot =
      ((a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]) / (na * nb))
          .abs()
          .clamp(0.0, 1.0);
  return 2 * math.acos(dot) * 180 / math.pi;
}

/// 쿼터니언([x,y,z,w]) → 3x3 회전행렬(행 우선).
List<List<double>> quatToMatrix(List<double> q) {
  final x = q[0], y = q[1], z = q[2], w = q[3];
  return [
    [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
    [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
    [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
  ];
}

/// OpenGL 카메라(+Y 위, -Z 전방) camera-to-world 회전을
/// OpenCV/COLMAP 카메라(+Y 아래, +Z 전방) 기준으로 바꾼다.
/// R_cv = R_gl · diag(1, -1, -1) → 2, 3열 부호 반전.
List<List<double>> glToCvRotation(List<List<double>> r) => [
      for (final row in r) [row[0], -row[1], -row[2]],
    ];

/// 카메라가 바라보는 방향의 XZ 평면 성분([x, z]). 미니맵 방향 표시용.
List<double> forwardXZ(List<double> q) {
  final m = quatToMatrix(q);
  // GL 카메라 전방은 -Z → 월드 전방 = -(3열)
  final fx = -m[0][2];
  final fz = -m[2][2];
  final n = math.sqrt(fx * fx + fz * fz);
  if (n < 1e-9) return [0, -1];
  return [fx / n, fz / n];
}
