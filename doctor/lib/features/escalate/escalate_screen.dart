import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';
import '../../data/escalate_data.dart';

/// Move a patient to in-person care: how urgent, why, and where.
/// Sends the consult summary to the receiving team and an SMS to the
/// patient.
class EscalateScreen extends StatefulWidget {
  const EscalateScreen({super.key, required this.consultId});
  final String consultId;

  @override
  State<EscalateScreen> createState() => _EscalateScreenState();
}

class _EscalateScreenState extends State<EscalateScreen> {
  Urgency _urgency = Urgency.sameDay;
  final Set<String> _reasons = {'Abnormal vitals', 'Needs physical exam'};
  String? _facility;
  bool _summary = true;
  bool _contact = false;
  bool _stay = false;
  bool _sending = false;
  String? _sendError;
  late final TextEditingController _note;
  late final DoctorState _app;

  @override
  void initState() {
    super.initState();
    final app = _app = AppScope.read(context);
    final c = app.consults.where((c) => c.id == widget.consultId).firstOrNull;
    _note = TextEditingController(text: c == null ? '' : _defaultNote(app, c));
    if (!app.isDemo && app.liveFacilities == null) {
      Future.microtask(app.loadFacilities);
    }
  }

  List<Facility> get _facilities =>
      _app.isDemo ? facilities : (_app.liveFacilities ?? const []);

  Facility? get _facilityPicked {
    final all = _facilities;
    if (all.isEmpty) return null;
    return all.where((f) => f.id == _facility).firstOrNull ?? all.first;
  }

