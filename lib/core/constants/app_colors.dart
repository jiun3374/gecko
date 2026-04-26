import 'package:flutter/material.dart';

/// Gecko 앱 컬러 팔레트
/// 모든 색상은 이 파일에서 관리합니다.
abstract class GeckoColors {
  // ── Primary (틸 그린) ──
  static const Color primary = Color(0xFF00BFA5);
  static const Color primaryLight = Color(0xFF5DF2D6);
  static const Color primaryDark = Color(0xFF008E76);

  // ── Secondary (딥 오렌지 포인트) ──
  static const Color secondary = Color(0xFFFF6D00);
  static const Color secondaryLight = Color(0xFFFF9E40);

  // ── Light Mode ──
  static const Color background = Color(0xFFF5F7FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceVariant = Color(0xFFEEF1F6);
  static const Color textPrimary = Color(0xFF1A1A2E);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color divider = Color(0xFFE5E7EB);

  // ── Dark Mode ──
  static const Color darkBackground = Color(0xFF0F0F23);
  static const Color darkSurface = Color(0xFF1A1A2E);
  static const Color darkSurfaceVariant = Color(0xFF252540);
  static const Color darkTextPrimary = Color(0xFFE5E7EB);
  static const Color darkTextSecondary = Color(0xFF9CA3AF);
  static const Color darkDivider = Color(0xFF374151);

  // ── Status ──
  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
  static const Color info = Color(0xFF3B82F6);

  // ── Glass / Liquid (다크 글래스모피즘) ──
  /// 글래스 카드 표면 (반투명 화이트 오버레이)
  static Color glassFill = Colors.white.withValues(alpha: 0.06);
  static Color glassFillStrong = Colors.white.withValues(alpha: 0.10);
  static Color glassBorder = Colors.white.withValues(alpha: 0.12);
  static Color glassBorderStrong = Colors.white.withValues(alpha: 0.20);

  /// 글래스 위 텍스트
  static const Color glassText = Color(0xFFE8ECF4);
  static const Color glassTextMuted = Color(0xFF9AA3B5);

  // ── Gradients ──
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, primaryLight],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient darkGradient = LinearGradient(
    colors: [Color(0xFF1A1A2E), Color(0xFF16213E)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  /// 앱 전역 배경 (딥 네이비 → 블랙)
  static const LinearGradient appBackdrop = LinearGradient(
    colors: [
      Color(0xFF0A0E1A),
      Color(0xFF0F0F23),
      Color(0xFF0A0E1A),
    ],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.5, 1.0],
  );

  /// 화면 한 쪽 코너에 깔리는 컬러 글로우 (틸 → 투명)
  static const RadialGradient tealGlow = RadialGradient(
    colors: [
      Color(0x4000BFA5),
      Color(0x0000BFA5),
    ],
    radius: 0.8,
  );

  /// 반대쪽 글로우 (오렌지 → 투명)
  static const RadialGradient orangeGlow = RadialGradient(
    colors: [
      Color(0x33FF6D00),
      Color(0x00FF6D00),
    ],
    radius: 0.7,
  );
}
