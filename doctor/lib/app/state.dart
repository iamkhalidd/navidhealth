import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;

import '../call/call_session.dart';
import 'live.dart' as live;

import '../data/admin_data.dart';
import '../data/audit_data.dart';
import '../data/demo_data.dart';
import '../data/escalate_data.dart';
import '../data/inbox_data.dart';
import '../data/labs_data.dart';
import '../data/note_data.dart';
import '../data/overview_data.dart';
import '../data/partners_data.dart';
import '../data/pharmacy_data.dart';
import '../data/rx_data.dart';
import '../data/support_data.dart';

/// App-wide state for the doctor app.
///
/// With [api] set, sign-in, Today and Profile come from the Navid API. Without
/// it the app runs on demo data (tests, and builds made without NAVID_API).
class DoctorState extends ChangeNotifier {
  DoctorState({
    bool signedIn = false,
    List<Consult>? consults,
    this.api,
    this.pollEvery = const Duration(seconds: 15),
    CallSessionFactory? callSession,
    this.adminApp = false,
  })
    // ignore: prefer_initializing_formals
    : _signedIn = signedIn,
       _consults = [...(consults ?? (api == null ? demoConsults : const []))],
       newCallSession = callSession ?? LiveKitCallSession.new {
    api?.onSignedOut = _clearSession;
  }

  final n.NavidApi? api;

  /// The admin website: only admin accounts may sign in.
  final bool adminApp;
  String get _role => adminApp ? 'admin' : 'doctor';

  /// Makes the video/audio connection for a live call. Tests pass a fake.
  final CallSessionFactory newCallSession;
  bool get isDemo => api == null;

  /// How often live screens check the server.
  final Duration pollEvery;

  bool _signedIn;
  bool get signedIn => _signedIn;

  /// Who is signed in. Demo values until /me says otherwise.
  String doctorFullName = doctorName;
  String doctorSpecialty = doctorRole;
  String? _userId;

  /// The day the Today list is for, e.g. "Wed 25 Nov".
  String dayLabel = todayLabel;

  bool _online = true;

  /// Whether the doctor is taking same-day consults right now.
  bool get online => _online;

  List<Consult> _consults;
  List<Consult> get consults => List.unmodifiable(_consults);

  /// Live: the day list has come back from the server at least once.
  bool todayLoaded = false;
  String? todayError;
  String? _nextId;
  int? _serverDone;

  /// Live: the last change that didn't save, shown until the next one does.
  String? saveError;

  /// The patient to see next: someone waiting, else the next booking.
  Consult? get next => isDemo
      ? _consults.where((c) => c.status == ConsultStatus.waiting).firstOrNull ??
            _consults
                .where((c) => c.status == ConsultStatus.upcoming)
                .firstOrNull
      : _consults.where((c) => c.id == _nextId).firstOrNull;

  int get doneCount =>
      _serverDone ??
      _consults
          .where(
            (c) =>
                c.status == ConsultStatus.done ||
                c.status == ConsultStatus.noteToSign,
          )
          .length;

  /// A patient from today's list, else from the demo records.
  Patient? findPatient(String id) => switch (_charts[id]) {
    final c? => live.patientFrom(c),
    null => _findListed(id),
  };

  Patient? _findListed(String id) =>
      _consults.where((c) => c.patient.id == id).firstOrNull?.patient ??
      (isDemo ? patients.where((p) => p.id == id).firstOrNull : null) ??
      _auditPatient(id);

  /// Live: a patient known only from this doctor's audit entries.
  Patient? _auditPatient(String id) {
    final x = _audit?.where((x) => x.patientId == id).firstOrNull;
    return x == null ? null : Patient(id: id, name: x.patient, age: 0, sex: '');
  }

  // ---------- live: session ----------

  /// Picks up a saved session at launch. Stays signed out if it's gone.
  Future<void> restoreSession() async {
    final api = this.api;
    if (api == null || !await api.restore()) return;
    try {
      final me = await api.me();
      if (me.role != _role) {
        await api.signOut();
        return;
      }
      _applyMe(me);
      _signedIn = true;
      unawaited(loadAdminMe());
    } on n.ApiException catch (e) {
      // Offline at launch: keep the session; screens retry when they load.
      if (e.isNetwork) _signedIn = true;
    }
    notifyListeners();
  }

  /// First step: folio number (or email) and password. Throws [n.ApiException].
  Future<n.Challenge> startLogin(String folio, String password) =>
      api!.login(folio.trim(), password);

  /// Second step: the authenticator or SMS code, then who this is.
  Future<void> finishLogin(String challengeId, String code) async {
    final api = this.api!;
    await api.secondStep(challengeId, code);
    final me = await api.me();
    if (me.role != _role) {
      await api.signOut();
      throw adminApp
          ? const n.ApiException(
              403,
              'not_admin',
              'This account is not a Navid admin account.',
            )
          : const n.ApiException(
              403,
              'not_doctor',
              'This account is not a doctor account. Use the Navid app instead.',
            );
    }
    _applyMe(me);
    signIn();
    await loadAdminMe();
  }

  void _applyMe(n.Me me) {
    _userId = me.id;
    needsTotp = !me.totpEnabled;
    adminDisplayName = me.displayName ?? me.email ?? 'Navid admin';
    final d = me.doctor;
    if (d != null) {
      final title = d.title.trim().isEmpty ? 'Dr.' : d.title.trim();
      doctorFullName = '$title ${d.fullName}';
      doctorSpecialty = d.specialty;
    }
  }

  void _clearSession() {
    _signedIn = false;
    needsTotp = false;
    adminMe = null;
    _overview.clear();
    overviewError = null;
    _liveApplicants = null;
    applicantsError = null;
    _marks.clear();
    _liveResults.clear();
    _consults = [];
    todayLoaded = false;
    _nextId = null;
    _serverDone = null;
    profileLoaded = false;
    _charts.clear();
    _chartErrors.clear();
    _liveThreads = null;
    _liveRequests = null;
    inboxError = null;
    _read.clear();
    _archived.clear();
    _decided.clear();
    _audit = null;
    auditError = null;
    _weeks.clear();
    _weekErrors.clear();
    notifyListeners();
  }

  // ---------- live: today ----------

  /// Fetches today's list. Errors are kept in [todayError].
  Future<void> loadToday() async {
    final api = this.api;
    if (api == null) return;
    try {
      final t = await api.doctorToday();
      _consults = [for (final c in t.consults) live.consultFrom(c)];
      _nextId = t.next?.id;
      _serverDone = t.done;
      dayLabel = live.dayLabelFor(t.date);
      todayLoaded = true;
      todayError = null;
    } on n.ApiException catch (e) {
      todayError = e.message;
    }
    notifyListeners();
  }

  // ---------- live: chart ----------

  final Map<String, n.PatientChart> _charts = {};
  final Map<String, String> _chartErrors = {};