  static String _defaultNote(DoctorState app, Consult c) {
    final bp = app
        .chartOf(c.patient.id)
        .vitals
        .where((v) => v.label == 'BP')
        .firstOrNull;
    final parts = [
      '${c.reason}.',
      if (bp != null) 'BP ${bp.value} today.',
      'Please assess in person.',
    ];
    return parts.join(' ');
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _setUrgency(Urgency u) => setState(() {
    _urgency = u;
    if (u == Urgency.now) {
      _stay = true;
      _contact = true;
    }
  });

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/d/consult/${widget.consultId}/call');
    }
  }

  Future<void> _send() async {
    final facility = _facilityPicked;
    if (_reasons.isEmpty || facility == null) return;
    final e = Escalation(
      urgency: _urgency,
      reasons: [
        for (final r in escalateReasons)
          if (_reasons.contains(r)) r,
      ],
      note: _note.text.trim(),
      facility: facility,
      sendSummary: _summary,
      // No emergency contact is shared with the doctor when live.
      alertContact: _app.isDemo && _contact,
      stayOnCall: _stay,
    );
    if (_app.isDemo) {
      _app.sendEscalation(widget.consultId, e);
      return;
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      await _app.escalateLive(widget.consultId, e);
    } on n.ApiException catch (err) {
      if (mounted) setState(() => _sendError = err.message);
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
    final live = !app.isDemo;
    final contact = live ? null : emergencyContacts[p.id];
    final sent = app.escalationFor(c.id);
    if (sent != null) {
      return _SentView(
        escalation: sent,
        patient: p,
        contact: contact,
        onBack: _back,
      );
    }
    final bp = app
        .chartOf(p.id)
        .vitals
        .where((v) => v.label == 'BP')
        .firstOrNull;
    final all = _facilities;
    final facility = _facilityPicked;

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
                  tooltip: 'Back to consult',
                  icon: Symbols.arrow_back_rounded,
                  onPressed: _back,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Escalate care',
                      style: display(
                        20,
                        FontWeight.w800,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                ),
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: NavidColors.mint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: NavidColors.lime,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'On call',
                        style: jakarta(
                          12,
                          FontWeight.w700,
                          color: NavidColors.green,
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
                  const SizedBox(height: 16),
                  _PatientCard(patient: p, bp: bp?.value),
                  const SizedBox(height: 16),
                  _Label('HOW URGENT'),
                  for (final u in Urgency.values) ...[
                    _UrgencyCard(
                      urgency: u,
                      selected: _urgency == u,
                      onTap: () => _setUrgency(u),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  _Label('REASON'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in escalateReasons)
                        _Pill(
                          label: r,
                          on: _reasons.contains(r),
                          onTap: () => setState(
                            () => _reasons.contains(r)
                                ? _reasons.remove(r)
                                : _reasons.add(r),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _note,
                    minLines: 3,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    style: jakarta(14, FontWeight.w500, color: NavidColors.ink),
                    decoration: InputDecoration(
                      labelText: 'Note for the receiving team',
                      alignLabelWithHint: true,
                      filled: true,
                      fillColor: Colors.white,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: NavidColors.faint),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: NavidColors.forest,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _Label('SEND TO'),
                  if (!live) ...[
                    Row(
                      children: [
                        const Icon(
                          Symbols.my_location_rounded,
                          size: 18,
                          color: NavidColors.green,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Patient shared location 2 min ago',
                            style: jakarta(
                              12,
                              FontWeight.w600,
                              color: NavidColors.green,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (all.isEmpty)
                    Text(
                      live && app.liveFacilities == null
                          ? app.facilitiesError ?? 'Loading hospitals…'
                          : 'No hospital is set up to take referrals yet.',
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    )
                  else
                    Column(
                      children: [
                        for (final f in all) ...[
                          _ChoiceRow(
                            selected: facility?.id == f.id,
                            onTap: () => setState(() => _facility = f.id),
                            leading: const Icon(
                              Symbols.local_hospital_rounded,
                              size: 24,
                              color: NavidColors.forest,
                            ),
                            title: f.name,
                            detail: f.detail,
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: NavidColors.cardShadow,
                    ),
                    child: Column(
                      children: [
                        _Switch(
                          title: 'Send consult summary',
                          detail:
                              'Notes, vitals and medicines go to the '
                              'receiving team',
                          value: _summary,
                          onChanged: (v) => setState(() => _summary = v),
                        ),
                        if (contact != null) ...[
                          const Divider(height: 1),
                          _Switch(
                            title: 'Alert emergency contact',
                            detail: '$contact gets an SMS',
                            value: _contact,
                            onChanged: (v) => setState(() => _contact = v),
                          ),
                        ],
                        const Divider(height: 1),
                        _Switch(
                          title: 'Stay on the call',
                          detail: 'Keep video open until help arrives',
                          value: _stay,
                          onChanged: (v) => setState(() => _stay = v),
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
      bottomNavigationBar: _SendBar(
        urgency: _urgency,
        canSend: _reasons.isNotEmpty,
        ready: facility != null && !_sending,
        busy: _sending,
        error: _sendError,
        firstName: p.firstName,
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
        text,
        style: jakarta(13, FontWeight.w700, color: NavidColors.muted),
      ),
    ),
  );
}

class _PatientCard extends StatelessWidget {
  const _PatientCard({required this.patient, required this.bp});
  final Patient patient;
  final String? bp;

  @override
  Widget build(BuildContext context) {
    final facts = [
      patient.allergies.isEmpty
          ? 'No known allergies'
          : 'Allergy: ${patient.allergies.join(', ')}',
      if (bp != null) 'BP $bp today',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: NavidColors.forest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: NavidColors.lime,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              patient.initials,
              style: jakarta(14, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient.nameAge,
                  style: jakarta(15, FontWeight.w700, color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text(
                  facts,
                  style: jakarta(
                    12,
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
}

class _UrgencyCard extends StatelessWidget {
  const _UrgencyCard({
    required this.urgency,
    required this.selected,
    required this.onTap,
  });

  final Urgency urgency;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final danger = urgency == Urgency.now;
    final (fg, bg) = switch (urgency) {
      Urgency.now => (NavidColors.danger, NavidColors.dangerSoft),
      Urgency.sameDay => (NavidColors.warn, NavidColors.warnSoft),
      _ => (NavidColors.green, NavidColors.mint),
    };
    return _ChoiceRow(
      selected: selected,
      danger: danger,
      onTap: onTap,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(urgency.icon, size: 22, color: fg),
      ),
      title: urgency.label,
      detail: urgency.detail,
      bold: true,
    );
  }
}

/// A white row with a radio dot, used for urgency and hospitals.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.title,
    required this.detail,
    this.danger = false,
    this.bold = false,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget leading;
  final String title;
  final String detail;
  final bool danger;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final accent = danger ? NavidColors.dangerBright : NavidColors.forest;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: selected
              ? BorderSide(color: accent, width: 1.5)
              : const BorderSide(color: NavidColors.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                ExcludeSemantics(child: leading),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: jakarta(
                          14,
                          bold ? FontWeight.w800 : FontWeight.w700,
                          color: NavidColors.ink,
                        ),
                      ),
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          style: jakarta(
                            12,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? (danger ? NavidColors.danger : NavidColors.forest)
                          : NavidColors.lineStrong,
                      width: selected ? 6 : 2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    button: true,
    child: Material(
      color: on ? NavidColors.forest : Colors.white,
      shape: StadiumBorder(
        side: on
            ? BorderSide.none
            : const BorderSide(color: NavidColors.lineStrong),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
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

class _Switch extends StatelessWidget {
  const _Switch({
    required this.title,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: SwitchListTile(
      value: value,
      onChanged: onChanged,
      contentPadding: EdgeInsets.zero,
      activeTrackColor: NavidColors.green,
      title: Text(
        title,
        style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
      ),
      subtitle: Text(
        detail,
        style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
      ),
    ),
  );
}

class _SendBar extends StatelessWidget {
  const _SendBar({
    required this.urgency,
    required this.canSend,
    required this.firstName,
    required this.onSend,
    this.ready = true,
    this.busy = false,
    this.error,
  });

  final Urgency urgency;
  final bool canSend;
  final String firstName;
  final VoidCallback onSend;
  final bool ready;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final now = urgency == Urgency.now;
    final hint = error != null
        ? error!
        : !canSend
        ? 'Pick at least one reason'
        : now
        ? '$firstName gets an SMS to call 112. Summary goes to the hospital.'
        : '$firstName gets an SMS with where to go.';
    final label = busy
        ? 'Sending…'
        : !canSend
        ? 'Pick a reason first'
        : now
        ? 'Tell patient to call 112 now'
        : 'Send referral & tell patient';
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
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: canSend && ready ? onSend : null,
                style: FilledButton.styleFrom(
                  backgroundColor: now
                      ? NavidColors.danger
                      : NavidColors.forest,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: NavidColors.line,
                  disabledForegroundColor: NavidColors.muted,
                  minimumSize: const Size.fromHeight(56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  textStyle: jakarta(16, FontWeight.w700),
                ),
                icon: Icon(
                  now ? Symbols.emergency_rounded : Symbols.send_rounded,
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
    required this.escalation,
    required this.patient,
    required this.contact,
    required this.onBack,
  });

  final Escalation escalation;
  final Patient patient;
  final String? contact;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final e = escalation;
    final now = e.urgency == Urgency.now;
    final title = now
        ? 'Patient alerted · stay with them'
        : 'Referral sent · patient notified';
    final done = [
      'SMS sent to ${patient.firstName}',
      if (e.sendSummary) 'Summary sent to ${e.facility.name}',
      if (e.alertContact && contact != null) '$contact alerted',
      if (e.stayOnCall) 'Keep the call open until help arrives',
    ];
    return Scaffold(
      backgroundColor: NavidColors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          children: [
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: now ? NavidColors.dangerSoft : NavidColors.mint,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(
                  now ? Symbols.emergency_rounded : Symbols.check_rounded,
                  size: 32,
                  color: now ? NavidColors.danger : NavidColors.greenDark,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: display(20, FontWeight.w800, color: NavidColors.forest),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${e.urgency.label} · ${e.reasons.join(', ')}',
              textAlign: TextAlign.center,
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
            const SizedBox(height: 20),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SMS to ${patient.firstName}',
                      style: jakarta(
                        12,
                        FontWeight.w700,
                        color: NavidColors.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      e.smsFor(patient.firstName),
                      style: jakarta(
                        14,
                        FontWeight.w600,
                        color: NavidColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final line in done)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    const Icon(
                      Symbols.check_circle_rounded,
                      size: 18,
                      color: NavidColors.green,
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
            FilledButton.icon(
              onPressed: onBack,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              icon: const Icon(Symbols.videocam_rounded),
              label: const Text('Back to call'),
            ),
          ],
        ),
      ),
    );
  }
}
