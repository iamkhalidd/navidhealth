import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/pharmacy_data.dart';

enum _Step { idle, valid, done, used, expired, missing }

/// A partner pharmacist checks a one-time prescription code.
/// Shows only this prescription: never the patient's history.
class PharmacyCheckScreen extends StatefulWidget {
  const PharmacyCheckScreen({super.key});

  @override
  State<PharmacyCheckScreen> createState() => _PharmacyCheckScreenState();
}

class _PharmacyCheckScreenState extends State<PharmacyCheckScreen> {
  final _code = TextEditingController();
  _Step _step = _Step.idle;
  RxRecord? _rx;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _check() {
    if (_code.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final r = AppScope.read(context).lookupRx(_code.text);
    setState(() {
      _rx = r;
      if (r != null) _code.text = r.code;
      _step = switch (r?.status) {
        null => _Step.missing,
        RxCodeStatus.valid => _Step.valid,
        RxCodeStatus.used => _Step.used,
        RxCodeStatus.expired => _Step.expired,
      };
    });
  }

  void _dispense() {
    final done = AppScope.read(context).dispense(_rx!.code);
    if (done == null) return;
    setState(() {
      _rx = done;
      _step = _Step.done;
    });
  }

  void _reset() => setState(() {
    _code.clear();
    _rx = null;
    _step = _Step.idle;
  });

  void _tryCode(String code) {
    _code.text = code;
    _check();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            _header(context),
            const SizedBox(height: 20),
            Text(
              'Code from the patient’s phone or paper',
              style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _check(),
                    onChanged: (_) => setState(() {
                      if (_step != _Step.idle) {
                        _step = _Step.idle;
                        _rx = null;
                      }
                    }),
                    style: jakarta(
                      18,
                      FontWeight.w800,
                      color: NavidColors.ink,
                    ).copyWith(letterSpacing: 1),
                    decoration: InputDecoration(
                      hintText: 'RX-XXX-XXX',
                      labelText: 'Prescription code',
                      floatingLabelBehavior: FloatingLabelBehavior.never,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: NavidColors.faint),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: NavidColors.forest,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 52,
                  height: 52,
                  child: OutlinedButton(
                    onPressed: () {
                      showDemoNote(context, 'Demo: scanned RX-7K2-94Q.');
                      _tryCode('RX-7K2-94Q');
                    },
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      side: const BorderSide(color: NavidColors.lineStrong),
                      backgroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Icon(
                      Symbols.qr_code_scanner_rounded,
                      semanticLabel: 'Scan QR code',
                      size: 24,
                      color: NavidColors.forest,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ..._body(),
          ],
        ),
      ),
      bottomNavigationBar: _bottomBar(),
    ),
  );

