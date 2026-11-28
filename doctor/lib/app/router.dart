import 'package:go_router/go_router.dart';

import '../features/admin/admin_overview_screen.dart';
import '../features/admin/audit_log_screen.dart';
import '../features/admin/partners_screen.dart';
import '../features/admin/support_screen.dart';
import '../features/admin/doctor_approvals_screen.dart';
import '../features/audit/access_log_screen.dart';
import '../features/call/consult_call_screen.dart';
import '../features/escalate/escalate_screen.dart';
import '../features/inbox/inbox_screen.dart';
import '../features/labs/order_labs_screen.dart';
import '../features/login/login_screen.dart';
import '../features/note/consult_note_screen.dart';
import '../features/patient/patient_chart_screen.dart';
import '../features/pharmacy/pharmacy_check_screen.dart';
import '../features/placeholder/coming_next_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/rx/prescribe_screen.dart';
import '../features/shell/doctor_shell.dart';
import '../features/signup/signup_screen.dart';
import '../features/today/today_screen.dart';
import '../features/web/consult_console_screen.dart';
import '../features/web/web_auth_screen.dart';
import '../features/web/web_inbox_screen.dart';
import '../features/web/web_schedule_screen.dart';
import '../features/web/web_settings_screen.dart';
import 'state.dart';

GoRouter buildRouter(DoctorState state, {String initialLocation = '/d/login'}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: state,
    redirect: (context, routerState) {
      final loc = routerState.matchedLocation;
      final isOpen =
          loc == '/d/login' ||
          loc == '/web/login' ||
          loc == '/d/signup' ||
          loc == '/pharmacy/check' ||
          loc == '/admin' ||
          loc.startsWith('/admin/') ||
          loc.startsWith('/d/soon');
      if (!state.signedIn && !isOpen) return '/d/login';
      if (state.signedIn && loc == '/d/login') return '/d/today';
      if (state.signedIn && loc == '/web/login') return '/d/console';
      return null;
    },
    routes: [
      GoRoute(path: '/d/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/web/login', builder: (_, _) => const WebAuthScreen()),
      GoRoute(path: '/d/signup', builder: (_, _) => const SignupScreen()),
      GoRoute(path: '/admin', builder: (_, _) => const AdminOverviewScreen()),
      GoRoute(
        path: '/admin/doctors',
        builder: (_, _) => const DoctorApprovalsScreen(),
      ),
      GoRoute(path: '/admin/audit', builder: (_, _) => const AuditLogScreen()),
      GoRoute(path: '/admin/support', builder: (_, _) => const SupportScreen()),
      GoRoute(
        path: '/admin/partners',
        builder: (_, _) => const PartnersScreen(),
      ),
      GoRoute(
        path: '/pharmacy/check',
        builder: (_, _) => const PharmacyCheckScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => DoctorShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/d/today', builder: (_, _) => const TodayScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/d/inbox',
                builder: (_, s) => InboxScreen(
                  showRequests: s.uri.queryParameters['tab'] == 'requests',
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/d/profile',
                builder: (_, _) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/d/patient/:id',
        builder: (_, s) =>
            PatientChartScreen(patientId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/d/patient/:id/audit',
        builder: (_, s) => AccessLogScreen(patientId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/d/console',
        builder: (_, _) => const ConsultConsoleScreen(),
      ),
      GoRoute(path: '/d/web/inbox', builder: (_, _) => const WebInboxScreen()),
      GoRoute(
        path: '/d/web/schedule',
        builder: (_, _) => const WebScheduleScreen(),
      ),
      GoRoute(
        path: '/d/web/settings',
        builder: (_, _) => const WebSettingsScreen(),
      ),
      GoRoute(
        path: '/d/consult/:id',
        builder: (_, s) =>
            ConsultConsoleScreen(consultId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/d/consult/:id/call',
        builder: (_, s) => ConsultCallScreen(
          consultId: s.pathParameters['id']!,
          demo: s.uri.queryParameters['demo'],
        ),
      ),
      GoRoute(
        path: '/d/consult/:id/note',
        builder: (_, s) =>
            ConsultNoteScreen(consultId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/d/consult/:id/rx',
        builder: (_, s) => PrescribeScreen(consultId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/d/consult/:id/labs',
        builder: (_, s) => OrderLabsScreen(consultId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/d/consult/:id/escalate',
        builder: (_, s) => EscalateScreen(consultId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/d/soon/:title',
        builder: (_, s) => ComingNextScreen(
          title: s.pathParameters['title']!,
          note: 'Designed, not built yet.',
          backTo: state.signedIn ? '/d/today' : '/d/login',
        ),
      ),
    ],
  );
}
