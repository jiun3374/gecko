import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';

/// 인증 진입 — 로고 + 로그인/회원가입 CTA. (브랜드 히어로 배경)
class AuthLandingScreen extends StatelessWidget {
  const AuthLandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(top: false, child: Container(
        decoration: const BoxDecoration(gradient: GeckoColors.brandHero),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(GeckoDimensions.lg),
            child: Column(
              children: [
                const Spacer(),
                Container(
                  width: 96,
                  height: 96,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: const LinearGradient(
                      colors: [GeckoColors.roseGoldLight, GeckoColors.roseGold],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: GeckoColors.roseGold.withValues(alpha: 0.4),
                        blurRadius: 28,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.architecture,
                    size: 50,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: GeckoDimensions.lg),
                const Text(
                  'Gecko',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '시공의 모든 순간을 기록하다',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.78)),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: GeckoColors.primary,
                    ),
                    onPressed: () => context.push('/auth/login'),
                    child: const Text('로그인'),
                  ),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                    ),
                    onPressed: () => context.push('/auth/signup'),
                    child: const Text('회원가입'),
                  ),
                ),
                const SizedBox(height: GeckoDimensions.md),
              ],
            ),
          ),
        ),
      )),
    );
  }
}
