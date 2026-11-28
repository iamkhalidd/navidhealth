import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';
import '../../data/rx_data.dart';

/// Prescribe with safety checks. An allergy match, a controlled medicine
/// or a dose above the maximum is a hard stop; an interaction needs a
/// reason, which is saved to the record.
class PrescribeScreen extends StatefulWidget {
  const PrescribeScreen({super.key, required this.consultId});
  final String consultId;

  @override
  State<PrescribeScreen> createState() => _PrescribeScreenState();
}

class _PrescribeScreenState extends State<PrescribeScreen> {
  Drug? _drug;
  int _dose = 0;
  String? _reason;
  Prescription? _sent;
  final _search = TextEditingController();

  // Live: the catalogue search and the server's checks.
  List<Drug> _found = const [];
  bool _searching = false;
  String? _searchError;
  Timer? _searchTimer;
  int _searchSeq = 0;
  RxCheck? _liveCheck;
  String? _checkError;
  int _checkSeq = 0;
  int _times = 1;
  int _days = 7;
  bool _sending = false;
  String? _sendError;

  /// The doctor chose to override an allergy stop with a reason.
  bool _overriding = false;

  bool get _live => !AppScope.read(context).isDemo;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _pickDrug(Drug d) {
    setState(() {
      _drug = d;
      _dose = 0;
      _reason = null;
      _overriding = false;
    });
    _runCheck();
  }

  void _onSearch(String q) {
    setState(() {});
    if (!_live) return;
    _searchTimer?.cancel();
    final query = q.trim();
    if (query.isEmpty) {
      _searchSeq++;
      setState(() {
        _found = const [];
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() => _searching = true);
    _searchTimer = Timer(const Duration(milliseconds: 300), () async {
      final seq = ++_searchSeq;
      try {
        final found = await AppScope.read(context).searchDrugs(query);
        if (!mounted || seq != _searchSeq) return;
        setState(() {
          _found = [
            for (final d in found)
              if (d.doses.isNotEmpty) d,
          ];
          _searchError = null;
          _searching = false;
        });
      } on n.ApiException catch (e) {
        if (!mounted || seq != _searchSeq) return;
        setState(() {
          _searchError = e.message;
          _searching = false;
        });
      }
    });
  }

  /// Live: asks the server to check the medicine as it stands now.
  Future<void> _runCheck() async {
    final drug = _drug;
    if (!_live || drug == null) return;
    final seq = ++_checkSeq;
    setState(() {
      _liveCheck = null;
      _checkError = null;
      _sendError = null;
    });
    try {
      final r = await AppScope.read(
        context,
      ).checkRxLive(widget.consultId, drug, drug.doses[_dose], _times, _days);
      if (mounted && seq == _checkSeq) setState(() => _liveCheck = r);
    } on n.ApiException catch (e) {
      if (mounted && seq == _checkSeq) setState(() => _checkError = e.message);
    }
  }

  Future<void> _sendLive(Drug drug, Dose dose, String? reason) async {
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final rx = await AppScope.read(context).signRxLive(
        widget.consultId,
        drug,
        dose,
        _times,
        _days,
        overrideReason: reason,
      );
      if (mounted) setState(() => _sent = rx);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _sendError = e.message);
    }
    if (mounted) setState(() => _sending = false);
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/d/consult/${widget.consultId}/note');
    }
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
    final live = !app.isDemo;
    final chart = app.chartOf(p.id);
    final current = chart.medicines;

    final sent = _sent;
    if (sent != null) {
      return _SentView(rx: sent, firstName: p.firstName, onBack: _back);
    }

