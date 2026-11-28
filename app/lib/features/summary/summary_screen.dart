import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart'
    show ApiException, ApiPrescription, Referral, VisitSummary;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// The doctor's write-up after a consult: notes, prescriptions, tests and
/// follow-up. Live, it's the signed summary from the server; until the
/// doctor signs it, the screen says so.
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final consult = app.lastConsult;
    final live = !app.isDemo && consult?.consultId != null;

    void close() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/home');
      }
    }

    return PopScope(
      // Reached with go() after a call, so back should land on Home.
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/home');
      },
      child: Scaffold(
        appBar: pageBar(
          context,
          title: consult == null ? 'Visit summary' : 'Your visit summary',
          eyebrow: consult == null ? null : _when(consult),
          leading: SquareIconButton(
            tooltip: 'Close',
            icon: Symbols.close_rounded,
            onPressed: close,
          ),
          actions: [
            if (consult != null && !live)
              SquareIconButton(
                tooltip: 'Share as PDF',
                icon: Symbols.download_rounded,
                onPressed: () =>
                    showDemoNote(context, 'PDF export is not in the demo.'),
              ),
            const SizedBox(width: 20),
          ],
        ),
        body: consult == null
            ? const _NoSummary()
            : live
            ? _LiveSummary(consult: consult)
            : _SummaryBody(consult: consult, write: _Write.demo(consult.notes)),
        bottomNavigationBar: consult == null
            ? null
            : SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: consult.isRated
                      ? FilledButton(
                          onPressed: () => context.go('/home'),
                          child: const Text('Done'),
                        )
                      : FilledButton.icon(
                          onPressed: () => context.push('/rate'),
                          icon: const Icon(Symbols.star_rounded),
                          label: const Text('Rate your consult'),
                        ),
                ),
              ),
      ),
    );
  }
}

String _when(CompletedConsult c) {
  final minutes = (c.duration.inSeconds / 60).ceil();
  return minutes > 0 ? '${c.when} · $minutes min' : c.when;
}

/// What the doctor wrote, from the demo notes or the signed summary.
class _Write {
  const _Write({
    required this.assessment,
    required this.advice,
    required this.rx,
    required this.warning,
    this.plan = '',
    this.rxCodes = const [],
    this.tests = const [],
    this.followUp,
    this.referral,
    this.live = false,
  });

  factory _Write.demo(VisitNotes n) => _Write(
    assessment: n.assessment,
    advice: n.advice,
    rx: [
      for (final p in n.prescriptions) (p.name, '${p.dose} · ${p.duration}'),
    ],
    tests: n.tests,
    followUp: n.followUp,
    warning: n.warning,
  );

  factory _Write.live(VisitSummary s) => _Write(
    assessment: s.assessment,
    plan: s.plan,
    advice: s.advice,
    rx: [
      for (final p in s.prescriptions)
        for (final i in p.items)
          (
            i.drugName,
            [
              i.dose,
              i.frequency,
              '${i.durationDays} day${i.durationDays == 1 ? '' : 's'}',
              if (i.instructions?.trim().isNotEmpty ?? false) i.instructions!,
            ].where((t) => t.trim().isNotEmpty).join(' · '),
          ),
    ],
    rxCodes: s.prescriptions,
    followUp: s.followUp?.trim().isEmpty ?? true ? null : s.followUp,
    warning: s.warningSigns?.trim().isEmpty ?? true
        ? 'If you feel worse, call 112 or go to the nearest hospital.'
        : s.warningSigns!,
    referral: s.referral,
    live: true,
  );

  final String assessment;
  final String plan;
  final List<String> advice;

  /// Medicine name and how to take it.
  final List<(String, String)> rx;

  /// Live: the codes a pharmacy uses to look the prescriptions up.
  final List<ApiPrescription> rxCodes;
  final List<String> tests;
  final String? followUp;
  final String warning;
  final Referral? referral;
  final bool live;
}

/// Loads the signed summary; until it's signed, says the doctor is writing.
class _LiveSummary extends StatefulWidget {
  const _LiveSummary({required this.consult});
  final CompletedConsult consult;

  @override
  State<_LiveSummary> createState() => _LiveSummaryState();
}

class _LiveSummaryState extends State<_LiveSummary> {
  late Future<VisitSummary?> _load = AppScope.read(context).loadSummary();