  /// Live: the chart has come back from the server. Always true in demo.
  bool chartLoaded(String patientId) =>
      isDemo || _charts.containsKey(patientId);

  String? chartError(String patientId) => _chartErrors[patientId];

  /// Fetches the patient's chart. The server logs the open.
  Future<void> loadChart(String patientId) async {
    final api = this.api;
    if (api == null) return;
    try {
      _charts[patientId] = await api.patientChart(patientId);
      _chartErrors.remove(patientId);
    } on n.ApiException catch (e) {
      _chartErrors[patientId] = e.message;
    }
    notifyListeners();
  }

  /// What the chart shows: the server's when live, demo records otherwise.
  Chart chartOf(String patientId) {
    if (isDemo) return chartFor(patientId);
    final c = _charts[patientId];
    return c == null
        ? const Chart(navidId: '', medicinesShared: false)
        : live.chartFrom(c);
  }

  // ---------- live: call ----------

  /// Takes the server's status for a consult on today's list.
  void applyConsult(n.Consult c) => _applyConsult(c);

  void _applyConsult(n.Consult c) {
    final i = _consults.indexWhere((x) => x.id == c.id);
    if (i < 0) return;
    _consults[i] = _consults[i].withStatus(live.statusFrom(c.status));
    notifyListeners();
  }

  /// Lets the waiting patient in (or rejoins). The call is null for chat.
  Future<n.CallInfo?> admit(String consultId) async {
    final l = await api!.admit(consultId);
    _applyConsult(l.consult);
    return l.call;
  }

  /// Asks the patient whether the call may be recorded.
  Future<n.Consult> askRecording(String consultId) =>
      api!.askRecording(consultId);

  /// The consult as the server has it now (e.g. the recording answer).
  Future<n.Consult> fetchConsult(String consultId) => api!.consult(consultId);

  /// Ends the call for both. The note then waits to be signed. The caller
  /// applies the answer with [applyConsult] once it has moved on.
  Future<n.Consult> endCall(String consultId) => api!.endCall(consultId);

  /// The patient never came.
  Future<void> markNoShow(String consultId) async {
    final api = this.api;
    if (api != null) return _applyConsult(await api.markNoShow(consultId));
    final i = _consults.indexWhere((c) => c.id == consultId);
    if (i < 0) return;
    _consults[i] = _consults[i].withStatus(ConsultStatus.noShow);
    notifyListeners();
  }

  // ---------- live: profile ----------

  bool profileLoaded = false;
  String? profileError;
  double? rating;
  int ratingCount = 0;

  /// Audio comes along with video; kept as the server had it.
  bool _audio = true;
  int _slotMins = 30;

  Future<void> loadProfile() async {
    final api = this.api;
    final id = _userId ?? (await api?.me())?.id;
    if (api == null || id == null) return;
    _userId = id;
    try {
      final (d, hours) = await (api.doctor(id), api.availability()).wait;
      _applyDoctor(d);
      _applyHours(hours);
      profileLoaded = true;
      profileError = null;
    } on ParallelWaitError<(n.ApiDoctor?, List<n.Hours>?), dynamic> catch (e) {
      final err = e.errors.$1 ?? e.errors.$2;
      profileError = err is n.ApiException ? err.message : 'Couldn’t load.';
    } on n.ApiException catch (e) {
      profileError = e.message;
    }
    notifyListeners();
  }

  void _applyDoctor(n.ApiDoctor d) {
    int? fee(String mode) {
      final p = d.prices.where((p) => p.mode == mode).firstOrNull;
      return p == null ? null : p.consultFeeKobo ~/ 100;
    }

    final video = fee('video');
    profile
      ..video = d.modes.contains('video') || d.modes.contains('audio')
      ..chat = d.modes.contains('chat')
      ..videoFee = video ?? profile.videoFee;
    // Chat is priced from the video fee: 60%, rounded to the naira.
    profile.chatFee = fee('chat') ?? (profile.videoFee * 0.6).round();
    _audio = d.modes.contains('audio') || !d.modes.contains('video');
    _online = d.availableNow;
    rating = d.rating;
    ratingCount = d.ratingCount;
  }

  void _applyHours(List<n.Hours> hours) {
    for (var i = 0; i < 7; i++) {
      profile.days[i] = hours.any((h) => h.weekday == i + 1);
    }
    if (hours.isEmpty) return;
    final starts = [for (final h in hours) live.timeFrom(h.starts)];
    final ends = [for (final h in hours) live.timeFrom(h.ends)];
    int m(TimeOfDay t) => live.minutes(t);
    profile
      ..from = starts.reduce((a, b) => m(a) <= m(b) ? a : b)
      ..to = ends.reduce((a, b) => m(a) >= m(b) ? a : b);
    _slotMins = hours.first.slotMins;
  }

  List<n.Hours> get _hoursOut => [
    for (var i = 0; i < 7; i++)
      if (profile.days[i])
        n.Hours(
          weekday: i + 1,
          starts: live.hhmm(profile.from),
          ends: live.hhmm(profile.to),
          slotMins: _slotMins,
        ),
  ];

  /// Sends what [updateProfile] changed. Puts it back if the server says no.
  Future<void> _saveProfile(_ProfileSnap before) async {
    final api = this.api!;
    final p = profile;
    final hoursChanged =
        before.from != p.from ||
        before.to != p.to ||
        !listEquals(before.days, p.days);
    final modesChanged = before.video != p.video || before.chat != p.chat;
    final feeChanged = before.videoFee != p.videoFee;
    if (modesChanged && !p.video && !p.chat) {
      before.restore(p);
      saveError = 'Keep at least one consult type on.';
      notifyListeners();
      return;
    }
    try {
      if (hoursChanged) _applyHours(await api.setAvailability(_hoursOut));
      if (modesChanged || feeChanged) {
        _applyDoctor(
          await api.updateDoctorProfile(
            feeKobo: feeChanged ? p.videoFee * 100 : null,
            modes: modesChanged
                ? [
                    if (p.video) 'video',
                    if (p.video && _audio) 'audio',
                    if (p.chat) 'chat',
                  ]
                : null,
          ),
        );
      }
      saveError = null;
    } on n.ApiException catch (e) {
      before.restore(p);
      saveError = e.message;
    }
    notifyListeners();
  }

  List<Consult> get notesToSign =>
      _consults.where((c) => c.status == ConsultStatus.noteToSign).toList();

  Consult consultById(String id) => _consults.firstWhere((c) => c.id == id);

  /// Today's consult with this patient, if they have one.
  Consult? consultForPatient(String patientId) =>
      _consults.where((c) => c.patient.id == patientId).firstOrNull;

  /// Ends a live consult. The note still needs the doctor's signature.
  void endConsult(String id) {
    final i = _consults.indexWhere((c) => c.id == id);
    if (i < 0) return;
    _consults[i] = _consults[i].withStatus(ConsultStatus.noteToSign);
    notifyListeners();
  }

