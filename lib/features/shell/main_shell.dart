import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/user_role.dart';
import '../auth/auth_provider.dart';
import '../placeholder/coming_soon_screen.dart';
import '../projects/projects_home_screen.dart';

class _Tab {
  final String label;
  final IconData icon;
  final Widget page;
  const _Tab({required this.label, required this.icon, required this.page});
}

/// 역할별 하단 4탭 셸. IndexedStack으로 탭 상태를 보존하고,
/// 시공사/고객에 따라 탭 구성이 달라진다. (StatefulShellRoute 대신 사용 —
/// 역할별 가변 탭에 더 적합하고 초보 팀에 단순)
class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  List<_Tab> _tabsFor(UserRole role) {
    if (role == UserRole.client) {
      return const [
        _Tab(
            label: '내 프로젝트',
            icon: Icons.home_work_outlined,
            page: ProjectsHomeScreen()),
        _Tab(
            label: '3D 모델',
            icon: Icons.view_in_ar_outlined,
            page: ComingSoonScreen(
                title: '3D 모델', icon: Icons.view_in_ar_outlined)),
        _Tab(
            label: '채팅',
            icon: Icons.chat_bubble_outline,
            page: ComingSoonScreen(
                title: '채팅', icon: Icons.chat_bubble_outline)),
        _Tab(
            label: '알림·보고서',
            icon: Icons.notifications_outlined,
            page: ComingSoonScreen(
                title: '알림·보고서', icon: Icons.notifications_outlined)),
      ];
    }
    return const [
      _Tab(
          label: '프로젝트',
          icon: Icons.home_work_outlined,
          page: ProjectsHomeScreen()),
      _Tab(
          label: '3D 모델',
          icon: Icons.view_in_ar_outlined,
          page: ComingSoonScreen(
              title: '3D 모델', icon: Icons.view_in_ar_outlined)),
      _Tab(
          label: '채팅',
          icon: Icons.chat_bubble_outline,
          page:
              ComingSoonScreen(title: '채팅', icon: Icons.chat_bubble_outline)),
      _Tab(
          label: '관리',
          icon: Icons.dashboard_outlined,
          page:
              ComingSoonScreen(title: '관리', icon: Icons.dashboard_outlined)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final role =
        context.watch<AuthProvider>().currentUser?.role ?? UserRole.contractor;
    final tabs = _tabsFor(role);
    if (_index >= tabs.length) _index = 0;

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [for (final t in tabs) t.page],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final t in tabs)
            NavigationDestination(icon: Icon(t.icon), label: t.label),
        ],
      ),
    );
  }
}
