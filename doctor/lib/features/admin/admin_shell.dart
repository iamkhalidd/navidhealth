import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';

/// Admin pages that are built. The rest show a demo note.
enum AdminPage {
  overview,
  approvals,
  doctors,
  patients,
  consults,
  payments,
  announcements,
  settings,
  support,
  partners,
  audit,
  staff,
  account,
}

/// Whether my admin role may open [path]. Pages not listed are open to all.
bool adminMayOpen(DoctorState state, String path) {
  final p = Uri.parse(path).path;
  bool can(String perm) => state.adminCan(perm);
  if (p.startsWith('/admin/doctors')) return can(n.AdminPerm.doctors);
  if (p.startsWith('/admin/support')) {
    return can(n.AdminPerm.support) || can(n.AdminPerm.refunds);
  }
  if (p.startsWith('/admin/partners')) return can(n.AdminPerm.partners);
  if (p.startsWith('/admin/audit')) return can(n.AdminPerm.audit);
  if (p.startsWith('/admin/staff')) return can(n.AdminPerm.staff);
  if (p.startsWith('/admin/patients')) return can(n.AdminPerm.patients);
  if (p.startsWith('/admin/consults')) return can(n.AdminPerm.consults);
  if (p.startsWith('/admin/payments')) return can(n.AdminPerm.payments);
  if (p.startsWith('/admin/announcements')) {
    return can(n.AdminPerm.announcements);
  }
  if (p.startsWith('/admin/settings')) return can(n.AdminPerm.settings);
  return true;
}

/// Page title, subtitle and an optional back button.
class AdminHeader extends StatelessWidget {
  const AdminHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.backLabel,
    this.onBack,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final String backLabel;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (onBack != null) ...[
        IconButton(
          onPressed: onBack,
          tooltip: backLabel,
          icon: const Icon(Symbols.arrow_back_rounded),
          color: NavidColors.forest,
        ),
        const SizedBox(width: 4),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: jakarta(22, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
        ),
      ),
      ...actions,
    ],
  );
}