  final Map<String, ConsultNotes> _notes = {};

  /// What the doctor typed during the call, carried into the consult note.
  ConsultNotes notesFor(String consultId) =>
      _notes[consultId] ?? const ConsultNotes();

  /// Saved quietly while typing; nothing on screen needs to rebuild.
  void saveNotes(String consultId, ConsultNotes notes) =>
      _notes[consultId] = notes;

  final Map<String, NoteDraft> _drafts = {};

  /// The consult note, started from the AI draft and the call notes.
  NoteDraft noteFor(String consultId) =>
      _drafts.putIfAbsent(consultId, () => _startNote(consultById(consultId)));

  NoteDraft _startNote(Consult c) {
    if (isDemo && c.status == ConsultStatus.done) {
      // Signed before this demo session began.
      return NoteDraft(
        subjective: 'Home readings still around 140/90. Taking both tablets.',
        objective: 'Seen on video. Well, no ankle swelling.',
        plan: 'Keep both tablets. Recheck in 4 weeks.',
        codes: ['I10'],
        safetyAdvice: true,
        signedAt: '9:20 AM',
      );
    }
    final ai = aiDrafts[c.id];
    final call = notesFor(c.id);
    String join(String? a, String b) =>
        [a, b].where((t) => t != null && t.trim().isNotEmpty).join('\n\n');
    return NoteDraft(
      subjective: join(ai?.subjective, call.subjective),
      objective: ai?.objective ?? '',
      plan: call.plan,
      ai: ai,
    );
  }

  /// Locks the note. The AI draft never signs itself: only this does.
  void signNote(String consultId, String time) {
    final note = noteFor(consultId);
    if (!note.canSign) return;
    note.signedAt = time;
    final i = _consults.indexWhere((c) => c.id == consultId);
    if (i >= 0) _consults[i] = _consults[i].withStatus(ConsultStatus.done);
    _logChange(consultId, Symbols.signature_rounded, 'Signed consult note');
    notifyListeners();
  }

  final Map<String, List<Prescription>> _rx = {};
  final _random = Random();

  /// Prescriptions sent from this consult, oldest first.
  List<Prescription> prescriptionsFor(String consultId) =>
      List.unmodifiable(_rx[consultId] ?? const <Prescription>[]);

