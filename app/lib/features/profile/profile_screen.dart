import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// The Profile tab: health profile, family and every setting.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          MediaQuery.paddingOf(context).top + 16,
          20,
          24,
        ),
        children: [
          if (app.deletionPending) ...[
            NoteBox(
              tone: NoteTone.warn,
              icon: Symbols.schedule_rounded,
              title: 'Your account closes on 25 Dec',
              text: 'Until then you can undo this and keep everything.',
              action: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () {
                    app.undoDeletion();
                    showDemoNote(context, 'Your account is staying open.');
                  },
                  child: const Text('Undo, keep my account'),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: NavidColors.lime,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Text(
                  'AO',
                  style: display(
                    22,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        app.patientFullName,
                        style: display(
                          20,
                          FontWeight.w800,
                          color: NavidColors.forest,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      app.isDemo
                          ? '$patientAgeSex · ID ${app.patientNavidId}'
                          : 'ID ${app.patientNavidId}',
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                    if (app.phone != null)
                      Text(
                        app.phone!,
                        style: jakarta(
                          13,
                          FontWeight.w500,
                          color: NavidColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
              Material(
                color: NavidColors.mint,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => showDemoNote(
                    context,
                    'Editing your profile is not in the demo.',
                  ),
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    child: Text(
                      'Edit',
                      style: jakarta(
                        13,
                        FontWeight.w700,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Health profile',
                        style: jakarta(
                          14,
                          FontWeight.w700,
                          color: NavidColors.ink,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        'Shared only with your doctors',
                        textAlign: TextAlign.end,
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: NavidColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final (i, (label, value)) in const [
                      ('Blood type', 'O+'),
                      ('Height', '165 cm'),
                      ('Weight', '68 kg'),
                    ].indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: NavidColors.mint,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: jakarta(
                                  11,
                                  FontWeight.w600,
                                  color: NavidColors.muted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                value,
                                style: jakarta(
                                  15,
                                  FontWeight.w800,
                                  color: NavidColors.forest,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (label, danger) in const [
                      ('Allergy · Penicillin', true),
                      ('Hypertension', false),
                    ])
                      Container(
                        constraints: const BoxConstraints(minHeight: 28),
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: danger
                              ? NavidColors.dangerSoft
                              : NavidColors.mint,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          label,
                          style: jakarta(
                            12,
                            FontWeight.w700,
                            color: danger
                                ? NavidColors.danger
                                : NavidColors.green,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Family · book visits for them',
                  style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
                ),
              ),
              TextButton(
                onPressed: () => context.push('/family'),
                child: const Text('Manage'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (i, m) in app.family.indexed)
                _FamilyBubble(
                  label: '${m.firstName}, ${m.age}',
                  color: i.isEven ? NavidColors.lime : NavidColors.limeSoft,
                  onTap: () => context.push('/family'),
                  child: Text(
                    m.initials,
                    style: jakarta(
                      14,
                      FontWeight.w800,
                      color: NavidColors.forest,
                    ),
                  ),
                ),
              _FamilyBubble(
                label: 'Add',
                dashed: true,
                onTap: () => context.push('/family?add=1'),
                child: const Icon(
                  Symbols.add_rounded,
                  size: 20,
                  color: NavidColors.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          RowsCard(
            children: [
              _NavRow(
                icon: Symbols.receipt_long_rounded,
                title: 'Payments & receipts',
                detail: 'Card ending $demoCardLast4 · USSD · receipts',
                route: '/receipt',
              ),
              const _NavRow(
                icon: Symbols.health_and_safety_rounded,
                title: 'Insurance (HMO)',
                detail: 'Check your plan and co-pay',
                route: '/hmo',
              ),
              const _NavRow(
                icon: Symbols.notifications_rounded,
                title: 'Reminders',
                detail: 'SMS, WhatsApp and medicine times',
                route: '/reminders',
              ),
              _NavRow(
                icon: Symbols.translate_rounded,
                title: 'Language',
                detail: app.language,
                route: '/language',
              ),
              const _NavRow(
                icon: Symbols.text_fields_rounded,
                title: 'Display & accessibility',
                detail: 'Text size, dark mode, less motion',
                route: '/display',
              ),
              _NavRow(
                icon: Symbols.signal_cellular_alt_rounded,
                title: 'Data & connection',
                detail: app.lowData
                    ? 'Low-data mode on · 412 MB this month'
                    : 'Low-data mode · 412 MB this month',
                route: '/data',
              ),
              const _NavRow(
                icon: Symbols.shield_person_rounded,
                title: 'Privacy & your data',
                detail: 'Who saw your records, download, delete',
                route: '/privacy',
              ),
              SwitchListTile(
                value: app.faceIdLock,
                onChanged: (v) => app.change(() => app.faceIdLock = v),
                activeTrackColor: NavidColors.forest,
                secondary: const IconBadge(Symbols.face_rounded),
                title: Text(
                  'Face ID to open records',
                  style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                ),
                subtitle: Text(
                  'Extra lock for health data',
                  style: text.bodySmall,
                ),
              ),
              ListTile(
                leading: const IconBadge(Symbols.support_agent_rounded),
                title: Text(
                  'Help & support',
                  style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                ),
                subtitle: Text(
                  'Chat with Navid care team',
                  style: text.bodySmall,
                ),
                trailing: const Icon(
                  Symbols.chevron_right_rounded,
                  color: NavidColors.faint,
                ),
                onTap: () => showDemoNote(
                  context,
                  'The care team chat is not in the demo.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NavidColors.dangerSoft,
              foregroundColor: NavidColors.danger,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () {
              AppScope.read(context).signOut();
              context.go('/welcome');
            },
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
  }
}

class _FamilyBubble extends StatelessWidget {
  const _FamilyBubble({
    required this.label,
    required this.onTap,
    required this.child,
    this.color = Colors.transparent,
    this.dashed = false,
  });
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(18),
              border: dashed
                  ? Border.all(color: NavidColors.lime, width: 1.5)
                  : null,
            ),
            child: child,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: jakarta(
              12,
              FontWeight.w600,
              color: dashed ? NavidColors.green : NavidColors.ink,
            ),
          ),
        ],
      ),
    ),
  );
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.route,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String route;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: IconBadge(icon),
      title: Text(
        title,
        style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
      ),
      subtitle: Text(
        detail,
        style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
      ),
      trailing: const Icon(
        Symbols.chevron_right_rounded,
        size: 20,
        color: NavidColors.muted,
      ),
      onTap: () => context.push(route),
    );
  }
}
