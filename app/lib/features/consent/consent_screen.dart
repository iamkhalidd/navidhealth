import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// Asked before the first consult: what video care can do, and the
/// patient's recording and notes choices.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key});

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  late final AppState _app = AppScope.read(context);
  late bool _record = _app.recordConsults;
  late bool _ai = _app.aiNotes;
  late bool _share = _app.shareWithGp;
  bool _agreed = false;
  bool _busy = false;

  Future<void> _agree() async {
    setState(() => _busy = true);
    try {
      await _app.agreeToCare(record: _record, ai: _ai, share: _share);
      if (mounted) context.go('/waiting');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: pageBar(
        context,
        eyebrow: 'First consult only · takes 1 minute',
        title: 'Before your consult',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          const _Point(
            icon: Symbols.videocam_rounded,
            title: 'What a video consult can do',
            text:
                'Your doctor can assess, advise, prescribe and refer you. '
                'Some problems need a physical exam. If so, your doctor will '
                'tell you where to go.',
          ),
          const SizedBox(height: 10),
          const _Point(
            icon: Symbols.emergency_rounded,
            title: 'Not for emergencies',
            text:
                'If you feel worse during the call, tell your doctor straight '
                'away or call 112.',
            danger: true,
          ),
          const SizedBox(height: 10),
          const _Point(
            icon: Symbols.lock_rounded,
            title: 'Your privacy',
            text:
                'Calls are encrypted. Only your care team can see your '
                'records, as required by the Nigeria Data Protection Act 2023.',
          ),
          const SizedBox(height: 24),
          const SectionTitle('Your choices'),
          Text('Change anytime in Profile.', style: text.bodySmall),
          const SizedBox(height: 10),
          RowsCard(
            children: [
              SwitchRow(
                title: 'Record this consult',
                detail:
                    'Saved to your records for 30 days. Off unless you turn '
                    'it on.',
                value: _record,
                onChanged: (v) => setState(() => _record = v),
              ),
              SwitchRow(
                title: 'Let AI take notes for the doctor',
                detail:
                    'Navid Assist drafts the notes. Your doctor checks every '
                    'word. Audio is deleted after. Off unless you turn it on.',
                value: _ai,
                onChanged: (v) => setState(() => _ai = v),
              ),
              SwitchRow(
                title: 'Send notes to my usual doctor',
                detail: 'Dr. Kemi Adeyemi gets a copy of the visit summary.',
                value: _share,
                onChanged: (v) => setState(() => _share = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Material(
            color: NavidColors.mint,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: CheckboxListTile(
              value: _agreed,
              onChanged: (v) => setState(() => _agreed = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: NavidColors.forest,
              title: Text(
                'I understand the points above and agree to receive care by '
                'video.',
                style: jakarta(14, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => showDemoNote(
                context,
                'The full consent form is not in the demo.',
              ),
              child: const Text('Read the full consent form'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          FilledButton(
            onPressed: _agreed && !_busy ? _agree : null,
            child: Text(
              _busy
                  ? 'Saving…'
                  : _agreed
                  ? 'Agree & join waiting room'
                  : 'Tick the box to continue',
            ),
          ),
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({
    required this.icon,
    required this.title,
    required this.text,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(
            icon,
            size: 44,
            color: danger ? NavidColors.dangerSoft : NavidColors.mint,
            iconColor: danger ? NavidColors.danger : NavidColors.forest,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: jakarta(
                    15,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  text,
                  style: jakarta(
                    13,
                    FontWeight.w500,
                    color: NavidColors.muted,
                    height: 1.5,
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
