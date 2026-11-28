import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/name_screen.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/booking/book_screen.dart';
import '../features/call/call_screen.dart';
import '../features/chat/chat_screen.dart';
import '../features/consent/consent_screen.dart';
import '../features/emergency/emergency_screen.dart';
import '../features/manage/manage_screen.dart';
import '../features/payment/hmo_screen.dart';
import '../features/payment/receipt_screen.dart';
import '../features/payment/ussd_screen.dart';
import '../features/rate/rate_screen.dart';
import '../features/triage/triage_screen.dart';
import '../features/doctors/find_doctor_screen.dart';
import '../features/home/home_screen.dart';
import '../features/payment/pay_screen.dart';
import '../features/placeholder/coming_next_screen.dart';
import '../features/family/family_screen.dart';
import '../features/health/health_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/privacy/delete_screen.dart';
import '../features/privacy/export_screen.dart';
import '../features/privacy/privacy_screen.dart';
import '../features/settings/data_screen.dart';
import '../features/settings/display_screen.dart';
import '../features/settings/language_screen.dart';
import '../features/settings/reminders_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/summary/summary_screen.dart';
import '../features/waiting/waiting_room_screen.dart';
import '../features/web/web_home_screen.dart';
import '../features/web/web_messages_screen.dart';
import '../features/welcome/splash_screen.dart';
import '../features/welcome/welcome_screen.dart';
import 'state.dart';

/// [livePoll] overrides how often the live waiting room and call check the
/// server (tests make it short).
GoRouter buildRouter(
  AppState state, {
  String initialLocation = '/welcome',
  Duration? livePoll,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: state,
    redirect: (context, routerState) {
      final loc = routerState.matchedLocation;
      if (loc == '/splash') return null;
      final isOpen = loc == '/welcome' || loc == '/sign-in';
      if (!state.signedIn) return isOpen ? null : '/welcome';
      // A new patient gives their name before anything else.
      if (state.needsName) return loc == '/name' ? null : '/name';
      if (isOpen || loc == '/name') return '/home';
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (_, s) =>
            SplashScreen(next: s.uri.queryParameters['next'] ?? '/welcome'),
      ),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      GoRoute(path: '/name', builder: (_, _) => const NameScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/doctors',
                builder: (_, s) {
                  final q = s.uri.queryParameters;
                  return FindDoctorScreen(
                    // A new query (e.g. tapping a specialty on Home) starts fresh.
                    key: ValueKey(s.uri.toString()),
                    initialSpecialty: q['specialty'],
                    initialAvailableNow: q['now'] == '1',
                    focusSearch: q['focus'] == '1',
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/health',
                builder: (_, s) => HealthScreen(
                  key: ValueKey(s.uri.toString()),
                  tab: s.uri.queryParameters['tab'],
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (_, _) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/book/:id',
        builder: (_, s) => BookScreen(doctorId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/pay', builder: (_, _) => const PayScreen()),
      GoRoute(
        path: '/waiting',
        builder: (_, _) => livePoll == null
            ? const WaitingRoomScreen()
            : WaitingRoomScreen(pollEvery: livePoll),
      ),
      GoRoute(
        path: '/call',
        builder: (_, _) => livePoll == null
            ? const CallScreen()
            : CallScreen(pollEvery: livePoll, chatEvery: livePoll),
      ),
      GoRoute(path: '/summary', builder: (_, _) => const SummaryScreen()),
      GoRoute(
        path: '/triage',
        builder: (_, s) =>
            TriageScreen(doctorId: s.uri.queryParameters['doctor']),
      ),
      GoRoute(path: '/emergency', builder: (_, _) => const EmergencyScreen()),
      GoRoute(path: '/consent', builder: (_, _) => const ConsentScreen()),
      GoRoute(path: '/hmo', builder: (_, _) => const HmoScreen()),
      GoRoute(path: '/ussd', builder: (_, _) => const UssdScreen()),
      GoRoute(path: '/receipt', builder: (_, _) => const ReceiptScreen()),
      GoRoute(path: '/manage', builder: (_, _) => const ManageScreen()),
      GoRoute(
        path: '/rate',
        builder: (_, s) => RateScreen(
          initialStars: int.tryParse(s.uri.queryParameters['stars'] ?? '') ?? 0,
        ),
      ),
      GoRoute(path: '/web/home', builder: (_, _) => const WebHomeScreen()),
      GoRoute(
        path: '/web/messages',
        builder: (_, _) => const WebMessagesScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) =>
                WebMessagesScreen(doctorId: s.pathParameters['id']),
          ),
        ],
      ),
      GoRoute(
        path: '/chat',
        builder: (_, s) => ChatScreen(
          key: ValueKey(s.uri.toString()),
          conversationId: s.uri.queryParameters['c'],
          pollEvery: livePoll ?? const Duration(seconds: 5),
        ),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/family',
        builder: (_, s) => FamilyScreen(
          key: ValueKey(s.uri.toString()),
          startAdding: s.uri.queryParameters['add'] == '1',
        ),
      ),
      GoRoute(path: '/reminders', builder: (_, _) => const RemindersScreen()),
      GoRoute(path: '/privacy', builder: (_, _) => const PrivacyScreen()),
      GoRoute(path: '/export', builder: (_, _) => const ExportScreen()),
      GoRoute(path: '/delete', builder: (_, _) => const DeleteScreen()),
      GoRoute(path: '/display', builder: (_, _) => const DisplayScreen()),
      GoRoute(path: '/language', builder: (_, _) => const LanguageScreen()),
      GoRoute(path: '/data', builder: (_, _) => const DataScreen()),
      GoRoute(
        path: '/soon/:what',
        builder: (_, s) => ComingNextScreen(
          title: s.pathParameters['what']!,
          note: 'This part of the app is not built yet.',
        ),
      ),
    ],
  );
}
