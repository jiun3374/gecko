/// 네이티브 촬영 칠하기 모드.
/// scan = 인식된 바닥·벽을 파랗게(공간 인식 단계), coverage = 안 찍힌 곳 빨강·1장 노랑.
/// 설계: docs/superpowers/specs/2026-09-28-anchored-paint-design.md
enum PaintMode { off, scan, coverage }

/// 네이티브 'paint' 이벤트(약 2Hz): 칠하기 칸 수.
class PaintStats {
  /// 확인된 바닥·벽 칸 수(10cm)
  final int total;

  /// 각도가 다른 사진 2장 이상에 찍힌 칸 수
  final int done;
  final int segment;

  const PaintStats(this.total, this.done, this.segment);

  PaintStats withSegment(int value) => PaintStats(total, done, value);

  double get ratio => total == 0 ? 0 : done / total;

  factory PaintStats.fromMap(Map<dynamic, dynamic> m) => PaintStats(
        (m['total'] as num?)?.toInt() ?? 0,
        (m['done'] as num?)?.toInt() ?? 0,
        (m['segment'] as num?)?.toInt() ?? 0,
      );
}
