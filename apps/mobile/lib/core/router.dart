import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/signup_screen.dart';
import '../screens/call/call_queue_screen.dart';
import '../screens/call/call_screen.dart';
import '../screens/call/incoming_call_screen.dart';
import '../screens/calls/call_history_screen.dart';
import '../screens/dashboard/dashboard_screen.dart';
import '../screens/moments/moments_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../services/auth_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FamilyLineLogo extends StatelessWidget {
  const FamilyLineLogo({super.key, this.size = 40, this.showText = true});

  final double size;
  final bool showText;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(size * 0.25),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.25),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Center(
            child: CustomPaint(
              size: Size(size * 0.55, size * 0.55),
              painter: _FamilyTreeIconPainter(),
            ),
          ),
        ),
        if (showText) ...[
          const SizedBox(width: 8),
          Text(
            'FamilyLine',
            style: TextStyle(
              fontSize: size * 0.55,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ],
    );
  }
}

class _FamilyTreeIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white;
    canvas.drawCircle(Offset(size.width * 0.5, size.height * 0.25), size.width * 0.11, paint);
    canvas.drawCircle(Offset(size.width * 0.25, size.height * 0.69), size.width * 0.09, paint);
    canvas.drawCircle(Offset(size.width * 0.75, size.height * 0.69), size.width * 0.09, paint);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = size.width * 0.05
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width * 0.5, size.height * 0.36),
      Offset(size.width * 0.5, size.height * 0.48),
      line,
    );
    canvas.drawLine(
      Offset(size.width * 0.5, size.height * 0.48),
      Offset(size.width * 0.25, size.height * 0.6),
      line,
    );
    canvas.drawLine(
      Offset(size.width * 0.5, size.height * 0.48),
      Offset(size.width * 0.75, size.height * 0.6),
      line,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child, required this.currentIndex});

  final Widget child;
  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: child,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _NavItem(
                  icon: Icons.home_rounded,
                  label: 'Home',
                  selected: currentIndex == 0,
                  onTap: () => context.go('/'),
                ),
                _NavItem(
                  icon: Icons.phone_rounded,
                  label: 'Calls',
                  selected: currentIndex == 1,
                  onTap: () => context.go('/calls'),
                ),
                _NavItem(
                  icon: Icons.photo_library_rounded,
                  label: 'Moments',
                  selected: currentIndex == 2,
                  onTap: () => context.go('/moments'),
                ),
                _NavItem(
                  icon: Icons.settings_rounded,
                  label: 'Settings',
                  selected: currentIndex == 3,
                  onTap: () => context.go('/settings'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: selected ? Colors.white : AppColors.textSecondary),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateProvider);

  return GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final isLoggedIn = authState.valueOrNull != null;
      final isAuthRoute = state.matchedLocation == '/login' ||
          state.matchedLocation == '/signup';

      if (!isLoggedIn && !isAuthRoute) return '/login';
      if (isLoggedIn && isAuthRoute) return '/';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (_, __) => const LoginScreen(),
      ),
      GoRoute(
        path: '/signup',
        builder: (_, __) => const SignupScreen(),
      ),
      GoRoute(
        path: '/join/:inviteCode',
        redirect: (_, state) {
          final code = state.pathParameters['inviteCode'];
          return '/settings?invite=$code';
        },
      ),
      ShellRoute(
        builder: (context, state, child) {
          final path = state.uri.path;
          int index = 0;
          if (path.startsWith('/calls')) index = 1;
          if (path.startsWith('/moments')) index = 2;
          if (path.startsWith('/settings')) index = 3;
          return AppShell(currentIndex: index, child: child);
        },
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/calls',
            builder: (_, __) => const CallHistoryScreen(),
          ),
          GoRoute(
            path: '/moments',
            builder: (_, __) => const MomentsScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (_, state) => SettingsScreen(
              inviteCode: state.uri.queryParameters['invite'],
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/call/:callId',
        builder: (_, state) => CallScreen(
          callId: state.pathParameters['callId']!,
        ),
      ),
      GoRoute(
        path: '/incoming/:callId',
        builder: (_, state) => IncomingCallScreen(
          callId: state.pathParameters['callId']!,
        ),
      ),
      GoRoute(
        path: '/call-queue',
        builder: (_, __) => const CallQueueScreen(),
      ),
    ],
  );
});
