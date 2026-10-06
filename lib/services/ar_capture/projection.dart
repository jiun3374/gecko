import 'dart:typed_data';
import 'dart:ui';

/// 3D 월드 점을 화면 픽셀로 투영한다.
/// [viewProj]: 네이티브가 보낸 projection × view (열 우선 16개).
/// 카메라 뒤(w ≤ 0)면 null. 화면 밖이어도 좌표는 돌려준다(가장자리 화살표용).
Offset? projectToScreen(List<double> p, Float32List viewProj, Size size) {
  final m = viewProj;
  final x = p[0], y = p[1], z = p[2];
  final cx = m[0] * x + m[4] * y + m[8] * z + m[12];
  final cy = m[1] * x + m[5] * y + m[9] * z + m[13];
  final cw = m[3] * x + m[7] * y + m[11] * z + m[15];
  if (cw <= 1e-6) return null;
  final nx = cx / cw;
  final ny = cy / cw;
  return Offset((nx + 1) / 2 * size.width, (1 - ny) / 2 * size.height);
}