  /// Signs and sends a prescription that passed its safety checks.
  Prescription sendPrescription(
    String consultId,
    Drug drug,
    Dose dose, {
    String? overrideReason,
  }) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    String part() =>
        List.generate(3, (_) => chars[_random.nextInt(chars.length)]).join();
    final rx = Prescription(
      drug: drug,
      dose: dose,
      code: 'RX-${part()}-${part()}',
      overrideReason: overrideReason,
    );
    _addPrescription(consultId, rx);
    return rx;
  }

  void _addPrescription(String consultId, Prescription rx) {
    (_rx[consultId] ??= []).add(rx);
    _rxSigned[rx.code] = DateTime.now();
    _logChange(
      consultId,
      Symbols.prescriptions_rounded,
      'Prescribed ${rx.label}',
      rx.overrideReason == null ? null : 'Override: ${rx.overrideReason}',
    );
    notifyListeners();
  }

  final Map<String, List<LabOrder>> _labs = {};

  /// Lab orders sent from this consult, oldest first.
  List<LabOrder> labOrdersFor(String consultId) =>
      List.unmodifiable(_labs[consultId] ?? const <LabOrder>[]);

  LabOrder sendLabOrder(
    String consultId,
    List<String> testIds, {
    required String labId,
    required bool urgent,
  }) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    String part() =>
        List.generate(3, (_) => chars[_random.nextInt(chars.length)]).join();
    final order = LabOrder(
      tests: [
        for (final t in labTests)
          if (testIds.contains(t.id)) t,
      ],
      lab: labById(labId),
      urgent: urgent,
      code: 'LAB-${part()}-${part()}',
    );
    _addLabOrder(consultId, order);
    return order;
  }

  void _addLabOrder(String consultId, LabOrder order) {
    (_labs[consultId] ??= []).add(order);
    _logChange(
      consultId,
      Symbols.biotech_rounded,
      'Ordered ${order.names}',
      order.urgent ? 'Urgent' : null,
    );
    notifyListeners();
  }

  final Map<String, Escalation> _escalations = {};

  /// The escalation sent from this consult, if any.
  Escalation? escalationFor(String consultId) => _escalations[consultId];

  void sendEscalation(String consultId, Escalation e) {
    _escalations[consultId] = e;
    _logChange(
      consultId,
      Symbols.local_hospital_rounded,
      'Escalated care · ${e.urgency.label}',
      'Summary shared with ${e.facility.name}',
    );
    notifyListeners();
  }

  // ---------- live: note ----------

  final Set<String> _notesLoaded = {};
  final Map<String, String> _noteErrors = {};

  /// Live: the saved note has come back. Always true in demo.
  bool noteReady(String consultId) =>
      isDemo || _notesLoaded.contains(consultId);

  String? noteError(String consultId) => _noteErrors[consultId];

  /// Fetches the saved note. Nothing saved yet: keep the call notes.
  Future<void> loadNote(String consultId) async {
    final api = this.api;
    if (api == null) return;
    try {
      final s = await api.note(consultId);
      final d = noteFor(consultId);
      if (s.updatedAt != null || s.signed) {
        d.subjective = s.subjective;
        d.objective = s.objective;
        d.plan = s.plan;
        d.codes
          ..clear()
          ..addAll(s.icd10);
        d.safetyAdvice = (s.warningSigns ?? '').trim().isNotEmpty;
      }
      if (s.signed) d.signedAt = live.clock(s.signedAt ?? DateTime.now());
      _notesLoaded.add(consultId);
      _noteErrors.remove(consultId);
    } on n.ApiException catch (e) {
      _noteErrors[consultId] = e.message;
    }
    notifyListeners();
  }

  n.ConsultNote _noteOut(String consultId, NoteDraft d) => n.ConsultNote(
    consultId: consultId,
    subjective: d.subjective,
    objective: d.objective,
    assessment: d.codes.map((c) => '$c ${icdByCode(c).name}').join('\n'),
    plan: d.plan,
    icd10: List.of(d.codes),
    warningSigns: d.safetyAdvice
        ? 'Told the patient which signs mean go to hospital now.'
        : '',
    aiUsed: d.hasAi,
  );

  /// Saves the draft as it is now.
  Future<void> saveNoteLive(String consultId) =>
      api!.saveNote(consultId, _noteOut(consultId, noteFor(consultId)));

  /// Saves, then signs on the server. Errors are thrown to the screen.
  Future<void> signNoteLive(String consultId) async {
    final d = noteFor(consultId);
    if (!d.canSign) return;
    final api = this.api!;
    await api.saveNote(consultId, _noteOut(consultId, d));
    final s = await api.signNote(consultId);
    d.signedAt = live.clock(s.signedAt ?? DateTime.now());
    final i = _consults.indexWhere((c) => c.id == consultId);
    if (i >= 0) _consults[i] = _consults[i].withStatus(ConsultStatus.done);
    _logChange(consultId, Symbols.signature_rounded, 'Signed consult note');
    notifyListeners();
  }

  // ---------- live: prescribing ----------

  /// Catalogue search. An empty query gives nothing.
  Future<List<Drug>> searchDrugs(String query) async => [
    for (final d in await api!.drugs(query))
      Drug(
        id: d.id,
        name: d.name,
        kind: d.kind,
        doses: [for (final mg in d.dosesMg) Dose('$mg mg', mg)],
        maxMg: d.maxDailyMg,
        how: d.howToTake ?? '',
        controlled: d.controlled,
      ),
  ];

  n.RxOrder _rxOrder(
    Drug drug,
    Dose dose,
    int timesPerDay,
    int days, [
    String? reason,
  ]) {
    final count = timesPerDay * days;
    return n.RxOrder(
      drugId: drug.id,
      doseMg: dose.mg,
      timesPerDay: timesPerDay,
      durationDays: days,
      quantity: '$count ${drug.kind}${count == 1 ? '' : 's'}',
      instructions: drug.how,
      overrideReason: reason ?? '',
    );
  }

  /// The server's safety checks for one medicine.
  Future<RxCheck> checkRxLive(
    String consultId,
    Drug drug,
    Dose dose,
    int timesPerDay,
    int days,
  ) async {
    final r = await api!.checkRx(consultId, [
      _rxOrder(drug, dose, timesPerDay, days),
    ]);
    final checks = [
      for (final i in r.issues)
        SafetyCheck(
          switch (i.severity) {
            'stop' => CheckTone.stop,
            'warn' => CheckTone.warn,
            _ => CheckTone.info,
          },
          _issueTitle(i.kind),
          i.message,
        ),
    ]..sort((a, b) => a.tone.index.compareTo(b.tone.index));
    final warn = checks.any((c) => c.tone == CheckTone.warn);
    if (!r.blocked && !warn) {
      checks.insert(
        0,
        const SafetyCheck(
          CheckTone.ok,
          'Checks passed',
          'No allergy, interaction or dose problem found.',
        ),
      );
    }
    return RxCheck(
      r.blocked
          ? RxLevel.stop
          : warn
          ? RxLevel.warn
          : RxLevel.ok,
      checks,
    );
  }

  static String _issueTitle(String kind) => switch (kind) {
    'allergy' => 'Allergy',
    'interaction' => 'Interaction',
    'duplicate' => 'Already prescribed',
    'max_dose' => 'Above the maximum dose',
    'strength' => 'Dose strength',
    'child' => 'Child dose',
    'controlled' => 'Controlled medicine',
    'unlisted' => 'Not in the formulary',
    'current' => 'Current medicines',
    _ => 'Check',
  };

  /// Signs on the server; the pharmacy code comes back.
  Future<Prescription> signRxLive(
    String consultId,
    Drug drug,
    Dose dose,
    int timesPerDay,
    int days, {
    String? overrideReason,
  }) async {
    final p = await api!.signRx(consultId, [
      _rxOrder(drug, dose, timesPerDay, days, overrideReason),
    ]);
    final rx = Prescription(
      drug: drug,
      dose: dose,
      code: p.code,
      overrideReason: overrideReason,
    );
    _addPrescription(consultId, rx);
    return rx;
  }

  // ---------- live: labs ----------

  List<LabTest>? liveLabTests;
  List<Lab>? liveLabs;
  String? labCatalogError;

  Future<void> loadLabCatalog() async {
    final api = this.api;
    if (api == null) return;
    try {
      final tests = await api.labTests();
      final partners = await api.labPartners();
      liveLabTests = [
        for (final t in tests)
          if (_sampleOf(t.sample) case final s?)
            LabTest(
              t.id,
              t.name,
              s,
              t.priceKobo ~/ 100,
              t.turnaround,
              fasting: t.fasting,
            ),
      ];
      liveLabs = [
        for (final l in partners)
          Lab(
            l.id,
            l.name,
            [
              l.area,
              l.address,
            ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
          ),
      ];
      labCatalogError = null;
    } on n.ApiException catch (e) {
      labCatalogError = e.message;
    }
    notifyListeners();
  }

  static Sample? _sampleOf(String s) => switch (s) {
    'blood' => Sample.blood,
    'urine' => Sample.urine,
    'heart' => Sample.heart,
    _ => null,
  };

  /// Sends the order to the lab; the order code comes back.
  Future<LabOrder> orderLabsLive(
    String consultId,
    List<LabTest> tests, {
    required Lab lab,
    required bool urgent,
  }) async {
    final o = await api!.orderLabs(
      consultId,
      testIds: [for (final t in tests) t.id],
      labId: lab.id,
      urgent: urgent,
    );
    final order = LabOrder(
      tests: tests,
      lab: lab,
      urgent: urgent,
      code: o.code,
    );
    _addLabOrder(consultId, order);
    return order;
  }

  // ---------- live: escalation ----------

  List<Facility>? liveFacilities;
  String? facilitiesError;

  Future<void> loadFacilities() async {
    final api = this.api;
    if (api == null) return;
    try {
      liveFacilities = [
        for (final f in await api.facilities())
          Facility(f.id, f.name, f.detail ?? f.area ?? ''),
      ];
      facilitiesError = null;
    } on n.ApiException catch (e) {
      facilitiesError = e.message;
    }
    notifyListeners();
  }

  /// Sends it on the server, then records it here.
  Future<void> escalateLive(String consultId, Escalation e) async {
    await api!.escalate(
      consultId,
      urgency: switch (e.urgency) {
        Urgency.now => 'now',
        Urgency.sameDay => 'same_day',
        Urgency.referral => 'referral',
      },
      reasons: e.reasons,
      note: e.note,
      facilityId: e.facility.id,
      sendSummary: e.sendSummary,
      alertContact: e.alertContact,
      stayOnCall: e.stayOnCall,
    );
    sendEscalation(consultId, e);
  }

  // Inbox.
  final Set<String> _read = {};
  final Set<String> _archived = {};
  final Map<String, bool> _decided = {};

  // Live: chats from /v1/conversations, lab results still to sign.
  List<InboxThread>? _liveThreads;
  List<InboxRequest>? _liveRequests;
  String? inboxError;
  bool get inboxLoaded => isDemo || _liveThreads != null;

  /// Fetches chats and lab results to sign. Errors land in [inboxError].
  Future<void> loadInbox() async {
    final api = this.api;
    if (api == null) return;
    try {
      final convs = await api.conversations();
      final results = await api.labResults();
      _liveThreads = [for (final c in convs) _threadFrom(c)];
      _liveRequests = [
        for (final o in results)
          if (o.resultId != null) _requestFrom(o),
      ];
      // A local read only hides the count until new messages arrive.
      _read.removeWhere(
        (id) => !_liveThreads!.any((t) => t.id == id && t.unread == 0),
      );
      inboxError = null;
    } on n.ApiException catch (e) {
      inboxError = e.message;
    }
    notifyListeners();
  }

  InboxThread _threadFrom(n.ConversationRow c) {
    final name = c.patientName.trim().isEmpty
        ? 'Patient'
        : c.patientName.trim();
    final at = c.lastAt;
    return InboxThread(
      id: c.id,
      from: name,
      initials: name
          .split(' ')
          .where((w) => w.isNotEmpty)
          .take(2)
          .map((w) => w[0].toUpperCase())
          .join(),
      preview: c.lastMessage.trim().isEmpty
          ? 'No messages yet'
          : c.lastMessage.trim(),
      time: at == null ? '' : live.shortWhen(at),
      kind: ThreadKind.patient,
      patientId: c.patientId,
      unread: c.unread,
    );
  }

  InboxRequest _requestFrom(n.LabOrder o) {
    final tests = o.tests.where((t) => t.isNotEmpty).join(', ');
    final summary = o.summary?.trim() ?? '';
    return InboxRequest(
      id: o.resultId!,
      kind: RequestKind.lab,
      when: o.receivedAt == null
          ? 'Result in'
          : 'Result in ${live.whenLabel(o.receivedAt!)}',
      title: [
        tests.isEmpty ? 'Lab result' : tests,
        if (summary.isNotEmpty) summary,
      ].join(' · '),
      patientId: o.patientId,
      patientName: o.patientName.trim().isEmpty ? 'Patient' : o.patientName,
      detail: o.critical
          ? 'marked critical'
          : o.abnormal
          ? 'outside normal range'
          : null,
      urgent: o.critical || o.abnormal,
    );
  }

  /// Threads not archived, urgent first, then unread.
  List<InboxThread> get threads => urgentFirst(
    (isDemo ? demoThreads : _liveThreads ?? const <InboxThread>[])
        .where((t) => !_archived.contains(t.id))
        .toList(),
    (t) => t.urgent,
    (t) => unreadIn(t) > 0,
  );

  int unreadIn(InboxThread t) => _read.contains(t.id) ? 0 : t.unread;

  int get unreadThreads => threads.where((t) => unreadIn(t) > 0).length;

  void markRead(String threadId) {
    if (!_read.add(threadId)) return;
    notifyListeners();
    final api = this.api;
    if (api != null) {
      unawaited(api.markRead(threadId).catchError((Object _) {}));
    }
  }

  void archiveThread(String threadId) {
    _archived.add(threadId);
    notifyListeners();
  }

  void unarchiveThread(String threadId) {
    _archived.remove(threadId);
    notifyListeners();
  }

  /// All requests, urgent open ones first. Decided ones stay in place.
  List<InboxRequest> get requests =>
      urgentFirst(_requestSource, (r) => r.urgent);

  List<InboxRequest> get _requestSource =>
      isDemo ? demoRequests : _liveRequests ?? const <InboxRequest>[];

  /// true = approved, false = declined, null = still open.
  bool? decisionOn(String requestId) => _decided[requestId];

  int get openRequests =>
      _requestSource.where((r) => !_decided.containsKey(r.id)).length;

  int get labsToReview => _requestSource
      .where((r) => r.kind == RequestKind.lab && !_decided.containsKey(r.id))
      .length;

  /// Badge on the Inbox tab.
  int get inboxCount => unreadThreads + openRequests;

  /// Live: signs a lab result, which releases it to the patient. No undo.
  Future<void> signResult(String resultId) async {
    final api = this.api;
    if (api == null) return;
    await api.signLabResult(resultId);
    _decided[resultId] = true;
    notifyListeners();
    unawaited(loadAudit());
  }

  // ---------- live: audit ----------

  List<n.DoctorAuditItem>? _audit;
  String? auditError;
  bool get auditLoaded => isDemo || _audit != null;

  /// This doctor's own entries; the server keeps the full log.
  /// Fetches up to five pages.
  Future<void> loadAudit() async {
    final api = this.api;
    if (api == null) return;
    try {
      final all = <n.DoctorAuditItem>[];
      String? before;
      for (var i = 0; i < 5; i++) {
        final page = await api.doctorAudit(before: before);
        all.addAll(page.items);
        before = page.next;
        if (before == null) break;
      }
      _audit = all;
      auditError = null;
    } on n.ApiException catch (e) {
      auditError = e.message;
    }
    notifyListeners();
  }

  // ---------- live: schedule ----------

  final Map<int, n.DoctorSchedule> _weeks = {};
  final Map<int, String> _weekErrors = {};

  /// [week] is an offset from this week (0), e.g. -1 for last week.
  n.DoctorSchedule? scheduleFor(int week) => _weeks[week];
  String? scheduleError(int week) => _weekErrors[week];

  Future<void> loadSchedule(int week) async {
    final api = this.api;
    if (api == null) return;
    try {
      _weeks[week] = await api.schedule(
        week: DateTime.now().add(Duration(days: 7 * week)),
      );
      _weekErrors.remove(week);
    } on n.ApiException catch (e) {
      _weekErrors[week] = e.message;
    }
    notifyListeners();
  }

  void decide(String requestId, bool approve) {
    _decided[requestId] = approve;
    notifyListeners();
  }

  void undoDecision(String requestId) {
    _decided.remove(requestId);
    notifyListeners();
  }

  // Profile and availability.
  final DoctorProfile profile = DoctorProfile();

  /// Change the profile and tell listeners. Applies to new bookings only.
  void updateProfile(void Function(DoctorProfile p) change) {
    final before = _ProfileSnap(profile);
    change(profile);
    notifyListeners();
    if (!isDemo) unawaited(_saveProfile(before));
  }

  final Map<String, List<AccessEntry>> _access = {};

  /// Who viewed or changed this patient's chart, newest first.
  /// Read only: entries can be added, never edited or removed.
  List<AccessEntry> accessFor(String patientId) => isDemo
      ? [
          ...(_access[patientId] ?? const <AccessEntry>[]).reversed,
          ...(pastAccess[patientId] ?? const <AccessEntry>[]),
        ]
      : [
          for (final x in _audit ?? const <n.DoctorAuditItem>[])
            if (x.patientId == patientId) live.accessFrom(x),
        ];

  void _log(String patientId, AccessEntry e) {
    (_access[patientId] ??= []).add(e);
    final p = patients.where((p) => p.id == patientId).firstOrNull;
    _trail.add(
      AuditItem(record: p?.name ?? patientId, area: AuditArea.chart, entry: e),
    );
  }

  /// Everything logged across the platform this session, in order.
  final List<AuditItem> _trail = [];

  /// The admin audit log, newest first. Read only.
  List<AuditItem> get auditTrail => [..._trail.reversed, ...pastTrail];

  /// Exports are logged too, so nobody can take the log quietly.
  void logAuditExport(int rows) {
    _trail.add(
      AuditItem(
        record: 'CSV export',
        area: AuditArea.log,
        entry: AccessEntry(
          kind: AccessKind.view,
          icon: Symbols.download_rounded,
          who: '$adminName · $adminRole',
          what: 'Exported the audit log as CSV',
          note: '$rows ${rows == 1 ? 'entry' : 'entries'}',
          when: stampNow(),
        ),
      ),
    );
    notifyListeners();
  }

  /// Every chart open is logged.
  void logChartOpen(String patientId) => _log(
    patientId,
    AccessEntry(
      kind: AccessKind.view,
      icon: Symbols.visibility_rounded,
      who: me,
      what: consultForPatient(patientId) == null
          ? 'Opened chart'
          : 'Opened chart for booked consult',
      when: stampNow(),
    ),
  );

  void _logChange(
    String consultId,
    IconData icon,
    String what, [
    String? note,
  ]) {
    final c = _consults.where((c) => c.id == consultId).firstOrNull;
    if (c == null) return;
    _log(
      c.patient.id,
      AccessEntry(
        kind: AccessKind.change,
        icon: icon,
        who: me,
        what: what,
        note: note,
        when: stampNow(),
      ),
    );
  }

  void signIn() {
    _signedIn = true;
    notifyListeners();
  }

  // Pharmacy side. In the real product this is a separate partner app.
  final Map<String, DateTime> _rxSigned = {};
  final Map<String, RxRecord> _dispensed = {};

  /// What a pharmacy sees for [code], or null if no such code exists.
  RxRecord? lookupRx(String code) {
    final c = normaliseRxCode(code);
    if (_dispensed[c] case final done?) return done;
    for (final MapEntry(key: consultId, value: list) in _rx.entries) {
      for (final rx in list) {
        if (rx.code != c) continue;
        final at = _rxSigned[c] ?? DateTime.now();
        final until = at.add(const Duration(days: 30));
        return RxRecord(
          code: c,
          medicine: '${rx.label} tablets',
          quantity: rx.drug.how,
          patient: pharmacyName(consultById(consultId).patient),
          prescriber: prescriber,
          signed: stampNow(at).replaceAll('\n', ', '),
          validUntil: '${until.day} ${_months[until.month - 1]}',
        );
      }
    }
    return demoRxCodes.where((r) => r.code == c).firstOrNull;
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Closes a valid code so it can't be used again.
  RxRecord? dispense(String code) {
    final r = lookupRx(code);
    if (r == null || r.status != RxCodeStatus.valid) return null;
    final now = DateTime.now();
    final done = r.copyWith(
      status: RxCodeStatus.used,
      usedOn: '${now.day} ${_months[now.month - 1]} at this pharmacy',
    );
    _dispensed[r.code] = done;
    notifyListeners();
    return done;
  }

  // Admin side: the doctor-approvals queue.
  final List<Applicant> _submitted = [];
  final Map<String, AdminDecision> _decisions = {};
  final List<AccessEntry> _adminLog = [];

  /// Newest applications first, then the demo queue. Live: the server's
  /// queue, plus any decided here since it was loaded.
  List<Applicant> get applicants => isDemo
      ? [..._submitted.reversed, ...demoApplicants]
      : (_liveApplicants ?? const []);
  AdminDecision? decisionFor(String id) => _decisions[id];
  int get openApplications =>
      applicants.where((a) => !_decisions.containsKey(a.id)).length;

  // ---------- live: admin ----------

  /// Live admin: no authenticator yet, so the console stays shut until one
  /// is set up.
  bool needsTotp = false;

  /// Who is signed in to the admin console.
  String adminDisplayName = adminName;
  String get adminRoleLabel =>
      isDemo ? adminRole : (adminMe?.roleName ?? 'Admin');

  /// My admin role and what it allows, once loaded.
  n.AdminMe? adminMe;

  /// Whether my role can use [perm]. Until my role loads, every page shows;
  /// the API still refuses what the role can't do.
  bool adminCan(String perm) => isDemo || (adminMe?.can(perm) ?? true);

  /// Loads my role. Quiet on failure: pages show their own errors.
  Future<void> loadAdminMe() async {
    final api = this.api;
    if (api == null || !adminApp || !_signedIn || needsTotp) return;
    try {
      adminMe = await api.adminMe();
      adminDisplayName = adminMe!.name.isEmpty
          ? adminDisplayName
          : adminMe!.name;
      notifyListeners();
    } on n.ApiException {
      return;
    }
  }

  /// Starts authenticator setup: the secret and QR link.
  Future<n.TotpSetup> startTotp() => api!.startTotp();

  /// Turns the authenticator on. Throws [n.ApiException] on a wrong code.
  Future<void> confirmTotp(String code) async {
    await api!.confirmTotp(code);
    needsTotp = false;
    notifyListeners();
    await loadAdminMe();
  }

  final Map<Period, n.AdminOverview> _overview = {};
  String? overviewError;

  /// Live overview for [p], once loaded.
  n.AdminOverview? overviewFor(Period p) => _overview[p];

  /// The latest overview, for queue counts in the sidebar.
  n.AdminOverview? get latestOverview =>
      _overview[Period.today] ?? _overview.values.firstOrNull;

  Future<void> loadOverview(Period p) async {
    final api = this.api;
    if (api == null) return;
    try {
      _overview[p] = await api.adminOverview(switch (p) {
        Period.today => 'today',
        Period.week => 'week',
        Period.month => 'month',
      });
      overviewError = null;
    } on n.ApiException catch (e) {
      overviewError = e.message;
    }
    notifyListeners();
  }

  List<Applicant>? _liveApplicants;
  String? applicantsError;
  bool get applicantsLoaded => isDemo || _liveApplicants != null;

  /// The checks the server asks for, by key, in order.
  List<n.AdminCheck> liveChecks = const [];

  /// What this admin has ticked so far, per applicant: check key → passed.
  final Map<String, Map<String, bool>> _marks = {};

  /// Results from the server for decisions made here.
  final Map<String, n.AdminReviewResult> _liveResults = {};

  Future<void> loadApplicants() async {
    final api = this.api;
    if (api == null) return;
    try {
      final list = await api.adminApplicants();
      liveChecks = list.checks;
      final fresh = [for (final a in list.applicants) live.applicantFrom(a)];
      // Keep ones decided here this session, so the result stays on screen.
      final kept = (_liveApplicants ?? const <Applicant>[]).where(
        (a) => _decisions.containsKey(a.id) && !fresh.any((f) => f.id == a.id),
      );
      _liveApplicants = [...fresh, ...kept];
      for (final a in list.applicants) {
        _marks.putIfAbsent(a.id, () => {...a.checks});
      }
      applicantsError = null;
    } on n.ApiException catch (e) {
      applicantsError = e.message;
    }
    notifyListeners();
  }

  /// Live: this admin's mark for a check, or null if not marked yet.
  bool? markFor(String applicantId, String checkKey) =>
      _marks[applicantId]?[checkKey];

  void setMark(String applicantId, String checkKey, bool passed) {
    (_marks[applicantId] ??= {})[checkKey] = passed;
    notifyListeners();
  }

  /// Live: every check marked as passed.
  bool allPassed(String applicantId) =>
      liveChecks.isNotEmpty &&
      liveChecks.every((c) => _marks[applicantId]?[c.key] == true);

  /// Live decision. Unmarked checks count as not passed. Throws
  /// [n.ApiException] with words to show.
  Future<void> reviewApplicant(
    String applicantId,
    Decision decision, [
    String? reason,
  ]) async {
    final marks = {
      for (final c in liveChecks) c.key: _marks[applicantId]?[c.key] == true,
    };
    final r = await api!.reviewApplicant(
      applicantId,
      decision: switch (decision) {
        Decision.approved => 'approved',
        Decision.askedMore => 'asked_more',
        Decision.rejected => 'rejected',
      },
      checks: marks,
      reason: reason,
    );
    _liveResults[applicantId] = r;
    _decisions[applicantId] = AdminDecision(decision, reason, r.message);
    notifyListeners();
  }

  /// Every admin decision, newest first.
  List<AccessEntry> get adminLog => List.unmodifiable(_adminLog.reversed);

  /// From the signup screen: puts the new doctor at the top of the queue.
  void submitApplication({
    required String name,
    required String specialty,
    required String folio,
  }) {
    _submitted.add(
      Applicant(
        id: 'new${_submitted.length + 1}',
        name: 'Dr. $name',
        specialty: specialty,
        waiting: 'Just now',
        meta: '$folio · applied in the app',
      ),
    );
    notifyListeners();
  }

  /// Approve, ask for more or reject. Approve needs every check to pass.
  void decideApplication(
    String applicantId,
    Decision decision, [
    String? reason,
  ]) {
    final a = applicants.firstWhere((a) => a.id == applicantId);
    if (decision == Decision.approved && a.blocked) return;
    if (_decisions.containsKey(applicantId)) return;
    _decisions[applicantId] = AdminDecision(decision, reason);
    final entry = AccessEntry(
      kind: AccessKind.change,
      icon: switch (decision) {
        Decision.approved => Symbols.verified_user_rounded,
        Decision.askedMore => Symbols.upload_file_rounded,
        Decision.rejected => Symbols.block_rounded,
      },
      who: '$adminName · $adminRole',
      what: '${decision.label}: ${a.name}',
      when: stampNow(),
      note: reason,
    );
    _adminLog.add(entry);
    _trail.add(
      AuditItem(record: a.name, area: AuditArea.application, entry: entry),
    );
    notifyListeners();
  }

  // Admin side: support tickets.
  final Map<String, TicketOutcome> _tickets = {};
  final Map<String, List<String>> _replies = {};

  /// Tickets that aren't in the demo list, so the counts look real.
  static const _otherOpen = 18, _otherUrgent = 3, _otherRefunds = 3;

  TicketOutcome? outcomeFor(String id) => _tickets[id];
  List<String> repliesFor(String id) => _replies[id] ?? const [];

  TicketStatus statusFor(String id) =>
      _tickets[id]?.status ??
      (_replies.containsKey(id) ? TicketStatus.replied : TicketStatus.open);

  bool _isOpen(Ticket t) => statusFor(t.id) != TicketStatus.done;
  int get openTickets => _otherOpen + demoTickets.where(_isOpen).length;
  int get urgentTickets =>
      _otherUrgent + demoTickets.where((t) => t.urgent && _isOpen(t)).length;
  int get refundRequests =>
      _otherRefunds +
      demoTickets
          .where((t) => t.kind == TicketKind.refund && _isOpen(t))
          .length;

  void _logTicket(Ticket t, IconData icon, String what, [String? note]) =>
      _trail.add(
        AuditItem(
          record: '${t.who} · #${t.number}',
          area: AuditArea.support,
          entry: AccessEntry(
            kind: AccessKind.change,
            icon: icon,
            who: '$adminName · $adminRole',
            what: what,
            note: note,
            when: stampNow(),
          ),
        ),
      );

  /// Refund, give a free consult, or pass the ticket on.
  /// Refunds over [secondAdminOver] wait for a second admin.
  void resolveTicket(String id, {RefundChoice? choice}) {
    final t = demoTickets.firstWhere((t) => t.id == id);
    final now = statusFor(id);
    if (now == TicketStatus.done || now == TicketStatus.waiting) return;
    final TicketOutcome out;
    if (t.kind == TicketKind.refund && t.price != null) {
      final c = choice ?? RefundChoice.full;
      final amount = c.amount(t.price!);
      if (c == RefundChoice.credit) {
        out = const TicketOutcome(
          TicketStatus.done,
          'Free consult credit added. Patient told by SMS.',
        );
        _logTicket(t, Symbols.event_repeat_rounded, 'Gave a free consult');
      } else if (amount > secondAdminOver) {
        out = TicketOutcome(
          TicketStatus.waiting,
          'Refund of ₦${withCommas(amount)} is waiting for a second admin. '
          'Nothing is sent until they approve.',
        );
        _logTicket(
          t,
          Symbols.pending_actions_rounded,
          'Asked a second admin to approve a refund',
          '₦${withCommas(amount)}',
        );
      } else {
        out = const TicketOutcome(
          TicketStatus.done,
          'Refund sent to the original payment method. Usually arrives in '
          '3–5 working days. Patient told by SMS.',
        );
        _logTicket(
          t,
          Symbols.currency_exchange_rounded,
          'Sent a refund',
          '₦${withCommas(amount)}',
        );
      }
    } else if (t.clinical) {
      out = const TicketOutcome(
        TicketStatus.done,
        'Sent to the medical director. Patient told someone will call '
        'within 24 hours.',
      );
      _logTicket(
        t,
        Symbols.medical_services_rounded,
        'Sent to the medical director',
      );
    } else {
      out = const TicketOutcome(
        TicketStatus.done,
        'Ticket passed to tech with device details.',
      );
      _logTicket(t, Symbols.build_rounded, 'Passed to the tech team');
    }
    _tickets[id] = out;
    notifyListeners();
  }

  /// Replies by SMS and in the app. Never asks for payment details:
  /// returns false and sends nothing if the text does.
  bool replyTicket(String id, String text) {
    final body = text.trim();
    if (body.isEmpty || asksForPaymentDetails(body)) return false;
    final t = demoTickets.firstWhere((t) => t.id == id);
    (_replies[id] ??= []).add(body);
    _logTicket(t, Symbols.reply_rounded, 'Replied and kept the ticket open');
    notifyListeners();
    return true;
  }

  // Admin side: partner pharmacies and labs.
  final Set<String> _paused = {...startPaused};
  final Map<String, Set<Requirement>> _received = {};
  final Set<String> _activated = {};

  PartnerStatus partnerStatus(String id) {
    final p = demoPartners.firstWhere((p) => p.id == id);
    if (p.pending && !_activated.contains(id)) return PartnerStatus.pending;
    return _paused.contains(id) ? PartnerStatus.paused : PartnerStatus.active;
  }

  /// Patients only ever see active partners.
  bool visibleToPatients(String id) =>
      partnerStatus(id) == PartnerStatus.active;

  Set<Requirement> receivedFor(String id) => {
    ...demoPartners.firstWhere((p) => p.id == id).received,
    ...?_received[id],
  };

  int get pausedPartners => demoPartners
      .where((p) => partnerStatus(p.id) == PartnerStatus.paused)
      .length;
  int get latePartners => demoPartners
      .where((p) => p.late && partnerStatus(p.id) == PartnerStatus.active)
      .length;

  /// Paused or late partners need a person.
  int get partnerIssues => pausedPartners + latePartners;

  void _logPartner(Partner p, IconData icon, String what, [String? note]) =>
      _trail.add(
        AuditItem(
          record: p.name,
          area: AuditArea.partner,
          entry: AccessEntry(
            kind: AccessKind.change,
            icon: icon,
            who: '$adminName · $adminRole',
            what: what,
            note: note,
            when: stampNow(),
          ),
        ),
      );

  /// Hides the partner from patients at once.
  void pausePartner(String id, String reason) {
    if (partnerStatus(id) != PartnerStatus.active) return;
    final p = demoPartners.firstWhere((p) => p.id == id);
    _paused.add(id);
    _logPartner(p, Symbols.pause_circle_rounded, 'Paused ${p.name}', reason);
    notifyListeners();
  }

  void resumePartner(String id) {
    if (partnerStatus(id) != PartnerStatus.paused) return;
    final p = demoPartners.firstWhere((p) => p.id == id);
    _paused.remove(id);
    _logPartner(p, Symbols.play_circle_rounded, 'Resumed ${p.name}');
    notifyListeners();
  }

  void markReceived(String id, Requirement r) {
    if (partnerStatus(id) != PartnerStatus.pending) return;
    if (receivedFor(id).contains(r)) return;
    final p = demoPartners.firstWhere((p) => p.id == id);
    (_received[id] ??= {}).add(r);
    _logPartner(p, Symbols.task_alt_rounded, 'Marked received: ${r.label}');
    notifyListeners();
  }

  /// Goes live only when every requirement is in.
  bool activatePartner(String id) {
    if (partnerStatus(id) != PartnerStatus.pending) return false;
    if (receivedFor(id).length < Requirement.values.length) return false;
    final p = demoPartners.firstWhere((p) => p.id == id);
    _activated.add(id);
    _logPartner(p, Symbols.storefront_rounded, 'Made ${p.name} live');
    notifyListeners();
    return true;
  }

  void signOut() {
    final api = this.api;
    if (api != null) {
      unawaited(api.signOut());
      _clearSession();
      return;
    }
    _signedIn = false;
    notifyListeners();
  }

  void setOnline(bool value) {
    _online = value;
    notifyListeners();
    if (!isDemo) unawaited(_saveOnline(value));
  }

  Future<void> _saveOnline(bool value) async {
    try {
      final d = await api!.updateDoctorProfile(availableNow: value);
      _online = d.availableNow;
      saveError = null;
    } on n.ApiException catch (e) {
      _online = !value;
      saveError = e.message;
    }
    notifyListeners();
  }
}

/// The profile as it was before a change, to put back if saving fails.
class _ProfileSnap {
  _ProfileSnap(DoctorProfile p)
    : days = [...p.days],
      from = p.from,
      to = p.to,
      video = p.video,
      chat = p.chat,
      videoFee = p.videoFee,
      chatFee = p.chatFee;

  final List<bool> days;
  final TimeOfDay from;
  final TimeOfDay to;
  final bool video;
  final bool chat;
  final int videoFee;
  final int chatFee;

  void restore(DoctorProfile p) {
    p.days.setAll(0, days);
    p
      ..from = from
      ..to = to
      ..video = video
      ..chat = chat
      ..videoFee = videoFee
      ..chatFee = chatFee;
  }
}

class AppScope extends InheritedNotifier<DoctorState> {
  const AppScope({super.key, required DoctorState state, required super.child})
    : super(notifier: state);

  /// Rebuilds the caller when the state changes.
  static DoctorState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For event handlers: reads without subscribing.
  static DoctorState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

class ConsultNotes {
  const ConsultNotes({this.subjective = '', this.plan = ''});
  final String subjective;
  final String plan;
}

/// A consult note in SOAP form. Edited on screen, locked once signed.
class NoteDraft {
  NoteDraft({
    this.subjective = '',
    this.objective = '',
    this.plan = '',
    this.ai,
    List<String>? codes,
    this.safetyAdvice = false,
    this.signedAt,
  }) : codes = codes ?? [];

  String subjective;
  String objective;
  String plan;

  /// Navid Assist's draft, if the patient agreed to AI notes.
  final AiDraft? ai;
  bool get hasAi => ai != null;

  /// The doctor confirmed they read the AI draft.
  bool aiChecked = false;

  /// The doctor changed the AI's words. Kept for the record.
  bool aiEdited = false;

  /// ICD-10 codes. The first is the main diagnosis.
  final List<String> codes;
  bool safetyAdvice;

  /// When it was signed, e.g. "2:58 PM". Null while still a draft.
  String? signedAt;
  bool get signed => signedAt != null;

  bool get aiOk => !hasAi || aiChecked;
  bool get canSign => !signed && aiOk && codes.isNotEmpty && safetyAdvice;
}

/// Availability, consult types and fees. Changes apply to new bookings only.
class DoctorProfile {
  /// Monday first.
  final List<bool> days = [true, true, true, true, true, false, false];
  TimeOfDay from = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay to = const TimeOfDay(hour: 17, minute: 0);
  bool video = true;
  bool chat = true;
  bool urgent = false;

  /// Fees in naira.
  int videoFee = 15000;
  int chatFee = 8000;

  int get dayCount => days.where((d) => d).length;

  int get _minutesPerDay =>
      (to.hour * 60 + to.minute) - (from.hour * 60 + from.minute);

  /// Hours a week, rounded to the half hour.
  double get weeklyHours => (dayCount * _minutesPerDay / 30).round() / 2;

  /// Patients can book only if there is a day and a consult type.
  bool get bookable => dayCount > 0 && (video || chat);

  /// Lowest fee among the consult types that are on.
  int? get fromFee {
    final fees = [if (video) videoFee, if (chat) chatFee];
    if (fees.isEmpty) return null;
    return fees.reduce((a, b) => a < b ? a : b);
  }
}

/// "₦15,000"
String naira(int amount) {
  final s = amount.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '₦$b';
}
