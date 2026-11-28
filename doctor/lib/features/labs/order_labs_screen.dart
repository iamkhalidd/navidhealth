import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/labs_data.dart';

/// Order tests at a partner lab or by home collection. The patient gets
/// a one-time code by SMS; results come back to the doctor's Inbox.
class OrderLabsScreen extends StatefulWidget {
  const OrderLabsScreen({super.key, required this.consultId});
  final String consultId;

  @override
  State<OrderLabsScreen> createState() => _OrderLabsScreenState();
}

class _OrderLabsScreenState extends State<OrderLabsScreen> {
  final Set<String> _picked = {};
  String? _lab;
  bool _urgent = false;
  LabOrder? _sent;
  bool _sending = false;
  String? _sendError;
  late DoctorState _app;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _app = AppScope.read(context);
    if (!_app.isDemo && _app.liveLabTests == null) {
      Future.microtask(_app.loadLabCatalog);
    }
  }

  /// The catalogue: the server's when live, the demo list otherwise.
  List<LabTest> get _catalog =>
      _app.isDemo ? labTests : (_app.liveLabTests ?? const []);
  List<Lab> get _labs => _app.isDemo ? labs : (_app.liveLabs ?? const []);

  Lab? get _labPicked {
    final all = _labs;
    if (all.isEmpty) return null;
    return all.where((l) => l.id == _lab).firstOrNull ?? all.first;
  }

  List<LabTest> get _tests => [
    for (final t in _catalog)
      if (_picked.contains(t.id)) t,
  ];

  bool get _homeOk => _tests.every((t) => t.homeOk);

  void _toggle(String id, bool on) => setState(() {
    on ? _picked.add(id) : _picked.remove(id);
    _sendError = null;
    if (!_homeOk && (_labPicked?.home ?? false)) _lab = _labs.first.id;
  });

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/d/consult/${widget.consultId}/note');
    }
  }

  Future<void> _send() async {
    final lab = _labPicked;
    if (_picked.isEmpty || lab == null) return;
    if (_app.isDemo) {
      final order = _app.sendLabOrder(
        widget.consultId,
        _picked.toList(),
        labId: lab.id,
        urgent: _urgent,
      );
      setState(() => _sent = order);
      return;
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final order = await _app.orderLabsLive(
        widget.consultId,
        _tests,
        lab: lab,
        urgent: _urgent,
      );
      if (mounted) setState(() => _sent = order);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _sendError = e.message);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: _content(context),
  );

  Widget _content(BuildContext context) {
    final app = AppScope.of(context);
    final c = app.consults.where((c) => c.id == widget.consultId).firstOrNull;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(
            'We couldn’t find that consult.',
            style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
          ),
        ),
      );
    }
    final p = c.patient;
    final sent = _sent;
    if (sent != null) {
      return _SentView(order: sent, firstName: p.firstName, onDone: _back);
    }

    final live = !app.isDemo;
    if (live && app.liveLabTests == null) {
      return _CatalogLoading(
        error: app.labCatalogError,
        onBack: _back,
        onRetry: app.loadLabCatalog,
      );
    }
    final catalog = _catalog;
    final allLabs = _labs;
    final suggested = live
        ? const <String>[]
        : suggestedTests[c.id] ?? const <String>[];
    final missing = suggested.where((id) => !_picked.contains(id)).toList();
    final tests = _tests;
    final lab = _labPicked;
    final total = tests.fold(lab?.fee ?? 0, (sum, t) => sum + t.price);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 20, 24),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: _back,
                  tooltip: 'Back',
                  icon: const Icon(Symbols.arrow_back_rounded),
                  color: NavidColors.forest,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.nameAge,
                        style: jakarta(
                          12,
                          FontWeight.w600,
                          color: NavidColors.muted,
                        ),
                      ),
                      Semantics(
                        header: true,
                        child: Text(
                          'Order tests',
                          style: jakarta(
                            20,
                            FontWeight.w600,
                            color: NavidColors.forest,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (missing.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _SuggestBanner(
                      names: suggested.map((id) => labTestById(id).name),
                      onAdd: () => setState(() => _picked.addAll(suggested)),
                    ),
                  ],
                  for (final s in Sample.values.where(
                    (s) => catalog.any((t) => t.sample == s),
                  )) ...[
                    const SizedBox(height: 18),
                    _Label(s.label),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (final (i, t)
                              in catalog
                                  .where((t) => t.sample == s)
                                  .indexed) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                              ),
                            _TestRow(
                              test: t,
                              picked: _picked.contains(t.id),
                              suggested: suggested.contains(t.id),
                              onChanged: (on) => _toggle(t.id, on),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  _Label('Where'),
                  if (allLabs.isEmpty)
                    Text(
                      'No partner lab is taking orders right now.',
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    )
                  else
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: RadioGroup<String>(
                        groupValue: lab?.id,
                        onChanged: (v) => setState(() => _lab = v!),
                        child: Column(
                          children: [
                            for (final (i, l) in allLabs.indexed) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                ),
                              RadioListTile<String>(
                                value: l.id,
                                enabled: !l.home || _homeOk,
                                activeColor: NavidColors.forest,
                                title: Text(
                                  l.fee > 0
                                      ? '${l.name} · +${naira(l.fee)}'
                                      : l.name,
                                  style: jakarta(
                                    14,
                                    FontWeight.w600,
                                    color: !l.home || _homeOk
                                        ? NavidColors.forest
                                        : NavidColors.faint,
                                  ),
                                ),
                                subtitle: Text(
                                  l.home && !_homeOk
                                      ? 'Heart tests need a lab visit'
                                      : l.detail,
                                  style: jakarta(
                                    12,
                                    FontWeight.w500,
                                    color: NavidColors.muted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  _Label('Priority'),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Routine')),
                      ButtonSegment(
                        value: true,
                        label: Text('Urgent'),
                        icon: Icon(Symbols.bolt_rounded),
                      ),
                    ],
                    selected: {_urgent},
                    onSelectionChanged: (v) =>
                        setState(() => _urgent = v.first),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _urgent
                        ? 'The lab runs these first and calls you about '
                              'anything critical.'
                        : 'Results come back to your Inbox.',
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _SendBar(
        count: tests.length,
        total: total,
        fasting: tests.any((t) => t.fasting),
        canSend: lab != null && !_sending,
        busy: _sending,
        error: _sendError,
        onSend: _send,
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        text.toUpperCase(),
        style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
      ),
    ),
  );
}

class _SuggestBanner extends StatelessWidget {
  const _SuggestBanner({required this.names, required this.onAdd});
  final Iterable<String> names;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
    decoration: BoxDecoration(
      color: NavidColors.mint,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        const Icon(
          Symbols.auto_awesome_rounded,
          size: 20,
          color: NavidColors.greenDark,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'AI draft suggests: ${names.join(', ')}. Check before ordering.',
            style: jakarta(13, FontWeight.w600, color: NavidColors.forest),
          ),
        ),
        TextButton(onPressed: onAdd, child: const Text('Add all')),
      ],
    ),
  );
}

class _TestRow extends StatelessWidget {
  const _TestRow({
    required this.test,
    required this.picked,
    required this.suggested,
    required this.onChanged,
  });

  final LabTest test;
  final bool picked;
  final bool suggested;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = test;
    final facts = [
      naira(t.price),
      t.turnaround,
      if (t.fasting) 'Fasting',
    ].join(' · ');
    return CheckboxListTile(
      value: picked,
      onChanged: (v) => onChanged(v ?? false),
      activeColor: NavidColors.forest,
      controlAffinity: ListTileControlAffinity.leading,
      title: Row(
        children: [
          Flexible(
            child: Text(
              t.name,
              style: jakarta(14, FontWeight.w600, color: NavidColors.forest),
            ),
          ),
          if (suggested) ...[const SizedBox(width: 6), const Tag('Suggested')],
        ],
      ),
      subtitle: Text(
        facts,
        style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
      ),
    );
  }
}

class _CatalogLoading extends StatelessWidget {
  const _CatalogLoading({
    required this.error,
    required this.onBack,
    required this.onRetry,
  });
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        onPressed: onBack,
        tooltip: 'Back',
        icon: const Icon(Symbols.arrow_back_rounded),
      ),
    ),
    body: Center(
      child: error == null
          ? const CircularProgressIndicator()
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Couldn’t load the tests',
                    style: jakarta(
                      16,
                      FontWeight.w600,
                      color: NavidColors.forest,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: jakarta(
                      13,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
    ),
  );
}

