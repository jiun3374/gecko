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
          primary: GeckoColors.primary,
          onPrimary: Colors.white,
          secondary: GeckoColors.secondary,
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
            backgroundColor: GeckoColors.primary,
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
            foregroundColor: GeckoColors.primary,
            side: const BorderSide(color: GeckoColors.primary),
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
            borderSide: const BorderSide(color: GeckoColors.primary, width: 2),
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
          selectedItemColor: GeckoColors.primary,
          unselectedItemColor: GeckoColors.textSecondary,
          type: BottomNavigationBarType.fixed,
          elevation: 8,
        ),
      );

  // ── Dark Theme ──
  static ThemeData get dark => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(
          primary: GeckoColors.primary,
          onPrimary: Colors.white,
          secondary: GeckoColors.secondary,
          onSecondary: Colors.white,
          surface: GeckoColors.darkSurface,
          onSurface: GeckoColors.darkTextPrimary,
          error: GeckoColors.error,
          onError: Colors.white,
        ),
        scaffoldBackgroundColor: GeckoColors.darkBackground,
        appBarTheme: const AppBarTheme(
          backgroundColor: GeckoColors.darkSurface,
          foregroundColor: GeckoColors.darkTextPrimary,
          elevation: 0,
          centerTitle: true,
          scrolledUnderElevation: 1,
        ),
        cardTheme: CardThemeData(
          color: GeckoColors.darkSurface,
          elevation: GeckoDimensions.cardElevation,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: GeckoColors.primary,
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
            foregroundColor: GeckoColors.primaryLight,
            side: const BorderSide(color: GeckoColors.primaryLight),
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
            borderSide: const BorderSide(color: GeckoColors.primary, width: 2),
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
          selectedItemColor: GeckoColors.primary,
          unselectedItemColor: GeckoColors.darkTextSecondary,
          type: BottomNavigationBarType.fixed,
          elevation: 8,
        ),
      );
}
