import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../features/admin/admin_login_screen.dart';
import '../features/admin/admin_overview_screen.dart';
import '../features/admin/audit_log_screen.dart';
import '../features/admin/doctor_approvals_screen.dart';
import '../features/admin/admin_shell.dart';
import '../features/admin/live/account_live_screen.dart';
import '../features/admin/live/audit_live_screen.dart';
import '../features/admin/live/consults_live_screen.dart';
import '../features/admin/live/doctors_live_screen.dart';
import '../features/admin/live/invite_screen.dart';
import '../features/admin/live/partners_live_screen.dart';
import '../features/admin/live/patients_live_screen.dart';
import '../features/admin/live/announcements_live_screen.dart';
import '../features/admin/live/payments_live_screen.dart';
import '../features/admin/live/settings_live_screen.dart';
import '../features/admin/live/staff_live_screen.dart';
import '../features/admin/live/support_live_screen.dart';
import '../features/admin/partners_screen.dart';
import '../features/admin/support_screen.dart';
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
      if (loc == '/admin/invite') return null;
      final atLogin = loc == '/admin/login';
      if (state.isDemo) {
        final liveOnly =
            loc == '/admin/staff' ||
            loc == '/admin/account' ||
            loc.startsWith('/admin/doctors/all') ||
            loc.startsWith('/admin/patients') ||
            loc.startsWith('/admin/consults') ||
            loc.startsWith('/admin/payments') ||
            loc.startsWith('/admin/announcements') ||
            loc.startsWith('/admin/settings');
        return liveOnly ? '/admin' : null;
      }
      final ready = state.signedIn && !state.needsTotp;
      if (!ready && !atLogin) return '/admin/login';
      if (ready && atLogin) return '/admin';
      if (ready && !adminMayOpen(state, loc)) return '/admin';
      return null;
    },
    routes: [
      GoRoute(path: '/', redirect: (_, _) => '/admin'),
      GoRoute(
        path: '/admin/login',
        builder: (_, _) => const AdminLoginScreen(),
      ),
      GoRoute(
        path: '/admin/invite',
        builder: (_, s) =>
            AdminInviteScreen(token: s.uri.queryParameters['token'] ?? ''),
      ),
      GoRoute(path: '/admin', builder: (_, _) => const AdminOverviewScreen()),
      GoRoute(path: '/admin/staff', builder: (_, _) => const StaffLiveScreen()),
      GoRoute(
        path: '/admin/account',
        builder: (_, _) => const AccountLiveScreen(),
      ),
      GoRoute(
        path: '/admin/doctors',
        builder: (_, _) => const DoctorApprovalsScreen(),
        routes: [
          GoRoute(
            path: 'all',
            builder: (_, _) => const DoctorsLiveScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, s) =>
                    DoctorLiveScreen(id: s.pathParameters['id']!),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/admin/patients',
        builder: (_, _) => const PatientsLiveScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => PatientLiveScreen(
              key: ValueKey(s.pathParameters['id']),
              id: s.pathParameters['id']!,
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/admin/consults',
        builder: (_, _) => const ConsultsLiveScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => ConsultLiveScreen(
              key: ValueKey(s.pathParameters['id']),
              id: s.pathParameters['id']!,
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/admin/payments',
        builder: (_, _) => const PaymentsLiveScreen(),
      ),
      GoRoute(
        path: '/admin/announcements',
        builder: (_, _) => const AnnouncementsLiveScreen(),
      ),
      GoRoute(
        path: '/admin/settings',
        builder: (_, _) => const SettingsLiveScreen(),
      ),
      GoRoute(
        path: '/admin/audit',
        builder: (_, _) =>
            state.isDemo ? const AuditLogScreen() : const AuditLiveScreen(),
      ),
      GoRoute(
        path: '/admin/support',
        builder: (_, _) =>
            state.isDemo ? const SupportScreen() : const SupportLiveScreen(),
      ),
      GoRoute(
        path: '/admin/partners',
        builder: (_, _) =>
            state.isDemo ? const PartnersScreen() : const PartnersLiveScreen(),
      ),
    ],
  );
}
