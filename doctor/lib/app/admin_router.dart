import 'package:go_router/go_router.dart';

import '../features/admin/admin_login_screen.dart';
import '../features/admin/admin_overview_screen.dart';
import '../features/admin/audit_log_screen.dart';
import '../features/admin/doctor_approvals_screen.dart';
import '../features/admin/partners_screen.dart';
import '../features/admin/support_screen.dart';
import '../features/placeholder/coming_next_screen.dart';
import 'state.dart';

/// Routes for the admin website. Live, every page but sign-in needs an
/// admin session with an authenticator on. Demo builds stay open.
GoRouter buildAdminRouter(
  DoctorState state, {
  String initialLocation = '/admin',
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: state,
    redirect: (context, routerState) {
      final loc = routerState.matchedLocation;
      final atLogin = loc == '/admin/login';
      if (state.isDemo) return null;
      final ready = state.signedIn && !state.needsTotp;
      if (!ready && !atLogin) return '/admin/login';
      if (ready && atLogin) return '/admin';
      return null;
    },
    routes: [
      GoRoute(path: '/', redirect: (_, _) => '/admin'),
      GoRoute(
        path: '/admin/login',
        builder: (_, _) => const AdminLoginScreen(),
      ),
      GoRoute(path: '/admin', builder: (_, _) => const AdminOverviewScreen()),
      GoRoute(
        path: '/admin/doctors',
        builder: (_, _) => const DoctorApprovalsScreen(),
      ),
      // Live, these three aren't connected to the API yet (chunk 2).
      GoRoute(
        path: '/admin/audit',
        builder: (_, _) =>
            state.isDemo ? const AuditLogScreen() : _soon('Audit log'),
      ),
      GoRoute(
        path: '/admin/support',
        builder: (_, _) =>
            state.isDemo ? const SupportScreen() : _soon('Support & refunds'),
      ),
      GoRoute(
        path: '/admin/partners',
        builder: (_, _) =>
            state.isDemo ? const PartnersScreen() : _soon('Pharmacies & labs'),
      ),
    ],
  );
}

ComingNextScreen _soon(String title) => ComingNextScreen(
  title: title,
  note: 'Not connected to live data yet. Coming in the next update.',
  backTo: '/admin',
);
