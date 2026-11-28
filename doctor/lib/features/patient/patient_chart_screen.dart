import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import 'package:navid_api/navid_api.dart' as n;

import '../../app/state.dart';
import '../../data/demo_data.dart';

/// Patient chart: who they are, allergies, why they came, what they reported
/// and what they take. Every open is written to the access log.
class PatientChartScreen extends StatefulWidget {
  const PatientChartScreen({super.key, required this.patientId});
  final String patientId;

  @override
  State<PatientChartScreen> createState() => _PatientChartScreenState();
}

class _PatientChartScreenState extends State<PatientChartScreen> {
  bool _logged = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (!app.isDemo) Future.microtask(() => app.loadChart(widget.patientId));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_logged && _patient != null) {
      _logged = true;
      AppScope.read(context).logChartOpen(widget.patientId);
    }
  }

  Patient? get _patient => AppScope.read(context).findPatient(widget.patientId);

  void _back() => context.canPop() ? context.pop() : context.go('/d/today');

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.findPatient(widget.patientId);
    final error = app.chartError(widget.patientId);
    final loading = !app.chartLoaded(widget.patientId) && error == null;
    if (p == null) {
      if (loading) return _Loading(onBack: _back);
      return _NotFound(onBack: _back, reason: error);
    }

    final consult = app.consultForPatient(p.id);
    final chart = app.chartOf(p.id);

    return Scaffold(
      backgroundColor: NavidColors.bg,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Row(
                  children: [
                    _SquareButton(
                      tooltip: 'Back',
                      icon: Symbols.arrow_back_rounded,
                      onTap: _back,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Patient chart',
                        style: jakarta(
                          15,
                          FontWeight.w700,
                          color: NavidColors.forest,
                        ),
                      ),
                    ),
                    _SquareButton(
                      tooltip: 'Who opened this chart',
                      icon: Symbols.history_rounded,
                      onTap: () => context.push('/d/patient/${p.id}/audit'),
                    ),
                    const SizedBox(width: 10),
                    _SquareButton(
                      tooltip: 'Message ${p.firstName}',
                      icon: Symbols.sms_rounded,
                      onTap: () => showDemoNote(
                        context,
                        'Messaging patients is not in the demo yet.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.list(
              children: [
                _IdentityCard(patient: p, chart: chart),
                const SizedBox(height: 12),
                if (error != null) ...[
                  _Problem(
                    "Couldn't load the chart. $error",
                    onRetry: () => app.loadChart(p.id),
                  ),
                  const SizedBox(height: 12),
                ],
                if (consult != null) ...[
                  _ReasonCard(consult: consult, answers: chart.answers),
                  const SizedBox(height: 20),
                ],
                if (loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  _VitalsSection(chart: chart),
                  const SizedBox(height: 20),
                  _MedicinesCard(
                    medicines: chart.medicines,
                    shared: chart.medicinesShared,
                  ),
                  const SizedBox(height: 20),
                  _VisitsCard(visits: chart.visits, count: chart.visitCount),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(
                      Symbols.lock_rounded,
                      size: 16,
                      color: NavidColors.muted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Opening this chart is recorded in the access log.',
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: NavidColors.muted,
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
      bottomNavigationBar: consult == null
          ? null
          : _ActionBar(consult: consult),
    );
  }
}

class _IdentityCard extends StatelessWidget {
  const _IdentityCard({required this.patient, required this.chart});
  final Patient patient;
  final Chart chart;

  @override
  Widget build(BuildContext context) {
    final p = patient;
    final details = [
      if (p.age > 0) '${p.age}',
      if (p.sex == 'F') 'Female' else if (p.sex == 'M') 'Male',
      ?chart.bloodGroup,
      if (chart.navidId.isNotEmpty) 'ID ${chart.navidId}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: NavidColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x380C2016),
            blurRadius: 30,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFD6F5A3), Color(0xFF8ED04A)],
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    p.initials,
                    style: display(
                      18,
                      FontWeight.w800,
                      color: NavidColors.forest,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        p.name,
                        style: display(
                          20,
                          FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details,
                      style: jakarta(
                        13,
                        FontWeight.w600,
                        color: NavidColors.limeSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (p.allergies.isEmpty)
                const _Chip(
                  'No known allergies',
                  bg: Color(0x1AFFFFFF),
                  fg: Colors.white,
                )
              else
                for (final a in p.allergies)
                  _Chip(
                    'Allergy: $a',
                    icon: Symbols.warning_rounded,
                    bg: NavidColors.dangerSoft,
                    fg: NavidColors.danger,
                  ),
              for (final c in p.conditions)
                _Chip(c, bg: const Color(0x1AFFFFFF), fg: Colors.white),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {required this.bg, required this.fg, this.icon});
  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(text, style: jakarta(12, FontWeight.w600, color: fg)),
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
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: _shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _ReasonCard extends StatelessWidget {
  const _ReasonCard({required this.consult, required this.answers});
  final Consult consult;
  final List<String> answers;

  @override
  Widget build(BuildContext context) {
    return _Card(
      children: [
        Semantics(
          header: true,
          child: Text(
            "Reason for visit · in the patient's words",
            style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '“${consult.reason}”',
          style: jakarta(
            15,
            FontWeight.w500,
            color: NavidColors.ink,
            height: 1.5,
          ),
        ),
        if (consult.flag != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: NavidColors.warnSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Symbols.flag_rounded,
                  size: 18,
                  color: NavidColors.warn,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Safety check flagged: ${consult.flag}',
                    style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (answers.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in answers)
                _Chip(a, bg: NavidColors.mint, fg: NavidColors.forest),
            ],
          ),
        ],
      ],
    );
  }
}

class _VitalsSection extends StatelessWidget {
  const _VitalsSection({required this.chart});
  final Chart chart;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(
          chart.vitalsWhen == null
              ? 'Patient-reported vitals'
              : 'Patient-reported vitals · ${chart.vitalsWhen}',
        ),
        const SizedBox(height: 8),
        if (chart.vitals.isEmpty)
          const _Empty('No readings shared yet.')
        else
          for (var r = 0; r < chart.vitals.length; r += 3) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (var i = r; i < r + 3; i++) ...[
                  if (i > r) const SizedBox(width: 8),
                  Expanded(
                    child: i < chart.vitals.length
                        ? _VitalTile(vital: chart.vitals[i])
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ],
      ],
    );
  }
}

class _VitalTile extends StatelessWidget {
  const _VitalTile({required this.vital});
  final Vital vital;

  @override
  Widget build(BuildContext context) {
    final (color, note) = switch (vital.level) {
      VitalLevel.normal => (NavidColors.ink, 'normal'),
      VitalLevel.high => (NavidColors.danger, 'high'),
      VitalLevel.low => (NavidColors.danger, 'low'),
      VitalLevel.check => (NavidColors.warn, 'check soon'),
    };
    return Semantics(
      label: '${vital.label} ${vital.value} ${vital.unit}, $note',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: _shadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              vital.label,
              style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                vital.value,
                style: display(20, FontWeight.w700, color: color),
              ),
            ),
            Text(
              '${vital.unit} · $note',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jakarta(
                12,
                vital.level == VitalLevel.normal
                    ? FontWeight.w500
                    : FontWeight.w600,
                color: vital.level == VitalLevel.normal
                    ? NavidColors.muted
                    : color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MedicinesCard extends StatelessWidget {
  const _MedicinesCard({required this.medicines, this.shared = true});
  final List<Medicine> medicines;
  final bool shared;

  @override
  Widget build(BuildContext context) {
    return _Card(
      children: [
        const _Head('Current medicines'),
        const SizedBox(height: 8),
        if (!shared)
          const _Empty('Not shared with doctors yet.', boxed: false)
        else if (medicines.isEmpty)
          const _Empty('None reported.', boxed: false)
        else
          for (var i = 0; i < medicines.length; i++) ...[
            if (i > 0) const Divider(height: 20, color: NavidColors.line),
            Row(
              children: [
                Expanded(
                  child: Text(
                    medicines[i].name,
                    style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
                  ),
                ),
                Text(
                  medicines[i].how,
                  style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
                ),
              ],
            ),
          ],
      ],
    );
  }
}

class _VisitsCard extends StatelessWidget {
  const _VisitsCard({required this.visits, this.count});
  final List<PastVisit> visits;

  /// Live: only the number is known.
  final int? count;

  @override
  Widget build(BuildContext context) {
    return _Card(
      children: [
        const _Head('Past consults on Navid'),
        const SizedBox(height: 8),
        if (count case final n? when n > 0)
          _Empty(
            n == 1 ? '1 earlier consult.' : '$n earlier consults.',
            boxed: false,
          )
        else if (visits.isEmpty)
          const _Empty('This is their first consult.', boxed: false)
        else
          for (var i = 0; i < visits.length; i++) ...[
            if (i > 0) const Divider(height: 20, color: NavidColors.line),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${visits[i].date} · ${visits[i].doctor}',
                  style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  visits[i].summary,
                  style: jakarta(14, FontWeight.w500, color: NavidColors.ink),
                ),
              ],
            ),
          ],
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text, {this.boxed = true});
  final String text;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: jakarta(14, FontWeight.w500, color: NavidColors.muted),
    );
    if (!boxed) return label;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: _shadow,
      ),
      child: label,
    );
  }
}

class _ActionBar extends StatefulWidget {
  const _ActionBar({required this.consult});
  final Consult consult;

  @override
  State<_ActionBar> createState() => _ActionBarState();
}

class _ActionBarState extends State<_ActionBar> {
  bool _busy = false;

  Future<void> _noShow() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await AppScope.read(context).markNoShow(widget.consult.id);
    } on n.ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final consult = widget.consult;
    final live = !AppScope.of(context).isDemo;
    final (note, label, icon, path) = switch (consult.status) {
      ConsultStatus.waiting => (
        'In the waiting room now',
        'Admit to consult',
        Symbols.meeting_room_rounded,
        '/d/consult/${consult.id}/call',
      ),
      ConsultStatus.upcoming => (
        'Booked for ${consult.time} · ${consult.mode.label}',
        'Start consult',
        Symbols.play_arrow_rounded,
        '/d/consult/${consult.id}/call',
      ),
      ConsultStatus.noteToSign => (
        'Seen at ${consult.time} · note not signed',
        'Sign note',
        Symbols.edit_note_rounded,
        '/d/consult/${consult.id}/note',
      ),
      ConsultStatus.done => (
        'Seen at ${consult.time} · note signed',
        'View note',
        Symbols.description_rounded,
        '/d/consult/${consult.id}/note',
      ),
      ConsultStatus.noShow => (
        'Booked for ${consult.time} · patient did not come',
        'Back to today',
        Symbols.event_busy_rounded,
        '/d/today',
      ),
    };
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                note,
                textAlign: TextAlign.center,
                style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: NavidColors.forest,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  textStyle: jakarta(16, FontWeight.w800),
                ),
                onPressed: () => context.push(path),
                icon: Icon(icon, color: NavidColors.lime),
                label: Text(label),
              ),
              if (live && consult.status == ConsultStatus.upcoming)
                TextButton(
                  onPressed: _busy ? null : _noShow,
                  child: const Text("Patient didn't come"),
                ),
              if (!live &&
                  (consult.status == ConsultStatus.upcoming ||
                      consult.status == ConsultStatus.waiting))
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => context.push(
                        '/d/consult/${consult.id}/call?demo=nojoin',
                      ),
                      child: const Text('Demo: patient doesn’t join'),
                    ),
                    TextButton(
                      onPressed: () => context.push(
                        '/d/consult/${consult.id}/call?demo=offline',
                      ),
                      child: const Text('Demo: lose connection'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: NavidColors.surfaceAlt,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: onBack,
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
        title: const Text('Patient chart'),
      ),
      body: const Center(child: CircularProgressIndicator()),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem(this.text, {required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: NavidColors.warnSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.onBack, this.reason});
  final VoidCallback onBack;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: NavidColors.surfaceAlt,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: onBack,
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            reason ?? "We couldn't find that patient.",
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
    );
  }
}

const _shadow = [
  BoxShadow(color: Color(0x0D0C2016), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(color: Color(0x120C2016), blurRadius: 24, offset: Offset(0, 10)),
];

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: jakarta(15, FontWeight.w700, color: NavidColors.forest),
    ),
  );
}

class _SquareButton extends StatelessWidget {
  const _SquareButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: _shadow,
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 22, color: NavidColors.forest),
          ),
        ),
      ),
    ),
  );
}
