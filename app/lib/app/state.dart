import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../call/call_session.dart';
import '../data/demo_data.dart';
import '../data/from_api.dart';

class Booking {
  const Booking({
    required this.doctor,
    required this.mode,
    required this.day,
    required this.slot,
    required this.reason,
    this.payment,
    this.consultId,
    this.start,
    this.holdUntil,
    this.price,
  });

  final Doctor doctor;
  final ConsultMode mode;
  final BookDay day;
  final String slot;
  final String reason;

  /// Set once the consult is paid for.
  final Payment? payment;

  /// Live only: the consult on the server, when it starts, how long the
  /// slot is held while unpaid, and the total in naira.
  final String? consultId;
  final DateTime? start;
  final DateTime? holdUntil;
  final int? price;

  /// What the patient pays, service fee included.
  int get total => price ?? consultFee(doctor, mode) + serviceFee;

  String get when => '${day.display}, $slot';

  /// The waiting room only opens on the day of the consult.
  bool get isToday => day.label == 'Today';

  Booking paidWith(Payment payment) => Booking(
    doctor: doctor,
    mode: mode,
    day: day,
    slot: slot,
    reason: reason,
    payment: payment,
    consultId: consultId,
    start: start,
    price: price,
  );
}

/// A consult that has ended, kept for the summary screen.
class CompletedConsult {
  const CompletedConsult({
    required this.doctor,
    required this.mode,
    required this.when,
    required this.duration,
    this.rating,
    this.consultId,
    this.ratedBefore = false,
  });

  final Doctor doctor;
  final ConsultMode mode;
  final String when;
  final Duration duration;

  /// Stars from 1 to 5, once the patient rates the consult.
  final int? rating;

  /// Live only: the consult on the server, for its summary and rating.
  final String? consultId;

  /// Rated on an earlier visit to the app (the stars aren't sent back).
  final bool ratedBefore;
  bool get isRated => rating != null || ratedBefore;

  VisitNotes get notes => visitNotes[doctor.specialty]!;

  CompletedConsult withRating(int stars) => CompletedConsult(
    doctor: doctor,
    mode: mode,
    when: when,
    duration: duration,
    rating: stars,
    consultId: consultId,
  );
}

enum PayMethod { card, ussd, transfer, hmo }

extension PayMethodLabel on PayMethod {
  String get label => switch (this) {
    PayMethod.card => 'Card',
    PayMethod.ussd => 'USSD',
    PayMethod.transfer => 'Bank transfer',
    PayMethod.hmo => 'HMO',
  };
}

/// Someone the patient books for: a child, parent or other dependant.
class FamilyMember {
  const FamilyMember({
    required this.name,
    required this.age,
    required this.relation,
    required this.note,
  });

  final String name;
  final int age;

  /// Shown as a tag, e.g. "Child" or "Parent".
  final String relation;
  final String note;

  String get firstName => name.split(' ').first;
  String get initials => name.split(' ').map((p) => p[0]).take(2).join();
}

class AppNotification {
  AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.time,
    required this.route,
    required this.today,
    this.unread = false,
    this.kind = '',
  });

  final String id;

  /// Live only: consult, message, rx, lab, payment, urgent, account.
  final String kind;
  final String title;
  final String body;
  final String time;

  /// Where tapping it goes.
  final String route;
  final bool today;
  bool unread;
}

List<AppNotification> _demoNotifications() => [
  AppNotification(
    id: 'starts',
    title: 'Consult starts in 30 min',
    body: 'Dr. Tunde Bello · Video. Join the waiting room when ready.',
    time: '10:58 AM',
    route: '/waiting',
    today: true,
    unread: true,
  ),
  AppNotification(
    id: 'message',
    title: 'New message from Dr. Adeyemi',
    body: 'Please keep taking the aspirin and do this blood test…',
    time: '9:07 AM',
    route: '/chat',
    today: true,
    unread: true,
  ),
  AppNotification(
    id: 'rx',
    title: 'Prescription sent to pharmacy',
    body: 'Aspirin 75 mg · once daily · 30 days',
    time: '8:40 AM',
    route: '/health?tab=prescriptions',
    today: true,
  ),
  AppNotification(
    id: 'labs',
    title: 'Lab results ready',
    body: 'Full blood count from 18 Nov is in your records.',
    time: 'Mon',
    route: '/health?tab=labs',
    today: false,
  ),
  AppNotification(
    id: 'paid',
    title: 'Payment received',
    body: 'Receipt for your consult with Dr. Kemi Adeyemi.',
    time: '19 Nov',
    route: '/receipt',
    today: false,
  ),
];

