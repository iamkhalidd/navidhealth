import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/page.dart';

/// How and when Navid reminds the patient about consults and medicines.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  final _channels = <String>{'sms', 'whatsapp', 'app'};
  bool _dayBefore = true;
  bool _hourBefore = true;
  bool _quarterBefore = true;
  bool _medicine = true;
  String _medTime = '7 AM';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: pageBar(context, title: 'Reminders', fallback: '/profile'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Semantics(
            header: true,
            child: Text(
              'How should we remind you?',
              style: jakarta(16, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Pick one or more. SMS works without data.',
            style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
          ),
          const SizedBox(height: 10),
          GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: 104,
            ),
            children: [
              for (final (id, icon, title, detail) in const [
                ('sms', Symbols.sms_rounded, 'SMS', 'No data needed'),
                (
                  'whatsapp',
                  Symbols.chat_rounded,
                  'WhatsApp',
                  'Uses a little data',
                ),
                (
                  'app',
                  Symbols.notifications_rounded,
                  'App alerts',
                  'On this phone',
                ),
                (
                  'voice',
                  Symbols.call_rounded,
                  'Voice call',
                  'We ring you · 15 min before',
                ),
              ])
                _Channel(
                  icon: icon,
                  title: title,
                  detail: detail,
                  on: _channels.contains(id),
                  onTap: () => setState(
                    () => _channels.contains(id)
                        ? _channels.remove(id)
                        : _channels.add(id),
                  ),
                ),
            ],
          ),
          if (_channels.isEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: NavidColors.dangerSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(
                    Symbols.error_rounded,
                    size: 18,
                    color: NavidColors.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pick at least one so you don’t miss a consult.',
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Phone number for SMS, WhatsApp and calls',
            style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
          ),
          const SizedBox(height: 8),
          Container(
            height: 52,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFDCE3D6)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: NavidColors.bg,
                    border: Border(right: BorderSide(color: Color(0xFFDCE3D6))),
                  ),
                  child: Text(
                    'NG +234',
                    style: jakarta(
                      15,
                      FontWeight.w700,
                      color: NavidColors.forest,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    patientPhone.replaceFirst('+234 ', ''),
                    style: jakarta(16, FontWeight.w500, color: NavidColors.ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Symbols.verified_rounded,
                size: 14,
                fill: 1,
                color: NavidColors.green,
              ),
              const SizedBox(width: 4),
              Text(
                'Verified',
                style: jakarta(12, FontWeight.w600, color: NavidColors.green),
              ),
            ],
          ),
          const SizedBox(height: 16),
          RowsCard(
            title: 'Before a consult',
            children: [
              SwitchRow(
                title: 'The day before',
                detail: 'At 6 PM',
                value: _dayBefore,
                onChanged: (v) => setState(() => _dayBefore = v),
              ),
              SwitchRow(
                title: '1 hour before',
                detail: 'With a link to the waiting room',
                value: _hourBefore,
                onChanged: (v) => setState(() => _hourBefore = v),
              ),
              SwitchRow(
                title: '15 minutes before',
                detail: 'Time to find a quiet spot',
                value: _quarterBefore,
                onChanged: (v) => setState(() => _quarterBefore = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Symbols.medication_rounded,
                      size: 24,
                      color: NavidColors.forest,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Medicine reminders',
                            style: jakarta(
                              15,
                              FontWeight.w800,
                              color: NavidColors.forest,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Amlodipine 5 mg · every morning',
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: NavidColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _medicine,
                      activeTrackColor: NavidColors.forest,
                      onChanged: (v) => setState(() => _medicine = v),
                    ),
                  ],
                ),
                if (_medicine) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in const ['6 AM', '7 AM', '8 AM', '9 AM'])
                        _TimePill(
                          label: m,
                          on: _medTime == m,
                          onTap: () => setState(() => _medTime = m),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'What the SMS looks like',
            style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Text(
                'Navid: Your consult with Dr. Tunde Bello is today at 2:30 PM. '
                'Open the app or reply 1 to get a call link. Reply STOP to '
                'stop reminders.',
                style: jakarta(
                  14,
                  FontWeight.w500,
                  color: NavidColors.ink,
                  height: 1.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'We never put your health details in a message. Only the time and '
            'the doctor’s name.',
            style: jakarta(
              12,
              FontWeight.w500,
              color: NavidColors.muted,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _Channel extends StatelessWidget {
  const _Channel({
    required this.icon,
    required this.title,
    required this.detail,
    required this.on,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String detail;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    checked: on,
    label: '$title, $detail',
    excludeSemantics: true,
    child: Material(
      color: on ? NavidColors.forest : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: on ? BorderSide.none : const BorderSide(color: Color(0xFFDCE3D6)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 24,
                    color: on ? NavidColors.limeSoft : NavidColors.forest,
                  ),
                  const Spacer(),
                  Icon(
                    Symbols.check_circle_rounded,
                    size: 20,
                    fill: 1,
                    color: on ? NavidColors.lime : Colors.transparent,
                  ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                style: jakarta(
                  14,
                  FontWeight.w800,
                  color: on ? Colors.white : NavidColors.forest,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: jakarta(
                  12,
                  FontWeight.w500,
                  color: on ? NavidColors.limeSoft : NavidColors.muted,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TimePill extends StatelessWidget {
  const _TimePill({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: on,
    button: true,
    child: Material(
      color: on ? NavidColors.forest : Colors.white,
      shape: StadiumBorder(
        side: on ? BorderSide.none : const BorderSide(color: Color(0xFFDCE3D6)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Text(
            label,
            style: jakarta(
              13,
              FontWeight.w700,
              color: on ? Colors.white : NavidColors.forest,
            ),
          ),
        ),
      ),
    ),
  );
}