    final drug = _drug;
    final dose = drug?.doses[_dose];
    final check = drug == null
        ? null
        : live
        ? _liveCheck
        : checkPrescription(
            drug: drug,
            dose: dose!,
            patient: p,
            current: current,
          );
    final q = _search.text.trim().toLowerCase();
    final shown = live
        ? _found
        : formulary
              .where(
                (d) =>
                    q.isEmpty ||
                    d.name.toLowerCase().contains(q) ||
                    d.kind.toLowerCase().contains(q),
              )
              .toList();
    // An allergy is the only stop: offer safer medicines of the same class,
    // or an override the doctor has to justify.
    final stops = check == null
        ? const <SafetyCheck>[]
        : check.checks.where((c) => c.tone == CheckTone.stop).toList();
    final allergyOnly =
        check?.level == RxLevel.stop &&
        stops.length == 1 &&
        stops.first.title.startsWith('Allergy');
    final level = allergyOnly && _overriding ? RxLevel.warn : check?.level;
    bool allergicTo(Drug d) =>
        d.allergyGroup != null &&
        p.allergies.any(
          (a) => a.toLowerCase() == d.allergyGroup!.toLowerCase(),
        );
    final cls = drug?.kind.split(' ').last.toLowerCase();
    final alternatives = !allergyOnly
        ? const <Drug>[]
        : (live ? _found : formulary)
              .where(
                (d) =>
                    d.id != drug!.id &&
                    d.kind.split(' ').last.toLowerCase() == cls &&
                    !allergicTo(d),
              )
              .toList();
    final emptyText = !live
        ? 'No medicine matches. Try the generic name.'
        : _searchError ??
              (q.isEmpty
                  ? 'Type a medicine name to search.'
                  : _searching
                  ? 'Searching…'
                  : 'No medicine matches. Try the generic name.');

