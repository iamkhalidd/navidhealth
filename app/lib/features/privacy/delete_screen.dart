import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// The code the demo "sends". Not a real verification.
const demoDeleteCode = '481903';

enum _Step { facts, code, done }

/// Close the account. Nothing is removed for 30 days, and it can be undone.
class DeleteScreen extends StatefulWidget {
  const DeleteScreen({super.key});

  @override
  State<DeleteScreen> createState() => _DeleteScreenState();
}

class _DeleteScreenState extends State<DeleteScreen> {
  late _Step _step = AppScope.read(context).deletionPending
      ? _Step.done
      : _Step.facts;
  final _code = TextEditingController();
  String? _error;
  late final bool _live = !AppScope.read(context).isDemo;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_live) _load();
  }

  Future<void> _load() async {
    try {
      final d = await AppScope.read(context).loadDeletion();
      if (mounted && d.pending) setState(() => _step = _Step.done);
    } on ApiException catch (e) {
      if (mounted) _say(e.message);
    }
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } on ApiException catch (e) {
      if (mounted) _say(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() => _run(() async {
    await AppScope.read(context).sendDeleteCode();
    if (mounted) setState(() => _step = _Step.code);
  });

  Future<void> _confirmLive() async {
    setState(() => _busy = true);
    try {
      await AppScope.read(context).confirmDeletion(_code.text);
      if (mounted) setState(() => _step = _Step.done);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undoLive() => _run(() async {
    await AppScope.read(context).keepAccount();
    if (!mounted) return;
    showDemoNote(context, 'Your account is staying open.');
    leavePage(context, fallback: '/profile');
  });

  /// The facts from the server, in the same rows as the demo.
  List<(IconData, String, String)> _liveFacts(Deletion? d) => [
    (
      Symbols.lock_clock_rounded,
      'You can’t sign in after 30 days',
      'Until then you can sign in and cancel this.',
    ),
    if (d != null && d.upcomingVisits.isNotEmpty)
      (
        Symbols.event_busy_rounded,
        '${d.upcomingVisits.length} booking'
            '${d.upcomingVisits.length == 1 ? '' : 's'} will be cancelled',
        'With ${d.upcomingVisits.join(', ')}. Unused fees are refunded '
            'within 5 days.',
      ),
    if (d != null && d.childrenClosing.isNotEmpty)
      (
        Symbols.family_restroom_rounded,
        'Family profiles',
        '${d.childrenClosing.join(', ')} close too, unless another guardian '
            'takes over.',
      ),
    (
      Symbols.gavel_rounded,
      'Some medical records are kept by law',
      d != null && d.weKeep.isNotEmpty
          ? '${d.weKeep.join(', ')}. Locked and unused, then deleted.'
          : 'Signed notes and prescriptions are kept for a retention '
                'period, locked and unused, then deleted.',
    ),
    (
      Symbols.delete_rounded,
      'Everything else is deleted',
      d != null && d.weRemove.isNotEmpty
          ? '${d.weRemove.join(', ')}.'
          : 'Messages, readings, settings and payment cards.',
    ),
  ];

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_code.text != demoDeleteCode) {
      setState(() => _error = 'That code didn’t match. Check the SMS.');
      return;
    }
    AppScope.read(context).requestDeletion();
    setState(() => _step = _Step.done);
  }

  void _undo() {
    AppScope.read(context).undoDeletion();
    showDemoNote(context, 'Your account is staying open.');
    leavePage(context, fallback: '/profile');
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final app = AppScope.of(context);
    final closeOn = app.deletion?.closeOn;
    final closeLabel = _live
        ? (closeOn == null ? 'in 30 days' : 'on ${shortDay(closeOn)}')
        : 'on 25 Dec';
    final danger = FilledButton.styleFrom(
      backgroundColor: NavidColors.danger,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(56),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    );
    return Scaffold(
      appBar: pageBar(
        context,
        title: 'Delete my account',
        fallback: '/privacy',
      ),
      body: switch (_step) {
        _Step.facts => ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 10, 0, 2),
                    child: Semantics(
                      header: true,
                      child: Text(
                        'What happens',
                        style: jakarta(
                          14,
                          FontWeight.w800,
                          color: NavidColors.forest,
                        ),
                      ),
                    ),
                  ),
                  for (final (icon, title, detail)
                      in _live
                          ? _liveFacts(app.deletion)
                          : const [
                              (
                                Symbols.lock_clock_rounded,
                                'You can’t sign in after 30 days',
                                'Until 25 Dec you can sign in and cancel this.',
                              ),
                              (
                                Symbols.event_busy_rounded,
                                '1 booking will be cancelled',
                                'Follow-up with Dr. Bello on 9 Dec. Unused fees are '
                                    'refunded within 5 days.',
                              ),
                              (
                                Symbols.family_restroom_rounded,
                                'Family profiles',
                                'Chidi’s profile moves to another guardian or closes too. '
                                    'Ngozi keeps her own records.',
                              ),
                              (
                                Symbols.gavel_rounded,
                                'Some medical records are kept by law',
                                'Signed notes and prescriptions are kept for a retention '
                                    'period, locked and unused, then deleted.',
                              ),
                              (
                                Symbols.delete_rounded,
                                'Everything else is deleted',
                                'Messages, readings, settings and payment cards.',
                              ),
                            ])
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: NavidColors.line),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            icon,
                            size: 22,
                            color:
                                icon == Symbols.family_restroom_rounded ||
                                    icon == Symbols.gavel_rounded
                                ? NavidColors.warn
                                : NavidColors.danger,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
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
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Material(
              color: NavidColors.mint,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => context.push('/export'),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Symbols.download_rounded,
                        size: 20,
                        color: NavidColors.forest,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Download your data first',
                          style: jakarta(
                            13,
                            FontWeight.w700,
                            color: NavidColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        _Step.code => ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Text(
              'We sent a 6-digit code to ${app.phoneMasked}. Enter it to '
              'confirm it’s really you.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              autofocus: true,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() => _error = null),
              textAlign: TextAlign.center,
              style: jakarta(
                26,
                FontWeight.w600,
                color: NavidColors.forest,
              ).copyWith(letterSpacing: 10),
              decoration: InputDecoration(
                labelText: '6-digit code',
                counterText: '',
                errorText: _error,
              ),
            ),
            if (!_live)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() {
                    _code.text = demoDeleteCode;
                    _error = null;
                  }),
                  child: const Text('Fill code (demo)'),
                ),
              ),
          ],
        ),
        _Step.done => DoneView(
          mark: const DoneMark(
            icon: Symbols.schedule_rounded,
            color: NavidColors.dangerSoft,
            iconColor: NavidColors.danger,
          ),
          title: 'Your account closes $closeLabel',
          message:
              'Until then you can sign in and undo this. After that, your '
              'account is gone. We’ll text you a reminder 3 days before.',
        ),
      },
      bottomNavigationBar: BottomBar(
        children: [
          switch (_step) {
            _Step.facts => FilledButton(
              style: danger,
              onPressed: _busy
                  ? null
                  : _live
                  ? _sendCode
                  : () => setState(() => _step = _Step.code),
              child: const Text('Continue'),
            ),
            _Step.code => FilledButton(
              style: danger,
              onPressed: _code.text.length == 6 && !_busy
                  ? (_live ? _confirmLive : _confirm)
                  : null,
              child: Text(
                _code.text.length == 6 ? 'Delete my account' : 'Enter the code',
              ),
            ),
            _Step.done => OutlinedButton(
              onPressed: _busy ? null : (_live ? _undoLive : _undo),
              child: const Text('Undo, keep my account'),
            ),
          },
          if (_step == _Step.done)
            FilledButton(
              onPressed: () => context.go('/home'),
              child: const Text('Back to home'),
            ),
        ],
      ),
    );
  }
}