class _SendBar extends StatelessWidget {
  const _SendBar({
    required this.count,
    required this.total,
    required this.fasting,
    required this.onSend,
    this.canSend = true,
    this.busy = false,
    this.error,
  });

  final int count;
  final int total;
  final bool fasting;
  final VoidCallback onSend;
  final bool canSend;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final hint = error != null
        ? error!
        : count == 0
        ? 'Pick at least one test'
        : [
            '$count ${count == 1 ? 'test' : 'tests'} · ${naira(total)}',
            if (fasting) 'fasting needed',
          ].join(' · ');
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: jakarta(
                    12,
                    error == null ? FontWeight.w500 : FontWeight.w600,
                    color: error == null
                        ? NavidColors.muted
                        : NavidColors.danger,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: count > 0 && canSend ? onSend : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                icon: const Icon(Symbols.send_rounded),
                label: Text(busy ? 'Sending…' : 'Send lab order'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SentView extends StatelessWidget {
  const _SentView({
    required this.order,
    required this.firstName,
    required this.onDone,
  });

  final LabOrder order;
  final String firstName;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final steps = [
      '$firstName gets the code by SMS',
      o.lab.home
          ? 'A nurse visits tomorrow morning to take samples'
          : 'Show the code at ${o.lab.name}',
      if (o.fasting) 'Fasting: nothing but water for 10 hours before',
      'Total ${naira(o.total)}, paid by $firstName',
      o.urgent
          ? 'Urgent · the lab calls you about anything critical'
          : 'Results come back to your Inbox',
    ];
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          children: [
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: NavidColors.mint,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Symbols.check_rounded,
                  size: 32,
                  color: NavidColors.greenDark,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                'Lab order sent',
                textAlign: TextAlign.center,
                style: jakarta(20, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              o.names,
              textAlign: TextAlign.center,
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Column(
                  children: [
                    Text(
                      'ORDER CODE',
                      style: jakarta(
                        11,
                        FontWeight.w600,
                        color: NavidColors.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      o.code,
                      style: jakarta(
                        24,
                        FontWeight.w600,
                        color: NavidColors.forest,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final line in steps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Symbols.check_circle_rounded,
                      size: 18,
                      color: NavidColors.greenDark,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        line,
                        style: jakarta(
                          13,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onDone,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