    return Scaffold(
      backgroundColor: NavidColors.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Row(
              children: [
                SquareIconButton(
                  tooltip: 'Back',
                  icon: Symbols.arrow_back_rounded,
                  onPressed: _back,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.nameAge,
                        style: jakarta(
                          12,
                          FontWeight.w700,
                          color: NavidColors.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Semantics(
                        header: true,
                        child: Text(
                          'Prescribe',
                          style: display(
                            20,
                            FontWeight.w800,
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
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 14),
                  _PatientFacts(
                    patient: p,
                    current: current,
                    shared: !live || chart.medicinesShared,
                  ),
                  const SizedBox(height: 16),
                  _Label('MEDICINE · tap one to see each check'),
                  TextField(
                    controller: _search,
                    onChanged: _onSearch,
                    decoration: InputDecoration(
                      hintText: 'Search medicines',
                      filled: true,
                      fillColor: Colors.white,
                      prefixIcon: const Icon(Symbols.search_rounded),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Symbols.close_rounded),
                              onPressed: () {
                                _search.clear();
                                _onSearch('');
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (shown.isEmpty)
                    Text(
                      emptyText,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    )
                  else
                    _DrugGrid(drugs: shown, selected: drug, onPick: _pickDrug),
                  if (drug != null) ...[
                    const SizedBox(height: 16),
                    _DoseCard(
                      drug: drug,
                      selected: _dose,
                      onPick: (i) {
                        setState(() {
                          _dose = i;
                          _reason = null;
                          _overriding = false;
                        });
                        _runCheck();
                      },
                    ),
                    if (live) ...[
                      const SizedBox(height: 12),
                      _Regimen(
                        times: _times,
                        days: _days,
                        kind: drug.kind,
                        onTimes: (t) {
                          setState(() => _times = t);
                          _runCheck();
                        },
                        onDays: (d) {
                          setState(() => _days = d);
                          _runCheck();
                        },
                      ),
                    ],
                    const SizedBox(height: 14),
                    Semantics(
                      liveRegion: true,
                      label: 'Safety checks',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (check == null)
                            _CheckRow(
                              check: _checkError == null
                                  ? const SafetyCheck(
                                      CheckTone.info,
                                      'Running safety checks…',
                                      'Allergies, interactions and dose limits.',
                                    )
                                  : SafetyCheck(
                                      CheckTone.stop,
                                      'Checks didn’t run',
                                      _checkError!,
                                    ),
                            )
                          else
                            for (final ch in check.checks) ...[
                              _CheckRow(check: ch),
                              const SizedBox(height: 8),
                            ],
                        ],
                      ),
                    ),
                    if (_checkError != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _runCheck,
                          child: const Text('Try again'),
                        ),
                      ),
                    if (allergyOnly && !_overriding) ...[
                      const SizedBox(height: 4),
                      _Alternatives(
                        kind: cls ?? 'medicine',
                        drugs: alternatives,
                        onPick: _pickDrug,
                        onOverride: () => setState(() {
                          _overriding = true;
                          _reason = null;
                        }),
                      ),
                    ],
                    if (level == RxLevel.warn) ...[
                      const SizedBox(height: 8),
                      _Reasons(
                        reasons: allergyOnly
                            ? allergyOverrideReasons
                            : overrideReasons,
                        selected: _reason,
                        onPick: (r) => setState(() => _reason = r),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _SendBar(
        drug: drug,
        dose: dose,
        level: level,
        reason: _reason,
        busy: _sending,
        error: _sendError,
        onSend: () {
          final reason = level == RxLevel.warn ? _reason : null;
          if (live) {
            _sendLive(drug!, dose!, reason);
            return;
          }
          final rx = AppScope.read(context)
              .sendPrescription(c.id, drug!, dose!, overrideReason: reason);
          setState(() => _sent = rx);
        },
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
    child: Text(
      text,
      style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
    ),
  );
}

class _PatientFacts extends StatelessWidget {
  const _PatientFacts({
    required this.patient,
    required this.current,
    this.shared = true,
  });
  final Patient patient;
  final List<Medicine> current;
  final bool shared;

  @override
  Widget build(BuildContext context) {
    Widget chip(String text, {bool allergy = false}) => Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: allergy ? NavidColors.dangerSoft : Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: allergy ? null : NavidColors.cardShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (allergy) ...[
            const Icon(
              Symbols.allergy_rounded,
              size: 14,
              color: NavidColors.danger,
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              allergy ? 'Allergy: $text' : text,
              style: jakarta(
                12,
                allergy ? FontWeight.w700 : FontWeight.w600,
                color: allergy ? NavidColors.danger : NavidColors.ink,
              ),
            ),
          ),
        ],
      ),
    );

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final a in patient.allergies) chip(a, allergy: true),
        if (patient.allergies.isEmpty) chip('No known allergies'),
        for (final m in current) chip(m.name),
        if (current.isEmpty)
          chip(
            shared ? 'No current medicines' : 'Current medicines not shared',
          ),
      ],
    );
  }
}

class _DrugGrid extends StatelessWidget {
  const _DrugGrid({
    required this.drugs,
    required this.selected,
    required this.onPick,
  });

  final List<Drug> drugs;
  final Drug? selected;
  final ValueChanged<Drug> onPick;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < drugs.length; i += 2) {
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _tile(drugs[i])),
              const SizedBox(width: 8),
              Expanded(
                child: i + 1 < drugs.length
                    ? _tile(drugs[i + 1])
                    : const SizedBox(),
              ),
            ],
          ),
        ),
      );
      rows.add(const SizedBox(height: 8));
    }
    return Column(children: rows);
  }

  Widget _tile(Drug d) {
    final on = d.id == selected?.id;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      button: true,
      label: '${d.name}, ${d.kind}',
      excludeSemantics: true,
      child: Material(
        color: on ? NavidColors.mint : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: on ? NavidColors.forest : NavidColors.line,
            width: 1.5,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onPick(d),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  d.name,
                  style: jakarta(
                    14,
                    FontWeight.w700,
                    color: NavidColors.forest,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  d.kind,
                  style: jakarta(11, FontWeight.w500, color: NavidColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DoseCard extends StatelessWidget {
  const _DoseCard({
    required this.drug,
    required this.selected,
    required this.onPick,
  });

  final Drug drug;
  final int selected;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Label(drug.how.isEmpty ? 'DOSE' : 'DOSE · ${drug.how}'),
            Row(
              children: [
                for (final (i, d) in drug.doses.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _Choice(
                      label: d.label,
                      selected: i == selected,
                      onTap: () => onPick(i),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Live: how often and for how long. Sets the quantity the pharmacy gives.
class _Regimen extends StatelessWidget {
  const _Regimen({
    required this.times,
    required this.days,
    required this.kind,
    required this.onTimes,
    required this.onDays,
  });

  final int times;
  final int days;
  final String kind;
  final ValueChanged<int> onTimes;
  final ValueChanged<int> onDays;

  static const _timeChoices = [1, 2, 3, 4];
  static const _dayChoices = [3, 5, 7, 14, 30];

  @override
  Widget build(BuildContext context) {
    final count = times * days;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Label('TIMES A DAY'),
            Row(
              children: [
                for (final (i, t) in _timeChoices.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _Choice(
                      label: '${t}x',
                      selected: t == times,
                      onTap: () => onTimes(t),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            const _Label('DAYS'),
            Row(
              children: [
                for (final (i, d) in _dayChoices.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _Choice(
                      label: '$d',
                      selected: d == days,
                      onTap: () => onDays(d),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Pharmacy gives $count $kind${count == 1 ? '' : 's'}',
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    inMutuallyExclusiveGroup: true,
    checked: selected,
    button: true,
    child: Material(
      color: selected ? NavidColors.forest : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? NavidColors.forest : NavidColors.line,
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              label,
              style: jakarta(
                14,
                FontWeight.w700,
                color: selected ? Colors.white : NavidColors.forest,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.check});
  final SafetyCheck check;

  @override
  Widget build(BuildContext context) {
    final (bg, iconColor, icon, titleColor) = switch (check.tone) {
      CheckTone.ok => (
        Colors.white,
        NavidColors.green,
        Symbols.check_circle_rounded,
        NavidColors.forest,
      ),
      CheckTone.info => (
        NavidColors.mint,
        NavidColors.greenDark,
        Symbols.swap_horiz_rounded,
        NavidColors.forest,
      ),
      CheckTone.warn => (
        NavidColors.warnSoft,
        NavidColors.warn,
        Symbols.warning_rounded,
        NavidColors.warn,
      ),
      CheckTone.stop => (
        NavidColors.dangerSoft,
        NavidColors.danger,
        Symbols.dangerous_rounded,
        NavidColors.danger,
      ),
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: check.tone == CheckTone.ok ? 12 : 14,
        vertical: check.tone == CheckTone.ok ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: check.tone == CheckTone.ok ? NavidColors.line : bg,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  check.title,
                  style: jakarta(13, FontWeight.w800, color: titleColor),
                ),
                const SizedBox(height: 2),
                Text(
                  check.text,
                  style: jakarta(
                    12,
                    FontWeight.w500,
                    color: NavidColors.ink,
                    height: 1.45,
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

class _Reasons extends StatelessWidget {
  const _Reasons({
    this.reasons = overrideReasons,
    required this.selected,
    required this.onPick,
  });
  final List<String> reasons;
  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Why go ahead? (saved to the record)',
          style: jakarta(14, FontWeight.w800, color: NavidColors.warn),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in reasons)
              Semantics(
                inMutuallyExclusiveGroup: true,
                checked: r == selected,
                button: true,
                child: Material(
                  color: r == selected ? NavidColors.warn : Colors.white,
                  shape: StadiumBorder(
                    side: r == selected
                        ? BorderSide.none
                        : const BorderSide(color: Color(0xFFE8C98A)),
                  ),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => onPick(r),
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
                          color: r == selected
                              ? Colors.white
                              : NavidColors.warn,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SendBar extends StatelessWidget {
  const _SendBar({
    required this.drug,
    required this.dose,
    required this.level,
    required this.reason,
    required this.onSend,
    this.busy = false,
    this.error,
  });

  final Drug? drug;
  final Dose? dose;
  final RxLevel? level;
  final String? reason;
  final VoidCallback onSend;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final d = drug;
    final can =
        !busy &&
        (level == RxLevel.ok || (level == RxLevel.warn && reason != null));
    final hint =
        error ??
        (d == null
            ? 'Pick a medicine to run the safety checks'
            : level == RxLevel.stop
            ? 'Blocked for safety. Change the medicine or dose.'
            : '${d.name} ${dose!.label} · ${d.how}');
    final label = busy
        ? 'Sending…'
        : d == null
        ? 'Sign & send'
        : level == RxLevel.stop
        ? 'Can’t send this'
        : level == RxLevel.warn
        ? (reason == null ? 'Pick a reason first' : 'Sign with override')
        : 'Sign & send';

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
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
              const SizedBox(height: 6),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  disabledBackgroundColor: NavidColors.line,
                  disabledForegroundColor: NavidColors.muted,
                  shape: level == RxLevel.stop
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        )
                      : const StadiumBorder(),
                ),
                onPressed: can ? onSend : null,
                icon: Icon(
                  level == RxLevel.stop
                      ? Symbols.block_rounded
                      : Symbols.signature_rounded,
                  size: 20,
                ),
                label: Text(label),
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
    required this.rx,
    required this.firstName,
    required this.onBack,
  });

  final Prescription rx;
  final String firstName;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NavidColors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: NavidColors.forest,
                    borderRadius: BorderRadius.circular(32),
                  ),
                  child: const Icon(
                    Symbols.qr_code_2_rounded,
                    size: 44,
                    color: NavidColors.lime,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(
                  'Prescription sent',
                  textAlign: TextAlign.center,
                  style: display(
                    22,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SelectableText(
                rx.code,
                textAlign: TextAlign.center,
                style: display(
                  26,
                  FontWeight.w800,
                  color: NavidColors.forest,
                ).copyWith(letterSpacing: 1),
              ),
              const SizedBox(height: 14),
              Text(
                '${rx.label} sent to $firstName’s app and pharmacy. Any '
                'partner pharmacy can check this code once. It expires in '
                '30 days.',
                textAlign: TextAlign.center,
                style: jakarta(
                  14,
                  FontWeight.w500,
                  color: NavidColors.muted,
                  height: 1.55,
                ),
              ),
              if (rx.overrideReason != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Override reason saved: ${rx.overrideReason}.',
                  textAlign: TextAlign.center,
                  style: jakarta(13, FontWeight.w600, color: NavidColors.warn),
                ),
              ],
              const SizedBox(height: 22),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: onBack,
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why a doctor may go ahead despite a recorded allergy.
const allergyOverrideReasons = [
  'Allergy record is wrong',
  'Mild reaction only, not anaphylaxis',
  'Tolerated it since, under supervision',
];

/// After an allergy stop: safer medicines of the same class, and the
/// override that needs a reason.
class _Alternatives extends StatelessWidget {
  const _Alternatives({
    required this.kind,
    required this.drugs,
    required this.onPick,
    required this.onOverride,
  });

  final String kind;
  final List<Drug> drugs;
  final ValueChanged<Drug> onPick;
  final VoidCallback onOverride;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        drugs.isEmpty ? 'Search for another $kind' : 'Choose an alternative',
        style: jakarta(14, FontWeight.w800, color: NavidColors.forest),
      ),
      const SizedBox(height: 8),
      for (final d in drugs) ...[
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => onPick(d),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.name,
                          style: jakarta(
                            15,
                            FontWeight.w800,
                            color: NavidColors.forest,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${d.kind} · no allergy match',
                          style: jakarta(
                            12,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Symbols.chevron_right_rounded,
                    color: NavidColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: TextButton.styleFrom(foregroundColor: NavidColors.danger),
          onPressed: onOverride,
          child: const Text('Override with a reason'),
        ),
      ),
    ],
  );
}