/// Dark admin sidebar for wide screens.
class AdminSidebar extends StatelessWidget {
  const AdminSidebar({super.key, required this.current});
  final AdminPage current;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = state.latestOverview;
    final open = state.isDemo || state.applicantsLoaded
        ? state.openApplications
        : live?.queue('applicants') ?? 0;
    final tickets = state.isDemo
        ? state.openTickets
        : live?.queue('tickets') ?? 0;
    final partners = state.isDemo
        ? state.partnerIssues
        : live?.queue('partners') ?? 0;
    final can = state.adminCan;
    Widget item(
      IconData icon,
      String label, {
      AdminPage? page,
      String? route,
      String? count,
    }) {
      final on = page != null && page == current;
      return Semantics(
        selected: on,
        child: Material(
          color: on ? const Color(0xFF2A4638) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: on
                ? null
                : route != null
                ? () => context.go(route)
                : () => showDemoNote(context, '$label isn’t built yet.'),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 20,
                    fill: on ? 1 : 0,
                    color: on ? Colors.white : NavidColors.limeSoft,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: jakarta(
                        14,
                        on ? FontWeight.w600 : FontWeight.w600,
                        color: on ? Colors.white : NavidColors.limeSoft,
                      ),
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      count,
                      style: jakarta(
                        12,
                        FontWeight.w600,
                        color: NavidColors.lime,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 232,
      color: NavidColors.forest,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: SafeArea(
        right: false,
        // Scrolls when the window is too short for every item; the Spacer
        // still pushes the admin card to the bottom when there is room.
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: NavidColors.lime,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Symbols.health_and_safety_rounded,
                          size: 22,
                          color: NavidColors.forest,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Navid',
                        style: jakarta(
                          20,
                          FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'ADMIN',
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(
                            11,
                            FontWeight.w600,
                            color: NavidColors.lime,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  item(
                    Symbols.dashboard_rounded,
                    'Overview',
                    page: AdminPage.overview,
                    route: '/admin',
                  ),
                  if (can(n.AdminPerm.doctors)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.verified_user_rounded,
                      'Doctor approvals',
                      page: AdminPage.approvals,
                      route: '/admin/doctors',
                      count: '$open',
                    ),
                  ],
                  if (!state.isDemo && can(n.AdminPerm.doctors)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.stethoscope_rounded,
                      'Doctors',
                      page: AdminPage.doctors,
                      route: '/admin/doctors/all',
                    ),
                  ],
                  if (!state.isDemo && can(n.AdminPerm.patients)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.person_search_rounded,
                      'Patients',
                      page: AdminPage.patients,
                      route: '/admin/patients',
                    ),
                  ],
                  if (!state.isDemo && can(n.AdminPerm.consults)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.event_note_rounded,
                      'Consults',
                      page: AdminPage.consults,
                      route: '/admin/consults',
                    ),
                  ],
                  if (!state.isDemo && can(n.AdminPerm.payments)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.payments_rounded,
                      'Payments',
                      page: AdminPage.payments,
                      route: '/admin/payments',
                    ),
                  ],
                  if (can(n.AdminPerm.support) || can(n.AdminPerm.refunds)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.support_agent_rounded,
                      can(n.AdminPerm.support)
                          ? 'Support & refunds'
                          : 'Refunds',
                      page: AdminPage.support,
                      route: '/admin/support',
                      count: can(n.AdminPerm.support) ? '$tickets' : null,
                    ),
                  ],
                  if (can(n.AdminPerm.partners)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.local_pharmacy_rounded,
                      'Pharmacies & labs',
                      page: AdminPage.partners,
                      route: '/admin/partners',
                      count: partners == 0 ? null : '$partners',
                    ),
                  ],
                  if (can(n.AdminPerm.audit)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.history_rounded,
                      'Audit log',
                      page: AdminPage.audit,
                      route: '/admin/audit',
                    ),
                  ],
                  if (!state.isDemo && can(n.AdminPerm.staff)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.group_rounded,
                      'Staff',
                      page: AdminPage.staff,
                      route: '/admin/staff',
                    ),
                  ],
                  if (!state.isDemo && can(n.AdminPerm.announcements)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.campaign_rounded,
                      'Announcements',
                      page: AdminPage.announcements,
                      route: '/admin/announcements',
                    ),
                  ],
                  if (!state.isDemo && can(n.AdminPerm.settings)) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.tune_rounded,
                      'Settings',
                      page: AdminPage.settings,
                      route: '/admin/settings',
                    ),
                  ],
                  if (!state.isDemo) ...[
                    const SizedBox(height: 4),
                    item(
                      Symbols.manage_accounts_rounded,
                      'My account',
                      page: AdminPage.account,
                      route: '/admin/account',
                    ),
                  ],
                  const Spacer(),
                  const SizedBox(height: 12),
                  const AdminCard(dark: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Who is signed in, and the promise that admins never see notes.
class AdminCard extends StatelessWidget {
  const AdminCard({super.key, required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2A4638) : NavidColors.mint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state.adminDisplayName,
            style: jakarta(
              14,
              FontWeight.w600,
              color: dark ? Colors.white : NavidColors.forest,
            ),
          ),
          Text(
            '${state.adminRoleLabel} · 2FA on',
            style: jakarta(
              12,
              FontWeight.w600,
              color: dark ? NavidColors.lime : NavidColors.greenDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Admins never see consult notes. Every action here is logged.',
            style: jakarta(
              11,
              FontWeight.w500,
              color: dark ? const Color(0xFFA9BFAE) : NavidColors.muted,
              height: 1.45,
            ),
          ),
          if (!state.isDemo) ...[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: state.signOut,
              style: TextButton.styleFrom(
                foregroundColor: dark ? NavidColors.lime : NavidColors.forest,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 36),
              ),
              icon: const Icon(Symbols.logout_rounded, size: 18),
              label: const Text('Sign out'),
            ),
          ],
        ],
      ),
    );
  }
}
