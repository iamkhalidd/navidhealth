import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// Shown when something can't wait for a video consult. Always offers 112.
class EmergencyScreen extends StatelessWidget {
  const EmergencyScreen({super.key});

  static void call112(BuildContext context) => showDemoNote(
    context,
    'Calling is not connected in the demo. Dial 112 on your phone.',
  );

  @override
  Widget build(BuildContext context) {
    final h2 = jakarta(15, FontWeight.w800, color: NavidColors.forest);
    return Scaffold(
      backgroundColor: NavidColors.bg,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: NavidColors.danger,
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + 12,
              20,
              24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(
                        Symbols.emergency_rounded,
                        size: 30,
                        fill: 1,
                        color: NavidColors.danger,
                      ),
                    ),
                    const Spacer(),
                    Material(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => leavePage(context),
                        child: Tooltip(
                          message: 'Close',
                          child: Semantics(
                            button: true,
                            label: 'Close',
                            child: const SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(
                                Symbols.close_rounded,
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Get emergency help now',
                  style: display(
                    26,
                    FontWeight.w800,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'What you told us can’t safely wait for a video consult. '
                  'Please call now. You can come back to Navid afterwards.',
                  style: jakarta(
                    15,
                    FontWeight.w500,
                    color: NavidColors.dangerSoft,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 16),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => call112(context),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Symbols.call_rounded,
                              size: 26,
                              fill: 1,
                              color: NavidColors.danger,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Call 112',
                                    style: jakarta(
                                      20,
                                      FontWeight.w800,
                                      color: NavidColors.danger,
                                    ),
                                  ),
                                  Text(
                                    'Free national emergency number',
                                    style: jakarta(
                                      12,
                                      FontWeight.w600,
                                      color: NavidColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _QuickTile(
                          icon: Symbols.contact_emergency_rounded,
                          title: 'Call $emergencyContact',
                          detail: 'Your emergency contact',
                          onTap: () => showDemoNote(
                            context,
                            'Calling is not connected in the demo.',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _QuickTile(
                          icon: Symbols.share_location_rounded,
                          title: 'Send my location',
                          detail: 'By SMS to $emergencyContact',
                          onTap: () => showDemoNote(
                            context,
                            'SMS is not connected in the demo.',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _Card(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Semantics(
                        header: true,
                        child: Text('Nearest emergency units', style: h2),
                      ),
                    ),
                    for (final (name, detail) in const [
                      ('Riverside General Hospital', '2.4 km · open 24 hours'),
                      ('Harbour View Medical Centre', '4.1 km · open 24 hours'),
                    ])
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: NavidColors.line),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Symbols.local_hospital_rounded,
                              size: 24,
                              color: NavidColors.danger,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: jakarta(
                                      14,
                                      FontWeight.w700,
                                      color: NavidColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    detail,
                                    style: jakarta(
                                      12,
                                      FontWeight.w500,
                                      color: NavidColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Material(
                              color: NavidColors.mint,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => showDemoNote(
                                  context,
                                  'Maps are not connected in the demo.',
                                ),
                                child: Tooltip(
                                  message: 'Directions to $name',
                                  child: const SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Icon(
                                      Symbols.directions_rounded,
                                      size: 22,
                                      color: NavidColors.forest,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NavidColors.forest,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Symbols.medical_information_rounded,
                            size: 22,
                            color: NavidColors.lime,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Show this to the medical team',
                              style: jakarta(
                                15,
                                FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      for (final (k, v) in const [
                        ('Name', '$patientName · 46 F'),
                        ('Allergy', 'Penicillin'),
                        ('Medicines', 'Amlodipine 5 mg, Atorvastatin 20 mg'),
                        ('Blood group', 'O+'),
                      ]) ...[
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              k,
                              style: jakarta(
                                13,
                                FontWeight.w500,
                                color: NavidColors.limeSoft,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                v,
                                textAlign: TextAlign.right,
                                style: jakarta(
                                  13,
                                  FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _Card(
                  children: [
                    Semantics(
                      header: true,
                      child: Text('While you wait for help', style: h2),
                    ),
                    for (final tip in const [
                      'Stay where you are and keep this phone with you.',
                      'If you’re alone, unlock the door so help can get in.',
                      'Don’t drive yourself.',
                      'Keep your medicines nearby to show the team.',
                    ]) ...[
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Symbols.check_circle_rounded,
                            size: 20,
                            color: NavidColors.green,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tip,
                              style: jakarta(
                                14,
                                FontWeight.w500,
                                color: NavidColors.ink,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NavidColors.mint,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Symbols.volunteer_activism_rounded,
                        size: 26,
                        color: NavidColors.green,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Thinking about harming yourself?', style: h2),
                            const SizedBox(height: 4),
                            Text(
                              'You don’t have to face this alone. Call 112 and '
                              'ask for urgent mental health help. It’s free, '
                              'private and open day and night.',
                              style: jakarta(
                                13,
                                FontWeight.w500,
                                color: NavidColors.ink,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: NavidColors.muted,
                      minimumSize: const Size(0, 44),
                      textStyle: jakarta(14, FontWeight.w700),
                    ),
                    onPressed: () => context.go('/home'),
                    child: const Text('I’m safe now · back to home'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      boxShadow: NavidColors.cardShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 24, color: NavidColors.forest),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: jakarta(
                    14,
                    FontWeight.w700,
                    color: NavidColors.forest,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
