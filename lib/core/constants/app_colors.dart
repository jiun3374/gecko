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
  /// 카드 위에 한 단계 더 떠 보이는 표면 (서브 카드/칩 배경)
  static const Color surfaceElevated = Color(0xFFFFFCFA);
  static const Color textPrimary = Color(0xFF2A2320);
  static const Color textSecondary = Color(0xFF8A7E78);
  static const Color divider = Color(0xFFECE3DE);

  /// 라이트 모드 소프트 섀도우 색 — 검정 대신 따뜻한 토프/로즈 틴트.
  /// 프리미엄 미니멀의 핵심: 그림자가 brand-tinted라 부드럽고 고급스럽다.
  static const Color shadowTint = Color(0xFF8A5A52);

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

  // ── Light Mode 배경 (프리미엄 미니멀) ──
  /// 라이트 화면 전역 배경 — 웜 화이트의 아주 미묘한 수직 그라데이션.
  static const LinearGradient lightBackdrop = LinearGradient(
    colors: [
      Color(0xFFFDFBFA),
      Color(0xFFFAF7F5),
      Color(0xFFF6F0EC),
    ],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0.0, 0.45, 1.0],
  );

  /// 라이트 배경 코너 글로우 (로즈골드 → 투명)
  static const RadialGradient lightGlowRose = RadialGradient(
    colors: [
      Color(0x1FB76E79),
      Color(0x00B76E79),
    ],
    radius: 0.85,
  );

  /// 라이트 배경 반대 코너 글로우 (골드 → 투명)
  static const RadialGradient lightGlowGold = RadialGradient(
    colors: [
      Color(0x1AC9A227),
      Color(0x00C9A227),
    ],
    radius: 0.8,
  );

  /// 스플래시/온보딩용 깊은 브랜드 그라데이션 (네이비 → 로즈골드 살짝).
  static const LinearGradient brandHero = LinearGradient(
    colors: [
      Color(0xFF12283F),
      Color(0xFF1B3A5B),
      Color(0xFF3A4F66),
    ],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.55, 1.0],
  );

  // ── 소프트 섀도우 (라이트 카드/팝업/FAB 공용) ──
  /// 카드 기본 그림자 — 은은하게 떠 보이는 2겹 섀도우.
  static List<BoxShadow> get softShadow => [
        BoxShadow(
          color: shadowTint.withValues(alpha: 0.06),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
        BoxShadow(
          color: shadowTint.withValues(alpha: 0.08),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ];

  /// 더 강한 그림자 — 팝업/FAB/눌림 강조.
  static List<BoxShadow> get softShadowStrong => [
        BoxShadow(
          color: shadowTint.withValues(alpha: 0.10),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: shadowTint.withValues(alpha: 0.14),
          blurRadius: 40,
          offset: const Offset(0, 18),
        ),
      ];
}