  Widget _header(BuildContext context) => Row(
    children: [
      if (context.canPop()) ...[
        SquareIconButton(
          onPressed: () => context.pop(),
          tooltip: 'Back',
          icon: Symbols.arrow_back_rounded,
        ),
        const SizedBox(width: 12),
      ],
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: NavidColors.forest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(
          Symbols.local_pharmacy_rounded,
          size: 22,
          color: NavidColors.lime,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Navid for pharmacies · Partner pharmacy',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
            ),
            const SizedBox(height: 2),
            Semantics(
              header: true,
              child: Text(
                'Check a prescription',
                style: display(
                  20,
                  FontWeight.w800,
                  color: NavidColors.forest,
                ).copyWith(letterSpacing: -0.6),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  List<Widget> _body() => switch (_step) {
    _Step.idle => [_HowItWorks(onTry: _tryCode)],
    _Step.valid || _Step.done => [
      _ValidCard(rx: _rx!, done: _step == _Step.done),
      if (_step == _Step.valid) ...[
        const SizedBox(height: 14),
        _Note(
          icon: Symbols.badge_rounded,
          text:
              'Check the patient’s ID. Name and age must match before you '
              'dispense.',
        ),
      ],
    ],
    _Step.used => [
      _Stop(
        icon: Symbols.dangerous_rounded,
        title: 'Already dispensed. Don’t dispense.',
        body:
            'Code ${_rx!.code} was used on ${_rx!.usedOn}. If the patient '
            'says this is wrong, call Navid support.',
        bg: NavidColors.dangerSoft,
        fg: NavidColors.danger,
        onReport: () => showDemoNote(context, 'Demo: report sent to Navid.'),
      ),
    ],
    _Step.expired => [
      _Stop(
        icon: Symbols.event_busy_rounded,
        title: 'Expired. Don’t dispense.',
        body:
            'Code ${_rx!.code} ran out on ${_rx!.validUntil}. The patient '
            'needs a new prescription from their doctor.',
        bg: NavidColors.warnSoft,
        fg: NavidColors.warn,
      ),
    ],
    _Step.missing => [
      _Stop(
        icon: Symbols.search_off_rounded,
        title: 'We can’t find this code',
        body:
            'Check each letter with the patient. Codes look like '
            'RX-7K2-94Q. Don’t dispense without a real code.',
        bg: NavidColors.dangerSoft,
        fg: NavidColors.danger,
      ),
    ],
  };

  Widget _bottomBar() {
    final Widget button = switch (_step) {
      _Step.idle => FilledButton(
        onPressed: _code.text.trim().isEmpty ? null : _check,
        child: const Text('Check code'),
      ),
      _Step.valid => FilledButton(
        onPressed: _dispense,
        child: const Text('Mark as dispensed'),
      ),
      _ => OutlinedButton(
        onPressed: _reset,
        child: const Text('Check another code'),
      ),
    };
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: SizedBox(height: 52, child: button),
        ),
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.onTry});
  final ValueChanged<String> onTry;

  @override
  Widget build(BuildContext context) {
    final link = TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 40),
      alignment: Alignment.centerLeft,
      foregroundColor: NavidColors.green,
      textStyle: jakarta(13, FontWeight.w700),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      decoration: BoxDecoration(
        color: NavidColors.mint,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How it works',
            style: jakarta(13, FontWeight.w800, color: NavidColors.forest),
          ),
          const SizedBox(height: 6),
          Text(
            '1. Check the code. 2. Ask for the patient’s ID. 3. Dispense and '
            'mark it done. Each code works once.',
            style: jakarta(
              13,
              FontWeight.w500,
              color: NavidColors.ink,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 16,
            children: [
              TextButton(
                onPressed: () => onTry('RX-7K2-94Q'),
                style: link,
                child: const Text('Try a demo code'),
              ),
              TextButton(
                onPressed: () => onTry('RX-3PL-11B'),
                style: link,
                child: const Text('See a used code'),
              ),
              TextButton(
                onPressed: () => onTry('RX-9TT-52M'),
                style: link,
                child: const Text('See an expired code'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ValidCard extends StatelessWidget {
  const _ValidCard({required this.rx, required this.done});
  final RxRecord rx;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('Medicine', rx.medicine),
      ('Quantity', rx.quantity),
      ('Patient', rx.patient),
      ('Prescriber', rx.prescriber),
      ('Signed', rx.signed),
      (
        'Status',
        done
            ? 'Dispensed just now · code closed'
            : 'Valid until ${rx.validUntil} · not yet used',
      ),
    ];
    return Semantics(
      liveRegion: true,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: NavidColors.forest, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: NavidColors.mintStrong,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  const Icon(
                    Symbols.verified_rounded,
                    size: 22,
                    fill: 1,
                    color: NavidColors.green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      done
                          ? 'Dispensed · the patient’s app is updated'
                          : 'Real prescription',
                      style: jakarta(
                        15,
                        FontWeight.w800,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                children: [
                  for (final (i, (k, v)) in rows.indexed) ...[
                    if (i > 0)
                      const Divider(height: 1, color: NavidColors.line),
                    MergeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              k,
                              style: jakarta(
                                12,
                                FontWeight.w500,
                                color: NavidColors.muted,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                v,
                                textAlign: TextAlign.right,
                                style: jakarta(
                                  14,
                                  FontWeight.w700,
                                  color: NavidColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: NavidColors.warnSoft,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: NavidColors.warn),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: jakarta(
              13,
              FontWeight.w500,
              color: NavidColors.warn,
              height: 1.45,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Stop extends StatelessWidget {
  const _Stop({
    required this.icon,
    required this.title,
    required this.body,
    required this.bg,
    required this.fg,
    this.onReport,
  });

  final IconData icon;
  final String title;
  final String body;
  final Color bg;
  final Color fg;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 24, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: jakarta(16, FontWeight.w800, color: fg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: jakarta(
              13,
              FontWeight.w500,
              color: NavidColors.ink,
              height: 1.5,
            ),
          ),
          if (onReport != null)
            TextButton(
              onPressed: onReport,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 40),
                textStyle: jakarta(13, FontWeight.w700),
              ),
              child: const Text('Report a problem'),
            ),
        ],
      ),
    ),
  );
}
