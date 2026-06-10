import 'package:flutter/material.dart';

/// Gecko 앱 컬러 팔레트
/// 모든 색상은 이 파일에서 관리합니다.
abstract class GeckoColors {
  // ── Primary (딥 네이비 — 브랜드 메인) ──
  static const Color primary = Color(0xFF1B3A5B);
  static const Color primaryLight = Color(0xFF2E5E8F);
  static const Color primaryDark = Color(0xFF122A43);

  // ── Secondary (블루 포인트 — 다크 모드 CTA/강조) ──
  static const Color secondary = Color(0xFF2E7CF6);
  static const Color secondaryLight = Color(0xFF5B9BFF);

  // ── Light Accent (화이트 + 로즈골드 + 골드) ──
  /// 라이트 모드 메인 강조 (로즈골드)
  static const Color roseGold = Color(0xFFB76E79);
  static const Color roseGoldLight = Color(0xFFD9A7AE);
  static const Color roseGoldDark = Color(0xFF965561);
  /// 라이트 모드 포인트 (골드)
  static const Color gold = Color(0xFFC9A227);
  static const Color goldLight = Color(0xFFE2C873);

  // ── Light Mode (웜 화이트 베이스) ──
  static const Color background = Color(0xFFFAF7F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceVariant = Color(0xFFF3ECE8);
  static const Color textPrimary = Color(0xFF2A2320);
  static const Color textSecondary = Color(0xFF8A7E78);
  static const Color divider = Color(0xFFECE3DE);

  // ── Dark Mode (딥 네이비 베이스) ──
  static const Color darkBackground = Color(0xFF0D1320);
  static const Color darkSurface = Color(0xFF141C2B);
  static const Color darkSurfaceVariant = Color(0xFF1E2839);
  static const Color darkTextPrimary = Color(0xFFE6EAF0);
  static const Color darkTextSecondary = Color(0xFF93A0B2);
  static const Color darkDivider = Color(0xFF2A3547);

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
    colors: [primary, secondary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient darkGradient = LinearGradient(
    colors: [Color(0xFF141C2B), Color(0xFF0D1320)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  /// 앱 전역 배경 (딥 네이비)
  static const LinearGradient appBackdrop = LinearGradient(
    colors: [
      Color(0xFF0A1020),
      Color(0xFF0D1320),
      Color(0xFF0A1020),
    ],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.5, 1.0],
  );

  /// 화면 한 쪽 코너에 깔리는 컬러 글로우 (블루 → 투명)
  /// (레거시 이름 tealGlow 유지 — 다른 파일 참조 보존. 값은 브랜드 블루)
  static const RadialGradient tealGlow = RadialGradient(
    colors: [
      Color(0x402E7CF6),
      Color(0x002E7CF6),
    ],
    radius: 0.8,
  );

  /// 반대쪽 글로우 (네이비 → 투명)
  /// (레거시 이름 orangeGlow 유지 — 값은 브랜드 네이비)
  static const RadialGradient orangeGlow = RadialGradient(
    colors: [
      Color(0x332E5E8F),
      Color(0x002E5E8F),
    ],
    radius: 0.7,
  );
}
