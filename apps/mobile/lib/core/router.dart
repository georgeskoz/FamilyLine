import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/constants.dart';
import '../core/theme.dart';
import '../l10n/l10n.dart';
import '../screens/auth/agree_to_terms_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/signup_screen.dart';
import '../screens/call/call_queue_screen.dart';
import '../screens/call/call_screen.dart';
import '../screens/call/incoming_call_screen.dart';
import '../screens/calls/call_history_screen.dart';
import '../screens/calls/keypad_screen.dart';
import '../screens/chat/chat_inbox_screen.dart';
import '../screens/chat/chat_thread_screen.dart';
import '../screens/dashboard/dashboard_screen.dart';
import '../screens/doorbell/incoming_doorbell_screen.dart';
import '../providers/chat_provider.dart';
import '../screens/gallery/album_screen.dart';
import '../screens/gallery/gallery_screen.dart';
import '../screens/gallery/media_viewer_screen.dart';
import '../screens/moments/announcement_detail_screen.dart';
import '../screens/moments/create_announcement_screen.dart';
import '../screens/moments/moments_screen.dart';
import '../screens/moments/public_news_screen.dart';
import '../screens/settings/blocked_people_screen.dart';
import '../screens/settings/delete_account_screen.dart';
import '../screens/settings/family_people_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/welcome/welcome_tour_screen.dart';
import '../services/auth_service.dart';
import '../services/welcome_tour.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FamilyLineLogo extends StatelessWidget {
  const FamilyLineLogo({
    super.key,
    this.size = 40,
    this.showText = true,
    this.onDark = false,
  });

  final double size;
  final bool showText;

  /// White with a navy tree, for a navy background.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: onDark ? Colors.white : AppColors.primary,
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
              painter: _FamilyTreeIconPainter(onDark ? AppColors.primary : Colors.white),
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
  const _FamilyTreeIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.drawCircle(Offset(size.width * 0.5, size.height * 0.25), size.width * 0.11, paint);
    canvas.drawCircle(Offset(size.width * 0.25, size.height * 0.69), size.width * 0.09, paint);
    canvas.drawCircle(Offset(size.width * 0.75, size.height * 0.69), size.width * 0.09, paint);
    final line = Paint()
      ..color = color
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
  bool shouldRepaint(_FamilyTreeIconPainter oldDelegate) => oldDelegate.color != color;
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.child, required this.currentIndex});

  final Widget child;
  final int currentIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    if (profile != null && profile.acceptedTerms != termsVersion) {
      return AgreeToTermsScreen(uid: profile.uid);
    }
    final unread = ref.watch(unreadChatCountProvider);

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
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              children: [
                _NavItem(
                  icon: Icons.home_rounded,
                  label: l10n.home,
                  selected: currentIndex == 0,
                  onTap: () => context.go('/'),
                ),
                _NavItem(
                  icon: Icons.phone_rounded,
                  label: l10n.calls,
                  selected: currentIndex == 1,
                  onTap: () => context.go('/calls'),
                ),
                _NavItem(
                  icon: Icons.chat_bubble_rounded,
                  label: l10n.messages,
                  selected: currentIndex == 2,
                  badgeCount: unread,
                  onTap: () => context.go('/chat'),
                ),
                _NavItem(
                  icon: Icons.photo_library_rounded,
                  label: l10n.moments,
                  selected: currentIndex == 3,
                  onTap: () => context.go('/moments'),
                ),
                _NavItem(
                  icon: Icons.settings_rounded,
                  label: l10n.settings,
                  selected: currentIndex == 4,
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
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Badge(
                isLabelVisible: badgeCount > 0,
                backgroundColor: AppColors.accent,
                label: Text(badgeCount > 9 ? '9+' : '$badgeCount'),
                child: Icon(
                  icon,
                  color: selected ? Colors.white : AppColors.textSecondary,
                ),
              ),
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
      ),
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateProvider);
  ref.listen(welcomeTourProvider, (_, __) {});

  return GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final isLoggedIn = authState.valueOrNull != null;
      final isAuthRoute = state.matchedLocation == '/login' ||
          state.matchedLocation == '/signup';

      // Anyone may open the tour; Settings has it too.
      if (state.matchedLocation == '/welcome') return null;
      // Until the phone knows whether someone is signed in, don't greet them
      // as a new person.
      if (!isLoggedIn && authState.hasValue && !ref.read(welcomeTourProvider)) {
        return '/welcome';
      }
      if (!isLoggedIn && !isAuthRoute) return '/login';
      if (isLoggedIn && isAuthRoute) return '/';
      return null;
    },
    routes: [
      GoRoute(
        path: '/welcome',
        builder: (_, __) => const WelcomeTourScreen(),
      ),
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
          if (path.startsWith('/chat')) index = 2;
          if (path.startsWith('/moments')) index = 3;
          if (path.startsWith('/gallery') || path.startsWith('/settings')) {
            index = 4;
          }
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
            path: '/chat',
            builder: (_, __) => const ChatInboxScreen(),
          ),
          GoRoute(
            path: '/moments',
            builder: (_, __) => const MomentsScreen(),
            routes: [
              GoRoute(
                path: 'new-announcement',
                builder: (_, __) => const CreateAnnouncementScreen(),
              ),
              GoRoute(
                path: 'public-news',
                builder: (_, __) => const PublicNewsScreen(),
              ),
              GoRoute(
                path: 'announcement/:announcementId',
                builder: (_, state) => AnnouncementDetailScreen(
                  announcementId: state.pathParameters['announcementId']!,
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/gallery',
            builder: (_, __) => const GalleryScreen(),
            routes: [
              GoRoute(
                path: ':albumId',
                builder: (_, state) => AlbumScreen(
                  albumId: state.pathParameters['albumId']!,
                ),
                routes: [
                  GoRoute(
                    path: ':mediaId',
                    builder: (_, state) => MediaViewerScreen(
                      albumId: state.pathParameters['albumId']!,
                      mediaId: state.pathParameters['mediaId']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
            path: '/settings',
            builder: (_, state) => SettingsScreen(
              inviteCode: state.uri.queryParameters['invite'],
            ),
            routes: [
              GoRoute(
                path: 'blocked',
                builder: (_, __) => const BlockedPeopleScreen(),
              ),
              GoRoute(
                path: 'delete-account',
                builder: (_, __) => const DeleteAccountScreen(),
              ),
              GoRoute(
                path: 'family/:groupId',
                builder: (_, state) => FamilyPeopleScreen(
                  groupId: state.pathParameters['groupId']!,
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/call/:callId',
        builder: (_, state) => CallScreen(
          callId: state.pathParameters['callId']!,
          isCaller: state.uri.queryParameters['role'] != 'callee',
        ),
      ),
      GoRoute(
        path: '/incoming/:callId',
        builder: (_, state) => IncomingCallScreen(
          callId: state.pathParameters['callId']!,
        ),
      ),
      GoRoute(
        path: '/doorbell/:eventId',
        builder: (_, state) => IncomingDoorbellScreen(
          eventId: state.pathParameters['eventId']!,
        ),
      ),
      GoRoute(
        path: '/call-queue',
        builder: (_, __) => const CallQueueScreen(),
      ),
      GoRoute(
        path: '/keypad',
        builder: (_, __) => const KeypadScreen(),
      ),
      GoRoute(
        path: '/conversation/:peerUid',
        builder: (_, state) => ChatThreadScreen(
          peerUid: state.pathParameters['peerUid']!,
          peerName: state.uri.queryParameters['name'],
          peerPhoto: state.uri.queryParameters['photo'],
          groupId: state.uri.queryParameters['groupId'],
          highlightMessageId: state.uri.queryParameters['messageId'],
        ),
      ),
    ],
  );
});