/// The app route for a path the server puts on a notification.
String appRouteFor(String server) {
  final p = Uri.tryParse(server)?.pathSegments ?? const <String>[];
  if (p.isEmpty) return '/home';
  final second = p.length > 1 ? p[1] : '';
  final third = p.length > 2 ? p[2] : '';
  return switch (p.first) {
    'consult' when third == 'waiting' => '/waiting',
    'consult' when third == 'summary' => '/summary',
    'health' when second == 'prescriptions' => '/health?tab=prescriptions',
    'health' when second == 'labs' => '/health?tab=labs',
    'health' => '/health',
    'labs' || 'lab-results' => '/health?tab=labs',
    'messages' when second.isNotEmpty =>
      '/chat?c=${Uri.encodeQueryComponent(second)}',
    'messages' => '/chat',
    'profile' when second == 'privacy' && third == 'delete' => '/delete',
    'profile' when second == 'privacy' => '/privacy',
    'family' => '/family',
    'reminders' => '/reminders',
    'support' || 'profile' => '/profile',
    _ => '/home',
  };
}

bool _sameWatDay(DateTime a, DateTime b) {
  final x = inWat(a), y = inWat(b);
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "9:07 AM" today, "Mon" this week, "19 Nov" before that.
String inboxTime(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  if (_sameWatDay(t, n)) return clockLabel(t);
  if (n.difference(t).inDays < 6) return _weekdays[inWat(t).weekday - 1];
  return shortDay(t);
}

/// "19 Nov".
String shortDay(DateTime t) => dateLabel(t).split(' ').take(2).join(' ');

/// "today" or "19 Nov".
String dayOrToday(DateTime t) =>
    _sameWatDay(t, DateTime.now()) ? 'today' : shortDay(t);

class Payment {
  const Payment({
    required this.method,
    required this.amount,
    required this.reference,
    this.id,
  });

  final PayMethod method;
  final int amount;
  final String reference;

  /// Live only: the payment on the server, for its receipt.
  final String? id;
}

/// App-wide state: who is signed in, the doctors, and the consult they booked.
///
/// With [api] set, sign-in and the doctor list come from the Navid API. Without
/// it the app runs on demo data (tests, and builds made without NAVID_API).
class AppState extends ChangeNotifier {
  AppState({
    bool signedIn = false,
    this.phone,
    this.api,
    CallSessionFactory? callSession,
  }) : newCallSession = callSession ?? LiveKitCallSession.new {
    _signedIn = signedIn;
    api?.onSignedOut = _clearSession;
  }

  final NavidApi? api;
  bool get isDemo => api == null;

  /// Makes the connection for a live call (a fake in tests).
  final CallSessionFactory newCallSession;

  late bool _signedIn;
  bool get signedIn => _signedIn;
  String? phone;

  /// The patient's name and Navid ID. Demo values until /me says otherwise.
  String patientFullName = patientName;
  String patientNavidId = patientId;
  String get patientFirst => patientFullName.split(' ').first;
  String get patientInitials {
    final parts = patientFullName.trim().split(RegExp(r'\s+'));
    final letters = parts.where((p) => p.isNotEmpty).map((p) => p[0]).take(2);
    return letters.isEmpty ? '?' : letters.join().toUpperCase();
  }

  /// True for a new account that hasn't given a name yet.
  bool get needsName => !isDemo && patientFullName.trim().isEmpty;

  Booking? _booking;
  Booking? get booking => _booking;

  /// Demo sign-in, and the last step of [verifyCode].
  void signIn(String phoneNumber) {
    phone = phoneNumber;
    _signedIn = true;
    notifyListeners();
  }

  /// Picks up a saved session at launch. Stays signed out if it's gone.
  Future<void> restoreSession() async {
    final api = this.api;
    if (api == null || !await api.restore()) return;
    try {
      _applyMe(await api.me());
      _signedIn = true;
      _afterSignIn();
    } on ApiException catch (e) {
      // Offline at launch: keep the session; screens retry when they load.
      if (e.isNetwork) _signedIn = true;
    }
    notifyListeners();
  }

  /// Texts the code to [phone] (+234…). Returns seconds until a resend.
  Future<int> sendCode(String phone) async {
    final sent = await api!.requestCode(phone);
    return sent.resendIn.inSeconds;
  }

  /// Checks the code and signs in. Throws [ApiException] on a wrong code.
  Future<void> verifyCode(String phone, String code) async {
    final api = this.api!;
    await api.verifyCode(phone, code);
    _applyMe(await api.me());
    signIn(phone);
    _afterSignIn();
  }

  /// Live: true until Home knows whether there's a next or last consult,
  /// so it can show a skeleton instead of jumping.
  bool homeLoading = false;

  void _afterSignIn() {
    homeLoading = true;
    loadDoctors()
        .then((_) async {
          await loadUpcoming();
          await loadLastConsult();
        })
        .whenComplete(() {
          homeLoading = false;
          notifyListeners();
        });
    loadConsent();
    loadNotifications();
  }

  void _applyMe(Me me) {
    final p = me.patient;
    if (p != null) {
      patientFullName = p.fullName;
      patientNavidId = p.navidId;
    }
    phone = me.phone ?? phone;
  }

  /// Saves the name a new patient gives.
  Future<void> saveName(String fullName) async {
    _applyMe(await api!.updateMe(fullName: fullName.trim()));
    notifyListeners();
  }

  void signOut() {
    api?.signOut();
    _clearSession();
  }

  void _clearSession() {
    _signedIn = false;
    phone = null;
    _booking = null;
    _lastConsult = null;
    if (!isDemo) {
      patientFullName = '';
      patientNavidId = '';
      notifications.clear();
      chart = null;
      meds = null;
      labOrders = null;
      pastVisits = null;
      familyRecord = null;
      deletion = null;
      deletionPending = false;
    }
    notifyListeners();
  }

  // ---------- doctors ----------

  /// The directory. Demo doctors until [loadDoctors] brings the real ones.
  late List<Doctor> doctors = isDemo ? demoDoctors : const [];
  bool doctorsLoading = false;
  String? doctorsError;

  /// True when the last request couldn't reach Navid (or the demo is
  /// pretending so). Screens show the offline banner or the no-internet state.
  bool offline = false;
  void setOffline(bool value) {
    if (offline == value) return;
    offline = value;
    notifyListeners();
  }

  bool _doctorsLoaded = false;

  Doctor? doctorById(String id) {
    for (final d in doctors) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Fetches the directory (once, unless [force]). Does nothing in demo mode.
  Future<void> loadDoctors({bool force = false}) async {
    final api = this.api;
    if (api == null || doctorsLoading || (_doctorsLoaded && !force)) return;
    doctorsLoading = true;
    doctorsError = null;
    notifyListeners();
    try {
      final all = <Doctor>[];
      String? cursor;
      do {
        final page = await api.doctors(cursor: cursor, limit: 50);
        all.addAll(page.doctors.map(doctorFromApi));
        cursor = page.nextCursor;
      } while (cursor != null && all.length < 500);
      doctors = all;
      _doctorsLoaded = true;
      offline = false;
    } on ApiException catch (e) {
      doctorsError = e.message;
      offline = e.isNetwork;
    } finally {
      doctorsLoading = false;
      notifyListeners();
    }
  }

  // ---------- booking and paying (live) ----------

  /// The doctor's free times for the next week, as day tiles.
  Future<List<BookDay>> loadSlots(String doctorId, ConsultMode mode) async {
    final now = DateTime.now();
    final slots = await api!.slots(
      doctorId,
      from: now,
      to: now.add(const Duration(days: 7)),
      mode: mode.name,
    );
    return daysFromSlots(slots, now: now);
  }

  /// Holds [b]'s slot on the server while the patient pays.
  Future<void> holdSlot(Booking b) async {
    final c = await api!.book(
      doctorId: b.doctor.id,
      mode: b.mode.name,
      start: b.start!,
      reason: b.reason,
    );
    book(_withConsult(b, c));
  }

  /// Moves the paid consult to [b]'s time. No extra charge.
  Future<void> moveBooking(Booking b) async {
    final c = await api!.reschedule(b.consultId!, b.start!);
    book(_withConsult(b, c));
  }

  Booking _withConsult(Booking b, Consult c) => Booking(
    doctor: b.doctor,
    mode: b.mode,
    day: dayFor(c.start),
    slot: clockLabel(c.start),
    reason: c.reason,
    payment: b.payment,
    consultId: c.id,
    start: c.start,
    holdUntil: c.holdExpiresAt,
    price: c.priceKobo ~/ 100,
  );

  /// Opens a payment for the held consult. USSD needs the [bank] code.
  Future<ApiPayment> startPayment(PayMethod method, {String? bank}) =>
      api!.startPayment(_booking!.consultId!, method.name, bank: bank);

  /// Asks once whether a payment went through, and marks the booking paid
  /// when it did.
  Future<ApiPayment> checkPayment(String id) async {
    final p = await api!.payment(id);
    if (p.isPaid) markPaid(_paymentFromApi(p));
    return p;
  }

  /// Checks every few seconds until the payment is paid or failed, or
  /// [limit] passes.
  Future<ApiPayment> waitForPayment(
    String id, {
    Duration every = const Duration(seconds: 3),
    Duration limit = const Duration(minutes: 3),
  }) async {
    final end = DateTime.now().add(limit);
    while (true) {
      final p = await checkPayment(id);
      if (!p.isPending || DateTime.now().isAfter(end)) return p;
      await Future<void>.delayed(every);
    }
  }

  Payment _paymentFromApi(ApiPayment p) => Payment(
    method: payMethodFromApi(p.method),
    amount: p.amountKobo ~/ 100,
    reference: p.reference,
    id: p.id,
  );

  /// The receipt for the paid booking, or for the latest paid consult.
  /// Null when nothing has been paid yet.
  Future<Receipt?> loadReceipt() async {
    final api = this.api!;
    var id = _booking?.payment?.id;
    if (id == null) {
      for (final p in await api.payments()) {
        if (p.isPaid) {
          id = p.id;
          break;
        }
      }
    }
    return id == null ? null : api.receipt(id);
  }

  /// Picks up the next booked consult after sign-in, for Home.
  Future<void> loadUpcoming() async {
    final api = this.api;
    if (api == null || _booking != null) return;
    try {
      final next = (await api.consults()).consults
          .where(
            (c) =>
                const {'booked', 'waiting', 'in_progress'}.contains(c.status),
          )
          .firstOrNull;
      if (next == null) return;
      Payment? paid;
      for (final p in await api.payments()) {
        if (p.consultId == next.id && p.isPaid) {
          paid = _paymentFromApi(p);
          break;
        }
      }
      if (_booking != null) return;
      _booking = Booking(
        doctor:
            doctorById(next.doctor.id) ??
            doctorFromConsult(next.doctor, next.mode),
        mode: modeFromApi(next.mode) ?? ConsultMode.video,
        day: dayFor(next.start),
        slot: clockLabel(next.start),
        reason: next.reason,
        payment:
            paid ??
            Payment(
              method: PayMethod.card,
              amount: next.priceKobo ~/ 100,
              reference: '',
            ),
        consultId: next.id,
        start: next.start,
        price: next.priceKobo ~/ 100,
      );
      notifyListeners();
    } on ApiException {
      // Home just shows no consult; it isn't worth an error.
    }
  }

  // ---------- the live consult ----------

  /// Enters the waiting room, or, once the doctor has let the patient in,
  /// gets the call. Throws [ApiException] (too_early, consent_needed, ended...).
  Future<LiveConsult> joinConsult() => api!.join(_booking!.consultId!);

  /// The booked consult as the server has it now.
  Future<Consult> refreshConsult() => api!.consult(_booking!.consultId!);

  /// The patient's answer when the doctor asks to record.
  Future<void> decideRecording({required bool allow}) =>
      api!.decideRecording(_booking!.consultId!, allow: allow);

  /// The signed summary for the last consult; null while it's being written.
  Future<VisitSummary?> loadSummary() async {
    final id = _lastConsult?.consultId;
    return id == null ? null : api!.summary(id);
  }

  /// Fetches the latest finished consult for Home and the summary screen.
  Future<void> loadLastConsult() async {
    final api = this.api;
    if (api == null || _lastConsult != null) return;
    try {
      final c = (await api.consults(upcoming: false)).consults
          .where((c) => c.status == 'note_to_sign' || c.status == 'completed')
          .firstOrNull;
      if (c == null || _lastConsult != null) return;
      _lastConsult = _completedFromApi(c);
      notifyListeners();
    } on ApiException {
      // Home just shows no last consult.
    }
  }

  CompletedConsult _completedFromApi(Consult c) {
    final started = c.startedAt;
    final ended = c.endedAt;
    return CompletedConsult(
      doctor: doctorById(c.doctor.id) ?? doctorFromConsult(c.doctor, c.mode),
      mode: modeFromApi(c.mode) ?? ConsultMode.video,
      when: '${dayFor(c.start).display}, ${clockLabel(c.start)}',
      duration: started != null && ended != null
          ? ended.difference(started)
          : Duration.zero,
      consultId: c.id,
      ratedBefore: c.rated,
    );
  }

  /// The call has finished on the server: the booking becomes the last
  /// consult.
  void consultEnded(Consult c) {
    _lastConsult = _completedFromApi(c);
    _booking = null;
    notifyListeners();
  }

  /// Changes one or more settings below and tells listeners.
  void change(VoidCallback fn) {
    fn();
    notifyListeners();
  }

  // Consult choices, set on the consent screen and in Privacy.
  bool consented = false;
  bool recordConsults = false;
  bool aiNotes = false;
  bool shareWithGp = true;
  bool helpResearch = false;
  bool healthTips = false;

  /// Agrees to video care with the chosen settings. Asked once.
  /// Where "Join waiting room" goes: consent comes first, once.
  String get joinRoute => consented ? '/waiting' : '/consent';

  /// Live: saves the answers on the server first.
  Future<void> agreeToCare({
    required bool record,
    required bool ai,
    required bool share,
  }) async {
    await api?.giveConsent(
      recordConsults: record,
      aiNotes: ai,
      shareWithGp: share,
      helpResearch: helpResearch,
    );
    change(() {
      consented = true;
      recordConsults = record;
      aiNotes = ai;
      shareWithGp = share;
    });
  }

  /// Picks up consent given on an earlier visit.
  Future<void> loadConsent() async {
    try {
      final c = await api?.currentConsent();
      if (c == null) return;
      change(() {
        consented = c.current;
        recordConsults = c.recordConsults;
        aiNotes = c.aiNotes;
        shareWithGp = c.shareWithGp;
        helpResearch = c.helpResearch;
      });
    } on ApiException {
      // The consent screen asks again if needed; the server checks too.
    }
  }

  // Display and language.
  /// Extra text size for Navid only. Null follows the phone.
  double? textScale;
  ThemeMode themeMode = ThemeMode.system;
  bool reduceMotion = false;
  bool vibrateAlerts = true;
  String language = 'English';
  bool matchDoctorLanguage = true;

  // Data and connection.
  bool lowData = false;
  bool faceIdLock = false;

  final family = <FamilyMember>[
    const FamilyMember(
      name: 'Chidi Okafor',
      age: 12,
      relation: 'Child',
      note: 'You’re the guardian. You join every call.',
    ),
    const FamilyMember(
      name: 'Ngozi Okafor',
      age: 71,
      relation: 'Parent',
      note: 'She agreed by SMS on 2 Oct. She can remove you.',
    ),
  ];

  void addFamily(FamilyMember member) => change(() => family.add(member));

  late final List<AppNotification> notifications = isDemo
      ? _demoNotifications()
      : [];
  int get unreadCount => notifications.where((n) => n.unread).length;
  bool notificationsLoading = false;
  String? notificationsError;

  /// Live: fetches the inbox. Does nothing in demo mode.
  Future<void> loadNotifications() async {
    final api = this.api;
    if (api == null || notificationsLoading) return;
    notificationsLoading = true;
    notificationsError = null;
    notifyListeners();
    try {
      final page = await api.notifications();
      final now = DateTime.now();
      notifications
        ..clear()
        ..addAll([
          for (final n in page.items)
            AppNotification(
              id: n.id,
              kind: n.kind,
              title: n.title,
              body: n.body,
              time: inboxTime(n.createdAt, now: now),
              route: appRouteFor(n.route),
              today: _sameWatDay(n.createdAt, now),
              unread: !n.read,
            ),
        ]);
    } on ApiException catch (e) {
      notificationsError = e.message;
    } finally {
      notificationsLoading = false;
      notifyListeners();
    }
  }

  void markRead(String id) {
    var changed = false;
    change(() {
      for (final n in notifications) {
        if (n.id == id && n.unread) {
          n.unread = false;
          changed = true;
        }
      }
    });
    if (changed) api?.markNotificationRead(id).ignore();
  }

  void markAllRead() {
    change(() {
      for (final n in notifications) {
        n.unread = false;
      }
    });
    api?.markAllNotificationsRead().ignore();
  }

  // ---------- health record (live) ----------

  Chart? chart;
  List<TodayMed>? meds;
  List<LabOrder>? labOrders;
  List<Consult>? pastVisits;
  bool healthLoading = false;
  String? healthError;

  /// Fetches readings, medicines, lab orders and past visits.
  Future<void> loadHealth() async {
    final api = this.api;
    if (api == null || healthLoading) return;
    healthLoading = true;
    healthError = null;
    notifyListeners();
    try {
      chart = await api.chart();
      meds = await api.todayMeds();
      labOrders = await api.labs();
      pastVisits = (await api.consults(upcoming: false)).consults;
    } on ApiException catch (e) {
      healthError = e.message;
    } finally {
      healthLoading = false;
      notifyListeners();
    }
  }

  /// Ticks today's dose of [med], or unticks it. Throws [ApiException].
  Future<void> setMedTaken(TodayMed med, bool taken) async {
    void put(bool t) {
      final list = meds;
      if (list == null) return;
      change(() {
        meds = [
          for (final m in list)
            m.itemId == med.itemId
                ? TodayMed(
                    itemId: m.itemId,
                    drugName: m.drugName,
                    dose: m.dose,
                    frequency: m.frequency,
                    instructions: m.instructions,
                    doctorName: m.doctorName,
                    day: m.day,
                    days: m.days,
                    taken: t,
                  )
                : m,
        ];
      });
    }

    put(taken);
    try {
      await api!.setTaken(med.itemId, taken: taken);
    } on ApiException {
      put(!taken);
      rethrow;
    }
  }

  /// Makes a past visit the one the summary screen shows.
  void viewVisit(Consult c) =>
      change(() => _lastConsult = _completedFromApi(c));

  // ---------- family (live) ----------

  Family? familyRecord;
  bool familyLoading = false;
  String? familyError;

  Future<void> loadFamily() async {
    final api = this.api;
    if (api == null || familyLoading) return;
    familyLoading = true;
    familyError = null;
    notifyListeners();
    try {
      familyRecord = await api.family();
    } on ApiException catch (e) {
      familyError = e.message;
    } finally {
      familyLoading = false;
      notifyListeners();
    }
  }

  /// Adds a child at once, or texts an adult to agree. Throws [ApiException].
  Future<void> addFamilyLive({
    required String relation,
    required String fullName,
    DateTime? dateOfBirth,
    String? phone,
  }) async {
    final d = dateOfBirth;
    await api!.addFamilyMember(
      relation: relation,
      fullName: fullName,
      dateOfBirth: d == null
          ? null
          : '${d.year.toString().padLeft(4, '0')}-'
                '${d.month.toString().padLeft(2, '0')}-'
                '${d.day.toString().padLeft(2, '0')}',
      phone: phone,
    );
    await loadFamily();
  }

  /// [action] is accept, decline or cancel. Throws [ApiException].
  Future<void> answerInvite(String id, String action) async {
    await api!.answerInvite(id, action);
    await loadFamily();
  }

  // ---------- account deletion (live) ----------

  Deletion? deletion;

  Future<Deletion> loadDeletion() async {
    final d = await api!.deletion();
    change(() {
      deletion = d;
      deletionPending = d.pending;
    });
    return d;
  }

  Future<void> sendDeleteCode() => api!.sendDeleteCode();

  /// Throws [ApiException] on a wrong code.
  Future<void> confirmDeletion(String code) async {
    final d = await api!.deleteAccount(code);
    change(() {
      deletion = d;
      deletionPending = true;
    });
  }

  Future<void> keepAccount() async {
    final d = await api!.keepAccount();
    change(() {
      deletion = d;
      deletionPending = false;
    });
  }

  /// The signed-in number with the middle hidden: "+234 ••• 4821".
  String get phoneMasked {
    final p = phone;
    if (isDemo || p == null || p.length < 4) return patientPhoneMasked;
    return '+234 ••• ${p.substring(p.length - 4)}';
  }

  // Desktop Messages: unread doctor messages per thread, and what the
  // patient sent from the web this session.
  final chatUnread = <String, int>{'adeyemi': 2};
  final chatSent = <String, List<String>>{};
  int get unreadMessages => chatUnread.values.fold(0, (a, b) => a + b);

  void openThread(String doctorId) {
    if ((chatUnread[doctorId] ?? 0) == 0) return;
    change(() => chatUnread.remove(doctorId));
  }

  void sendMessage(String doctorId, String text) =>
      change(() => (chatSent[doctorId] ??= []).add(text));

  // Medicines ticked off today on the desktop home.
  final medsTaken = <String>{'asp'};
  void toggleMed(String id) => change(
    () => medsTaken.contains(id) ? medsTaken.remove(id) : medsTaken.add(id),
  );

  /// Set when the patient asks to delete their account. They can undo it
  /// for 30 days.
  bool deletionPending = false;

  void requestDeletion() => change(() => deletionPending = true);
  void undoDeletion() => change(() => deletionPending = false);

  /// Cancels the next consult. Any payment is refunded.
  void cancelBooking() => change(() => _booking = null);

  void book(Booking booking) {
    _booking = booking;
    notifyListeners();
  }

  CompletedConsult? _lastConsult;
  CompletedConsult? get lastConsult => _lastConsult;

  /// Ends the live consult: it moves from "next" to "last".
  void endConsult({
    required Doctor doctor,
    required ConsultMode mode,
    required String when,
    required Duration duration,
  }) {
    _lastConsult = CompletedConsult(
      doctor: doctor,
      mode: mode,
      when: when,
      duration: duration,
    );
    _booking = null;
    notifyListeners();
  }

  /// Live: sends the rating first. Throws [ApiException] (cannot_rate while
  /// the summary is unsigned, already_rated).
  Future<void> rateLastConsult(int stars, {String comment = ''}) async {
    final last = _lastConsult;
    if (last == null) return;
    final id = last.consultId;
    if (api != null && id != null) {
      await api!.rate(id, stars, comment: comment);
    }
    _lastConsult = last.withRating(stars);
    notifyListeners();
  }

  void markPaid(Payment payment) {
    final booking = _booking;
    if (booking == null) return;
    _booking = booking.paidWith(payment);
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  /// Rebuilds the caller when the state changes.
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For event handlers: reads without subscribing.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
