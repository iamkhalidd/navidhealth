import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

const _starLabels = [
  'Tap a star',
  'Poor',
  'Not great',
  'Okay',
  'Good',
  'Excellent',
];
const _wentWell = [
  'Listened well',
  'Explained clearly',
  'On time',
  'Good video quality',
  'Felt cared for',
  'Useful advice',
];
const _couldBeBetter = [
  'Felt rushed',
  'Didn’t explain clearly',
  'Started late',
  'Call kept dropping',
  'Wrong advice',
  'Something else',
];

/// Rate the last consult: stars, tags and an optional comment.
class RateScreen extends StatefulWidget {
  const RateScreen({super.key, this.initialStars = 0});
  final int initialStars;

  @override
  State<RateScreen> createState() => _RateScreenState();
}

class _RateScreenState extends State<RateScreen> {
  late int _stars = widget.initialStars.clamp(0, 5);
  final _tags = <String>{};
  final _comment = TextEditingController();
  bool _sent = false;
  bool _busy = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    // The API takes stars and one comment, so the tags lead the comment.
    final comment = [
      if (_tags.isNotEmpty) _tags.join(', '),
      if (_comment.text.trim().isNotEmpty) _comment.text.trim(),
    ].join('. ');
    setState(() => _busy = true);
    try {
      await AppScope.read(context).rateLastConsult(_stars, comment: comment);
      if (mounted) setState(() => _sent = true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'already_rated') return setState(() => _sent = true);
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final consult = AppScope.of(context).lastConsult;
    final doctor = consult?.doctor ?? demoDoctors.first;
    final lastName = doctor.name.split(' ').last;

    if (_sent) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) context.go('/home');
        },
        child: Scaffold(
          body: SafeArea(
            child: DoneView(
              mark: const DoneMark(
                icon: Symbols.task_alt_rounded,
                color: NavidColors.mint,
                iconColor: NavidColors.forest,
              ),
              title: 'Thanks, ${AppScope.of(context).patientFirst}',
              message: 'Your feedback helps us keep care good for everyone.',
            ),
          ),
          bottomNavigationBar: BottomBar(
            children: [
              FilledButton(
                onPressed: () => context.go('/home'),
                child: const Text('Back to home'),
              ),
            ],
          ),
        ),
      );
    }

    final good = _stars >= 4;
    final tags = good ? _wentWell : _couldBeBetter;
    return Scaffold(
      appBar: pageBar(
        context,
        eyebrow: 'Consult with ${doctor.name}',
        title: 'How was your consult?',
        actions: [
          TextButton(
            onPressed: () => context.go('/home'),
            child: const Text('Skip'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var star = 1; star <= 5; star++)
                      SizedBox(
                        width: 52,
                        height: 52,
                        child: IconButton(
                          iconSize: 40,
                          padding: EdgeInsets.zero,
                          tooltip: '$star star${star == 1 ? '' : 's'}',
                          onPressed: () => setState(() {
                            if ((_stars >= 4) != (star >= 4)) _tags.clear();
                            _stars = star;
                          }),
                          icon: Icon(
                            Symbols.star_rounded,
                            fill: star <= _stars ? 1 : 0,
                            weight: star <= _stars ? 600 : 400,
                            color: star <= _stars
                                ? NavidColors.green
                                : NavidColors.faint,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _starLabels[_stars],
                  textAlign: TextAlign.center,
                  style: jakarta(
                    15,
                    FontWeight.w700,
                    color: NavidColors.forest,
                  ),
                ),
              ],
            ),
          ),
          if (_stars > 0) ...[
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                good ? 'What went well?' : 'What could be better?',
                style: jakarta(16, FontWeight.w800, color: NavidColors.forest),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in tags)
                  _TagPill(
                    label: t,
                    on: _tags.contains(t),
                    onTap: () => setState(
                      () => _tags.contains(t) ? _tags.remove(t) : _tags.add(t),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              'Anything else? (optional)',
              style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _comment,
              minLines: 3,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Tell us more'),
            ),
            if (_stars <= 2) ...[
              const SizedBox(height: 16),
              NoteBox(
                tone: NoteTone.warn,
                icon: Symbols.support_agent_rounded,
                title: 'Sorry it didn’t go well',
                text:
                    'Our care team reads every low rating and will contact '
                    'you within 24 hours.',
                action: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => showDemoNote(
                      context,
                      'Reporting is not connected in the demo.',
                    ),
                    child: const Text('Report a problem now'),
                  ),
                ),
              ),
            ],
          ],
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Symbols.visibility_off_rounded,
                size: 16,
                color: NavidColors.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Dr. $lastName sees your rating and comments without your '
                  'name.',
                  style: jakarta(
                    12,
                    FontWeight.w500,
                    color: NavidColors.muted,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          FilledButton(
            onPressed: _stars == 0 || _busy ? null : _send,
            child: Text(_stars == 0 ? 'Tap a star to rate' : 'Send rating'),
          ),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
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
