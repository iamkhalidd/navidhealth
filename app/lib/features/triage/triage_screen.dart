import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tokens.dart';
import '../../widgets/page.dart';

const redFlags = <(IconData, String)>[
  (Symbols.cardiology_rounded, 'Chest pain, pressure or tightness'),
  (
    Symbols.pulmonology_rounded,
    'Struggling to breathe or can’t finish a sentence',
  ),
  (Symbols.neurology_rounded, 'Face drooping, weak arm or slurred speech'),
  (
    Symbols.airline_seat_flat_rounded,
    'Fainted, very confused, or had a seizure',
  ),
  (Symbols.water_drop_rounded, 'Heavy bleeding that won’t stop'),
  (
    Symbols.sentiment_stressed_rounded,
    'Swelling of the lips, tongue or throat',
  ),
  (
    Symbols.pregnant_woman_rounded,
    'Pregnant with bleeding, severe pain or fewer baby movements',
  ),
  (
    Symbols.psychology_alt_rounded,
    'Thoughts of ending your life or harming yourself',
  ),
];

const triageReasons = [
  'Fever',
  'Cough or cold',
  'Blood pressure',
  'Skin or rash',
  'Stomach',
  'Follow-up',
  'Something else',
];

/// Safety check before booking. Any red flag sends the patient to
/// emergency help instead of a video consult.
class TriageScreen extends StatefulWidget {
  const TriageScreen({super.key, this.doctorId});

  /// The doctor picked on Find. Null goes to the doctor list after.
  final String? doctorId;

  @override
  State<TriageScreen> createState() => _TriageScreenState();
}

class _TriageScreenState extends State<TriageScreen> {
  bool _forMe = true;
  final _flags = <int>{};
  String? _reason;

  void _continue() {
    final id = widget.doctorId;
    context.push(id == null ? '/doctors' : '/book/$id');
  }

  @override
  Widget build(BuildContext context) {
    final flagged = _flags.isNotEmpty;
    return Scaffold(
      appBar: pageBar(
        context,
        eyebrow: 'Step 1 of 3 · Safety check',
        title: 'Before we book',
        fallback: '/doctors',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFE1E7DB),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                for (final (v, label) in const [
                  (true, 'For me'),
                  (false, 'For someone else'),
                ])
                  Expanded(
                    child: Semantics(
                      selected: _forMe == v,
                      button: true,
                      child: Material(
                        color: _forMe == v ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _forMe = v),
                          child: SizedBox(
                            height: 40,
                            child: Center(
                              child: Text(
                                label,
                                style: jakarta(
                                  14,
                                  FontWeight.w700,
                                  color: _forMe == v
                                      ? NavidColors.forest
                                      : NavidColors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              _forMe
                  ? 'Do you have any of these right now?'
                  : 'Do they have any of these right now?',
              style: display(17, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'If yes, a video consult is not safe. We will help you get '
            'emergency care straight away.',
            style: jakarta(
              13,
              FontWeight.w500,
              color: NavidColors.muted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          for (final (i, (icon, label)) in redFlags.indexed) ...[
            _FlagRow(
              icon: icon,
              label: label,
              on: _flags.contains(i),
              onTap: () => setState(
                () => _flags.contains(i) ? _flags.remove(i) : _flags.add(i),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (!flagged) ...[
            const SizedBox(height: 6),
            Semantics(
              header: true,
              child: Text(
                'What’s the main reason?',
                style: display(17, FontWeight.w800, color: NavidColors.forest),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in triageReasons)
                  Semantics(
                    selected: _reason == r,
                    button: true,
                    child: Material(
                      color: _reason == r ? NavidColors.forest : Colors.white,
                      shape: StadiumBorder(
                        side: _reason == r
                            ? BorderSide.none
                            : const BorderSide(color: Color(0xFFDCE3D6)),
                      ),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () =>
                            setState(() => _reason = _reason == r ? null : r),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Text(
                            r,
                            style: jakarta(
                              13,
                              FontWeight.w700,
                              color: _reason == r
                                  ? Colors.white
                                  : NavidColors.forest,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          if (flagged)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: NavidColors.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => context.push('/emergency'),
              icon: const Icon(Symbols.emergency_rounded),
              label: const Text('Get emergency help now'),
            )
          else
            FilledButton(
              onPressed: _reason == null ? null : _continue,
              child: Text(
                _reason == null
                    ? 'Choose a reason to continue'
                    : 'None of these · continue',
              ),
            ),
        ],
      ),
    );
  }
}

class _FlagRow extends StatelessWidget {
  const _FlagRow({
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: on,
    child: Material(
      color: on ? NavidColors.dangerSoft : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: on
            ? const BorderSide(color: NavidColors.dangerBright, width: 1.5)
            : const BorderSide(color: NavidColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                icon,
                size: 24,
                color: on ? NavidColors.danger : NavidColors.forest,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: jakarta(
                    14,
                    FontWeight.w600,
                    color: NavidColors.ink,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: on ? NavidColors.danger : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: on
                      ? null
                      : Border.all(color: const Color(0xFFDCE3D6), width: 2),
                ),
                child: Icon(
                  Symbols.check_rounded,
                  size: 18,
                  color: on ? Colors.white : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
