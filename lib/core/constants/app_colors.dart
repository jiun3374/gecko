import 'package:flutter/material.dart';

/// Gecko 앱 컬러 팔레트 — 와이어프레임 채용(전문적 B2B, 플랫).
/// 라이트: 뉴트럴 그레이 배경 + 화이트 카드(얇은 보더) + 다크 차콜 액션 + 블루 포인트.
/// (심볼명은 유지하되 값을 전문적 팔레트로 재정의 — 다른 파일 참조 보존)
abstract class GeckoColors {
  // ── Primary (다크 차콜 — 주요 액션/강조) ──
  static const Color primary = Color(0xFF2E2C2A);
  static const Color primaryLight = Color(0xFF4A4744);
  static const Color primaryDark = Color(0xFF1A1918);

  // ── Secondary (블루 포인트 — 선택/링크/정보) ──
  static const Color secondary = Color(0xFF3B5BFF);
  static const Color secondaryLight = Color(0xFF6E86FF);

  // ── 레거시 액센트(로즈/골드) → 전문 팔레트로 재매핑 ──
  /// (구 roseGold) 이제 다크 차콜 — 모든 액센트가 뉴트럴해진다.
  static const Color roseGold = Color(0xFF2E2C2A);
  static const Color roseGoldLight = Color(0xFF4A4744);
  static const Color roseGoldDark = Color(0xFF1A1918);
  /// (구 gold) 이제 블루 포인트.
  static const Color gold = Color(0xFF3B5BFF);
  static const Color goldLight = Color(0xFF6E86FF);

  // ── Light Mode (뉴트럴 그레이 베이스) ──
  static const Color background = Color(0xFFF5F5F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceVariant = Color(0xFFF2F2F2);
  static const Color surfaceElevated = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF222222);
  static const Color textSecondary = Color(0xFF888888);
  static const Color divider = Color(0xFFE8E8E8);
  /// 카드/입력 보더 (얇은 회색선)
  static const Color border = Color(0xFFE2E2E2);

  /// 라이트 그림자(거의 없음 — 카드는 보더로 구분). 매우 옅은 뉴트럴.
  static const Color shadowTint = Color(0xFF000000);

  // ── Dark Mode (딥 네이비 베이스 — 보조 테마) ──
  static const Color darkBackground = Color(0xFF0D1320);
  static const Color darkSurface = Color(0xFF141C2B);
  static const Color darkSurfaceVariant = Color(0xFF1E2839);
  static const Color darkTextPrimary = Color(0xFFE6EAF0);
  static const Color darkTextSecondary = Color(0xFF93A0B2);
  static const Color darkDivider = Color(0xFF2A3547);

  // ── Status (전문적 톤) ──
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFD97706);
  static const Color error = Color(0xFFDC2626);
  static const Color info = Color(0xFF3B5BFF);

  // ── Glass / Liquid (다크 모드 전용) ──
  static Color glassFill = Colors.white.withValues(alpha: 0.06);
  static Color glassFillStrong = Colors.white.withValues(alpha: 0.10);
  static Color glassBorder = Colors.white.withValues(alpha: 0.12);
  static Color glassBorderStrong = Colors.white.withValues(alpha: 0.20);
  static const Color glassText = Color(0xFFE8ECF4);
  static const Color glassTextMuted = Color(0xFF9AA3B5);

  // ── 그림자: 카드는 보더 위주, 그림자는 거의 없음(전문적 플랫) ──
  static List<BoxShadow> get softShadow => const [
        BoxShadow(
          color: Color(0x0A000000),
          blurRadius: 2,
          offset: Offset(0, 1),
        ),
      ];
  static List<BoxShadow> get softShadowStrong => const [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ];

  // ── Gradients (플랫 지향 — 그라데이션 최소화) ──
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, primaryDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient darkGradient = LinearGradient(
    colors: [Color(0xFF141C2B), Color(0xFF0D1320)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  /// 앱 전역 배경(다크).
  static const LinearGradient appBackdrop = LinearGradient(
    colors: [Color(0xFF0A1020), Color(0xFF0D1320), Color(0xFF0A1020)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.5, 1.0],
  );

  // 다크 글로우(다크 모드용, 은은)
  static const RadialGradient tealGlow = RadialGradient(
    colors: [Color(0x402E7CF6), Color(0x002E7CF6)],
    radius: 0.8,
  );
  static const RadialGradient orangeGlow = RadialGradient(
    colors: [Color(0x332E5E8F), Color(0x002E5E8F)],
    radius: 0.7,
  );

  // ── Light Mode 배경(플랫) ──
  /// 라이트 화면 전역 배경 — 평평한 뉴트럴 그레이.
  static const LinearGradient lightBackdrop = LinearGradient(
    colors: [Color(0xFFF6F6F6), Color(0xFFF3F3F3)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  /// 라이트 코너 글로우 — 비활성(투명). 플랫 디자인.
  static const RadialGradient lightGlowRose = RadialGradient(
    colors: [Color(0x00000000), Color(0x00000000)],
    radius: 0.85,
  );
  static const RadialGradient lightGlowGold = RadialGradient(
    colors: [Color(0x00000000), Color(0x00000000)],
    radius: 0.8,
  );

  /// 히어로/스플래시용 — 차분한 다크 차콜(플랫).
  static const LinearGradient brandHero = LinearGradient(
    colors: [Color(0xFF2E2C2A), Color(0xFF1A1918)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
