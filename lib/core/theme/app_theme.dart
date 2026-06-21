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
          backgroundColor: GeckoColors.background,
          foregroundColor: GeckoColors.textPrimary,
          elevation: 0,
          centerTitle: false,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: TextStyle(
            color: GeckoColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        cardTheme: CardThemeData(
          color: GeckoColors.surface,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
            side: const BorderSide(color: GeckoColors.border),
          ),
          margin: EdgeInsets.zero,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: GeckoColors.roseGold,
            foregroundColor: Colors.white,
            elevation: 0,
            minimumSize: const Size(0, 52),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: GeckoDimensions.lg,
              vertical: GeckoDimensions.md,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: GeckoColors.roseGold,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 48),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: GeckoColors.roseGoldDark,
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: GeckoColors.textPrimary,
            side: const BorderSide(color: GeckoColors.border, width: 1),
            minimumSize: const Size(0, 50),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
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
          fillColor: GeckoColors.surface,
          hintStyle: const TextStyle(color: GeckoColors.textSecondary),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            borderSide: const BorderSide(color: GeckoColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            borderSide: const BorderSide(color: GeckoColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            borderSide:
                const BorderSide(color: GeckoColors.primary, width: 1.5),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: GeckoDimensions.md,
            vertical: 14,
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: GeckoColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusXl),
          ),
          titleTextStyle: const TextStyle(
            color: GeckoColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: GeckoColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(GeckoDimensions.radiusXl),
            ),
          ),
          showDragHandle: true,
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: GeckoColors.primary,
          contentTextStyle:
              const TextStyle(color: Colors.white, fontSize: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
          ),
          elevation: 4,
        ),
        chipTheme: ChipThemeData(
          backgroundColor: GeckoColors.surface,
          selectedColor: const Color(0xFFEEF1FF),
          checkmarkColor: GeckoColors.secondary,
          side: const BorderSide(color: GeckoColors.border),
          labelStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: GeckoColors.textPrimary,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
          ),
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: GeckoColors.primary,
          foregroundColor: Colors.white,
          elevation: 2,
          highlightElevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: GeckoColors.surface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: const Color(0xFFEEF1FF),
          elevation: 0,
          height: 64,
          labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: states.contains(WidgetState.selected)
                    ? GeckoColors.secondary
                    : GeckoColors.textSecondary,
              )),
          iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
                size: 22,
                color: states.contains(WidgetState.selected)
                    ? GeckoColors.secondary
                    : GeckoColors.textSecondary,
              )),
        ),
        dividerTheme: const DividerThemeData(
          color: GeckoColors.divider,
          thickness: 1,
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: GeckoColors.surface,
          selectedItemColor: GeckoColors.secondary,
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
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: GeckoColors.secondary,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: GeckoColors.secondaryLight,
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: GeckoColors.darkSurface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusXl),
            side: BorderSide(color: GeckoColors.glassBorder),
          ),
          titleTextStyle: const TextStyle(
            color: GeckoColors.glassText,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: GeckoColors.darkSurface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(GeckoDimensions.radiusXl),
            ),
          ),
          showDragHandle: true,
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: GeckoColors.darkSurfaceVariant,
          contentTextStyle:
              const TextStyle(color: GeckoColors.glassText, fontSize: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
            side: BorderSide(color: GeckoColors.glassBorder),
          ),
          elevation: 4,
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: GeckoColors.secondary,
          foregroundColor: Colors.white,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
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
