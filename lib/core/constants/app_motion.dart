import 'package:flutter/animation.dart';

/// Gecko 모션 토큰.
/// 모든 화면이 같은 리듬으로 움직이도록 duration/curve를 한 곳에서 관리한다.
/// (은은하고 고급스러운 전환 — 짧고 부드러운 ease-out 기반)
abstract class GeckoMotion {
  // ── Duration ──
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration base = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
  static const Duration slower = Duration(milliseconds: 650);

  // ── Curve ──
  /// 기본 진입/이동 (부드럽게 감속)
  static const Curve standard = Curves.easeOutCubic;

  /// 강조 진입 (살짝 오버슈트 — 카드/버튼 등장)
  static const Curve emphasized = Curves.easeOutBack;

  /// 페이드 전용
  static const Curve fade = Curves.easeOut;

  /// 리스트 stagger 1칸 지연.
  static const Duration staggerStep = Duration(milliseconds: 60);
}