  void _refresh() {
    final load = AppScope.read(context).loadSummary();
    setState(() {
      _load = load;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FutureBuilder<VisitSummary?>(
      future: _load,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final summary = snap.data;
        if (summary != null) {
          return _SummaryBody(
            consult: widget.consult,
            write: _Write.live(summary),
          );
        }
        final err = snap.error;
        final name = widget.consult.doctor.name;
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  err == null
                      ? Symbols.edit_note_rounded
                      : Symbols.cloud_off_rounded,
                  size: 48,
                  color: NavidColors.faint,
                ),
                const SizedBox(height: 12),
                Text(
                  err == null
                      ? '$name is writing your summary'
                      : 'Couldn’t load your summary',
                  textAlign: TextAlign.center,
                  style: text.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  err is ApiException
                      ? err.message
                      : 'Your notes and any prescriptions show here once '
                            'they’re signed. It usually takes a few minutes.',
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Symbols.refresh_rounded),
                  label: const Text('Check again'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SummaryBody extends StatelessWidget {
  const _SummaryBody({required this.consult, required this.write});
  final CompletedConsult consult;
  final _Write write;

  @override
  Widget build(BuildContext context) {
    final notes = write;
    final referral = notes.referral;
    final d = consult.doctor;
    final lastName = d.name.split(' ').last;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: NavidColors.mint,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: NavidColors.forest,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  d.initials,
                  style: jakarta(13, FontWeight.w800, color: NavidColors.lime),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${d.name} · ${d.role}',
                      style: jakarta(
                        14,
                        FontWeight.w700,
                        color: NavidColors.forest,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        const Icon(
                          Symbols.verified_rounded,
                          size: 14,
                          fill: 1,
                          color: NavidColors.green,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            notes.live
                                ? 'Signed · saved to your health records'
                                : '${consult.mode.label} consult · saved to your records',
                            style: jakarta(
                              12,
                              FontWeight.w600,
                              color: NavidColors.green,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _RateCard(rating: consult.rating, rated: consult.isRated),
        const SizedBox(height: 12),
        _Section(
          icon: Symbols.stethoscope_rounded,
          title: 'What the doctor found',
          children: [
            Text(
              notes.assessment,
              style: jakarta(
                14,
                FontWeight.w500,
                color: NavidColors.ink,
                height: 1.55,
              ),
            ),
            if (notes.plan.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                notes.plan,
                style: jakarta(
                  14,
                  FontWeight.w500,
                  color: NavidColors.ink,
                  height: 1.55,
                ),
              ),
            ],
            if (notes.advice.isNotEmpty) const SizedBox(height: 12),
            for (final a in notes.advice)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Symbols.check_circle_rounded,
                        size: 18,
                        color: NavidColors.green,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        a,
                        style: jakarta(
                          13,
                          FontWeight.w600,
                          color: NavidColors.forest,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (referral != null) ...[
          const SizedBox(height: 12),
          _ReferralCard(referral: referral),
        ],
        if (notes.rx.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Section(
            icon: Symbols.medication_rounded,
            title: notes.rx.length == 1
                ? 'Your prescription'
                : 'Your prescriptions',
            children: [
              for (final (i, rx) in notes.rx.indexed) ...[
                if (i > 0) const SizedBox(height: 10),
                Text(
                  rx.$1,
                  style: jakarta(15, FontWeight.w800, color: NavidColors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  rx.$2,
                  style: jakarta(
                    13,
                    FontWeight.w500,
                    color: NavidColors.muted,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (notes.live)
                for (final p in notes.rxCodes) ...[
                  _RxCode(code: p.code),
                  const SizedBox(height: 8),
                ]
              else ...[
                const _RxCode(code: 'RX-7K2-94Q'),
                const SizedBox(height: 8),
              ],
              Center(
                child: TextButton.icon(
                  onPressed: () => showDemoNote(
                    context,
                    'Sending to a pharmacy is not in the demo.',
                  ),
                  icon: const Icon(Symbols.local_pharmacy_rounded, size: 18),
                  label: const Text('Find a pharmacy near me'),
                ),
              ),
            ],
          ),
        ],
        if (notes.tests.isNotEmpty || notes.followUp != null) ...[
          const SizedBox(height: 12),
          _Section(
            icon: Symbols.checklist_rounded,
            title: 'What to do next',
            children: [
              for (final (i, test) in notes.tests.indexed)
                _NextRow(
                  first: i == 0,
                  icon: Symbols.labs_rounded,
                  title: test,
                  detail: 'At a partner lab near you',
                  action: 'Book',
                  onTap: () => context.go('/health?tab=labs'),
                ),
              if (notes.followUp case final followUp?)
                _NextRow(
                  first: notes.tests.isEmpty,
                  icon: Symbols.event_repeat_rounded,
                  title: followUp,
                  detail: 'With $lastName, same fee',
                  action: 'Book',
                  strong: true,
                  onTap: () => context.push('/book/${d.id}'),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: NavidColors.dangerSoft,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Symbols.emergency_rounded,
                    size: 20,
                    color: NavidColors.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Get help straight away',
                      style: jakarta(
                        15,
                        FontWeight.w800,
                        color: NavidColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                notes.warning,
                style: jakarta(
                  13,
                  FontWeight.w500,
                  color: NavidColors.ink,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: NavidColors.danger,
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => context.push('/emergency'),
                child: const Text('Get emergency help'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: () => context.push('/chat'),
            icon: const Icon(Symbols.chat_rounded, size: 18),
            label: Text('Questions? Message $lastName for 7 days'),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.children,
  });
  final IconData icon;
  final String title;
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
      children: [
        Semantics(
          header: true,
          child: Row(
            children: [
              Icon(icon, size: 20, color: NavidColors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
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
        const SizedBox(height: 10),
        ...children,
      ],
    ),
  );
}

class _RxCode extends StatelessWidget {
  const _RxCode({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: NavidColors.forest,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Symbols.qr_code_2_rounded,
            size: 36,
            color: NavidColors.forest,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pharmacy code',
                style: jakarta(
                  11,
                  FontWeight.w600,
                  color: NavidColors.limeSoft,
                ),
              ),
              Text(
                code,
                style: jakarta(
                  18,
                  FontWeight.w800,
                  color: Colors.white,
                ).copyWith(letterSpacing: 1),
              ),
              Text(
                'Show it at any pharmacy',
                style: jakarta(
                  11,
                  FontWeight.w500,
                  color: NavidColors.limeSoft,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _NextRow extends StatelessWidget {
  const _NextRow({
    required this.first,
    required this.icon,
    required this.title,
    required this.detail,
    required this.action,
    required this.onTap,
    this.strong = false,
  });
  final bool first;
  final IconData icon;
  final String title;
  final String detail;
  final String action;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(
      border: first
          ? null
          : const Border(top: BorderSide(color: NavidColors.line)),
    ),
    child: Row(
      children: [
        Icon(icon, size: 22, color: NavidColors.green),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
              ),
              Text(
                detail,
                style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
              ),
            ],
          ),
        ),
        if (strong)
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 36),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: const StadiumBorder(),
            ),
            onPressed: onTap,
            child: Text(action),
          )
        else
          TextButton(onPressed: onTap, child: Text(action)),
      ],
    ),
  );
}

class _ReferralCard extends StatelessWidget {
  const _ReferralCard({required this.referral});
  final Referral referral;

  @override
  Widget build(BuildContext context) {
    final urgent = referral.urgency != 'referral';
    final where = [
      referral.facilityName,
      referral.facilityDetail,
      referral.facilityPhone,
    ].whereType<String>().where((t) => t.trim().isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: urgent ? NavidColors.dangerSoft : NavidColors.warnSoft,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Symbols.local_hospital_rounded,
            color: urgent ? NavidColors.danger : NavidColors.warn,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  switch (referral.urgency) {
                    'now' => 'Go to the nearest emergency department now',
                    'same_day' => 'Please be seen in person today',
                    _ => 'Your doctor is referring you for an in-person visit',
                  },
                  style: jakarta(
                    14,
                    FontWeight.w600,
                    color: urgent ? NavidColors.danger : NavidColors.warn,
                  ),
                ),
                if (referral.reasons.isNotEmpty)
                  Text(
                    referral.reasons.join(', '),
                    style: jakarta(13, FontWeight.w500, color: NavidColors.ink),
                  ),
                if (where.isNotEmpty)
                  Text(
                    where,
                    style: jakarta(
                      13,
                      FontWeight.w600,
                      color: NavidColors.forest,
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

class _RateCard extends StatelessWidget {
  const _RateCard({required this.rating, required this.rated});
  final int? rating;

  /// Also true when rated on an earlier visit, when the stars aren't known.
  final bool rated;

  @override
  Widget build(BuildContext context) {
    final rating = this.rating ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              rated ? 'Thanks for rating' : 'How was your consult?',
              style: jakarta(14, FontWeight.w600, color: NavidColors.forest),
            ),
          ),
          for (var star = 1; star <= 5; star++)
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: '$star star${star == 1 ? '' : 's'}',
                onPressed: rated
                    ? null
                    : () => context.push('/rate?stars=$star'),
                icon: Icon(
                  Symbols.star_rounded,
                  fill: star <= rating ? 1 : 0,
                  color: star <= rating
                      ? const Color(0xFFE0A100)
                      : NavidColors.faint,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoSummary extends StatelessWidget {
  const _NoSummary();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Symbols.description_rounded,
              size: 48,
              color: NavidColors.faint,
            ),
            const SizedBox(height: 12),
            Text('No summary yet', style: text.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Your doctor’s notes show here after a consult.',
              textAlign: TextAlign.center,
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
