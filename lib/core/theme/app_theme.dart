import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_dimensions.dart';

/// Gecko 앱 테마 정의
class GeckoTheme {
  GeckoTheme._();

  // ── Light Theme ──
  static ThemeData get light => ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: const ColorScheme.light(
          primary: GeckoColors.roseGold,
          onPrimary: Colors.white,
          secondary: GeckoColors.gold,
          onSecondary: Colors.white,
          surface: GeckoColors.surface,
          onSurface: GeckoColors.textPrimary,
          error: GeckoColors.error,
          onError: Colors.white,
        ),
        scaffoldBackgroundColor: GeckoColors.background,
        appBarTheme: const AppBarTheme(
          backgroundColor: GeckoColors.surface,
          foregroundColor: GeckoColors.textPrimary,
          elevation: 0,
          centerTitle: true,
          scrolledUnderElevation: 1,
        ),
        cardTheme: CardThemeData(
          color: GeckoColors.surface,
          elevation: GeckoDimensions.cardElevation,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: GeckoColors.roseGold,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(
              horizontal: GeckoDimensions.lg,
              vertical: GeckoDimensions.md,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: GeckoColors.roseGold,
            side: const BorderSide(color: GeckoColors.roseGold),
            padding: const EdgeInsets.symmetric(
              horizontal: GeckoDimensions.lg,
              vertical: GeckoDimensions.md,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: GeckoColors.surfaceVariant,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            borderSide:
                const BorderSide(color: GeckoColors.roseGold, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: GeckoDimensions.md,
            vertical: GeckoDimensions.md,
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: GeckoColors.divider,
          thickness: 1,
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: GeckoColors.surface,
          selectedItemColor: GeckoColors.roseGold,
          unselectedItemColor: GeckoColors.textSecondary,
          type: BottomNavigationBarType.fixed,
          elevation: 8,
        ),
      );

  // ── Dark Theme (글래스모피즘 베이스) ──
  static ThemeData get dark => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(
          primary: GeckoColors.secondary,
          onPrimary: Colors.white,
          secondary: GeckoColors.secondaryLight,
          onSecondary: Colors.white,
          surface: GeckoColors.darkSurface,
          onSurface: GeckoColors.glassText,
          error: GeckoColors.error,
          onError: Colors.white,
        ),
        // 화면마다 backdrop 그라데이션을 깔기 위해 scaffold는 투명
        scaffoldBackgroundColor: GeckoColors.darkBackground,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: GeckoColors.glassText,
          elevation: 0,
          centerTitle: false,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: GeckoColors.darkSurface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
            side: BorderSide(color: GeckoColors.glassBorder),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: GeckoColors.secondary,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(
              horizontal: GeckoDimensions.lg,
              vertical: GeckoDimensions.md,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: GeckoColors.secondary,
            side: const BorderSide(color: GeckoColors.secondary),
            padding: const EdgeInsets.symmetric(
              horizontal: GeckoDimensions.lg,
              vertical: GeckoDimensions.md,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: GeckoColors.darkSurfaceVariant,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            borderSide: const BorderSide(color: GeckoColors.secondary, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: GeckoDimensions.md,
            vertical: GeckoDimensions.md,
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: GeckoColors.darkDivider,
          thickness: 1,
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: GeckoColors.darkSurface,
          selectedItemColor: GeckoColors.secondary,
          unselectedItemColor: GeckoColors.darkTextSecondary,
          type: BottomNavigationBarType.fixed,
          elevation: 8,
        ),
      );
}
