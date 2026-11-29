import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'admin.dart';
import 'clinical.dart';
import 'doctor.dart';
import 'models.dart';
import 'records.dart';

/// An error the API sent back, or a network failure (status 0).
class ApiException implements Exception {
  const ApiException(this.status, this.code, this.message, [this.details]);

  /// No connection, timeout or an answer that wasn't JSON.
  const ApiException.network([String? message])
    : status = 0,
      code = 'network',
      message =
          message ?? "Can't reach Navid. Check your connection and try again.",
      details = null;

  final int status;

  /// Machine-readable, e.g. "bad_code" or "slot_taken".
  final String code;

  /// Plain words, safe to show the person.
  final String message;
  final Object? details;

  bool get isNetwork => status == 0;

  @override
  String toString() => 'ApiException($status, $code, $message)';
}

/// Where the sign-in tokens live between app launches. The apps use secure
/// storage; tests use [MemoryTokenStore].
abstract class TokenStore {
  Future<Tokens?> read();
  Future<void> write(Tokens tokens);
  Future<void> clear();
}

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this._tokens]);
  Tokens? _tokens;

  @override
  Future<Tokens?> read() async => _tokens;
  @override
  Future<void> write(Tokens tokens) async => _tokens = tokens;
  @override
  Future<void> clear() async => _tokens = null;
}

/// The Navid API. One per app.
class NavidApi {
  NavidApi({
    required Uri baseUrl,
    TokenStore? tokens,
    http.Client? httpClient,
    this.deviceName,
    this.platform,
    this.timeout = const Duration(seconds: 20),
  }) : _base = baseUrl,
       _store = tokens ?? MemoryTokenStore(),
       _http = httpClient ?? http.Client();

  final Uri _base;
  final TokenStore _store;
  final http.Client _http;
  final String? deviceName;
  final String? platform; // android, ios, web
  final Duration timeout;

  Tokens? _tokens;
  Future<Tokens?>? _refreshing;
  static const _signedOut = ApiException(
    401,
    'signed_out',
    'Please sign in again.',
  );

  /// Called when the session can't be renewed and the person must sign in again.
  void Function()? onSignedOut;

  /// Loads saved tokens. True when there is a session to try.
  Future<bool> restore() async {
    _tokens = await _store.read();
    return _tokens != null && _tokens!.refreshExpiresAt.isAfter(DateTime.now());
  }

  bool get hasSession => _tokens != null;

  // ---------- sign-in ----------

  /// Texts a 6-digit code to a patient's phone.
  Future<CodeSent> requestCode(String phone) async => CodeSent.fromJson(
    await _call('POST', '/v1/auth/otp', body: {'phone': phone}, auth: false),
  );

  /// Checks the code. Signs the patient in (and makes the account if new).
  Future<bool> verifyCode(String phone, String code) async {
    final j = await _call(
      'POST',
      '/v1/auth/otp/verify',
      body: {'phone': phone, 'code': code, ..._device},
      auth: false,
    );
    await _keep(Tokens.fromJson(j));
    return j['new_user'] == true;
  }

  /// A clinician or staff sign-in: folio number or email, and password.
  Future<Challenge> login(String identifier, String password) async =>
      Challenge.fromJson(
        await _call(
          'POST',
          '/v1/auth/login',
          body: {'identifier': identifier, 'password': password},
          auth: false,
        ),
      );

  /// The second step after [login]: authenticator or SMS code.
  Future<void> secondStep(String challengeId, String code) async {
    final j = await _call(
      'POST',
      '/v1/auth/2fa',
      body: {'challenge_id': challengeId, 'code': code, ..._device},
      auth: false,
    );
    await _keep(Tokens.fromJson(j));
  }

  Future<void> signOut() async {
    if (_tokens != null) {
      try {
        await _call('POST', '/v1/auth/logout', allowRetry: false);
      } on ApiException {
        // Signed out here either way.
      }
    }
    _tokens = null;
    await _store.clear();
  }

  Future<Me> me() async => Me.fromJson(await _call('GET', '/v1/me'));

  Future<Me> updateMe({
    String? fullName,
    String? dateOfBirth,
    String? sex,
    String? language,
  }) async => Me.fromJson(
    await _call(
      'PATCH',
      '/v1/me',
      body: {
        'full_name': ?fullName,
        'date_of_birth': ?dateOfBirth,
        'sex': ?sex,
        'language': ?language,
      },
    ),
  );

  /// Starts authenticator setup. Not used for sign-in until [confirmTotp].
  Future<TotpSetup> startTotp() async =>
      TotpSetup.fromJson(await _call('POST', '/v1/me/totp'));

  /// Turns the authenticator on with a code from the app.
  Future<void> confirmTotp(String code) async =>
      _call('POST', '/v1/me/totp/confirm', body: {'code': code.trim()});

  // ---------- admin console ----------

  /// Who I am in the console and what my role allows.
  Future<AdminMe> adminMe() async =>
      AdminMe.fromJson(await _call('GET', '/v1/admin/me'));

  /// Sets a new password. Every other device is signed out.
  Future<void> changeAdminPassword(String current, String next) => _call(
    'POST',
    '/v1/admin/me/password',
    body: {'current_password': current, 'new_password': next},
  );

  /// Signs out my other devices, or just [sessionId]. Returns how many.
  Future<int> signOutOtherDevices({String? sessionId}) async {
    final j = await _call(
      'POST',
      '/v1/admin/me/sign-out-others',
      body: {'session_id': ?sessionId},
    );
    return j['ended'] as int? ?? 0;
  }

  Future<AdminStaffList> adminStaff() async =>
      AdminStaffList.fromJson(await _call('GET', '/v1/admin/staff'));

  Future<AdminInvite> inviteAdmin({
    required String name,
    required String email,
    required String phone,
    required String role,
  }) async => AdminInvite.fromJson(
    await _call(
      'POST',
      '/v1/admin/staff',
      body: {'name': name, 'email': email, 'phone': phone, 'role': role},
    ),
  );

  String _staffPath(String id, [String tail = '']) =>
      '/v1/admin/staff/${Uri.encodeComponent(id)}$tail';

  Future<AdminInvite> resendAdminInvite(String id) async =>
      AdminInvite.fromJson(await _call('POST', _staffPath(id, '/invite')));

  Future<AdminStaff> setAdminRole(String id, String role) async =>
      AdminStaff.fromJson(
        await _call('PATCH', _staffPath(id), body: {'role': role}),
      );

  /// Null when an unused invite was cancelled (the account is gone).
  Future<AdminStaff?> disableAdmin(String id, {String reason = ''}) async {
    final j = await _call(
      'POST',
      _staffPath(id, '/disable'),
      body: {'reason': reason},
    );
    final s = j['staff'];
    return s == null ? null : AdminStaff.fromJson(s as Map<String, dynamic>);
  }

  Future<AdminStaff> enableAdmin(String id) async =>
      AdminStaff.fromJson(await _call('POST', _staffPath(id, '/enable')));

  Future<AdminStaff> resetAdminAuthenticator(String id) async =>
      AdminStaff.fromJson(
        await _call('POST', _staffPath(id, '/reset-authenticator')),
      );

  /// Who an invite link is for. No sign-in needed.
  Future<AdminInviteInfo> checkAdminInvite(String token) async =>
      AdminInviteInfo.fromJson(
        await _call(
          'POST',
          '/v1/admin-invite/check',
          body: {'token': token},
          auth: false,
        ),
      );

  /// Sets the new admin's password from their invite link.
  Future<AdminInviteInfo> acceptAdminInvite(
    String token,
    String password,
  ) async => AdminInviteInfo.fromJson(
    await _call(
      'POST',
      '/v1/admin-invite/accept',
      body: {'token': token, 'password': password},
      auth: false,
    ),
  );

  /// status: empty (approved and suspended), approved, suspended, rejected
  /// or all.
  Future<List<AdminDoctor>> adminDoctors({String? status, String? q}) async {
    final j = await _call(
      'GET',
      '/v1/admin/doctors/all',
      query: {'status': ?status, 'q': ?q},
    );
    return [
      for (final d in (j['doctors'] as List? ?? const []))
        AdminDoctor.fromJson(d as Map<String, dynamic>),
    ];
  }

  String _doctorPath(String id, [String tail = '']) =>
      '/v1/admin/doctors/${Uri.encodeComponent(id)}$tail';

  Future<AdminDoctorDetail> adminDoctor(String id) async =>
      AdminDoctorDetail.fromJson(await _call('GET', _doctorPath(id)));

  Future<AdminDoctorDetail> _doctorChange(
    String id,
    String tail,
    String reason,
  ) async {
    final j = await _call(
      'POST',
      _doctorPath(id, tail),
      body: {'reason': reason},
    );
    return AdminDoctorDetail.fromJson(j['doctor'] as Map<String, dynamic>);
  }

  /// Signs the doctor out and stops new bookings. Their booked consults stay.
  Future<AdminDoctorDetail> suspendDoctor(String id, String reason) =>
      _doctorChange(id, '/suspend', reason);

  Future<AdminDoctorDetail> reinstateDoctor(String id, {String reason = ''}) =>
      _doctorChange(id, '/reinstate', reason);

  /// Search by Navid ID, phone, email or name (2 characters at least).
  Future<List<AdminPatient>> adminPatients(String q) async {
    final j = await _call('GET', '/v1/admin/patients', query: {'q': q});
    return [
      for (final p in (j['patients'] as List? ?? const []))
        AdminPatient.fromJson(p as Map<String, dynamic>),
    ];
  }

  String _patientPath(String id, [String tail = '']) =>
      '/v1/admin/patients/${Uri.encodeComponent(id)}$tail';

  Future<AdminPatientDetail> adminPatient(String id) async =>
      AdminPatientDetail.fromJson(await _call('GET', _patientPath(id)));

  Future<AdminPatientDetail> suspendPatient(String id, String reason) async =>
      AdminPatientDetail.fromJson(
        await _call(
          'POST',
          _patientPath(id, '/suspend'),
          body: {'reason': reason},
        ),
      );

  Future<AdminPatientDetail> reactivatePatient(
    String id, {
    String reason = '',
  }) async => AdminPatientDetail.fromJson(
    await _call(
      'POST',
      _patientPath(id, '/reactivate'),
      body: {'reason': reason},
    ),
  );

  Future<AdminPatientDetail> signOutPatient(String id) async =>
      AdminPatientDetail.fromJson(
        await _call('POST', _patientPath(id, '/sign-out')),
      );

  /// view: upcoming, today, past, cancelled or all. q: Navid ID, a name or
  /// a consult id.
  Future<List<AdminConsult>> adminConsults({
    String view = 'upcoming',
    String q = '',
    String? doctorId,
    String? patientId,
  }) async {
    final j = await _call(
      'GET',
      '/v1/admin/consults',
      query: {
        'view': view,
        if (q.isNotEmpty) 'q': q,
        'doctor': ?doctorId,
        'patient': ?patientId,
      },
    );
    return [
      for (final c in (j['consults'] as List? ?? const []))
        AdminConsult.fromJson(c as Map<String, dynamic>),
    ];
  }

  String _consultPath(String id, [String tail = '']) =>
      '/v1/admin/consults/${Uri.encodeComponent(id)}$tail';

  /// Opening a consult is logged against the patient.
  Future<AdminConsultDetail> adminConsult(String id) async =>
      AdminConsultDetail.fromJson(await _call('GET', _consultPath(id)));

  /// Cancels a booked consult. With [refund], everything paid goes back;
  /// over ₦20,000 a second admin approves it.
  Future<AdminConsultDetail> cancelConsult(
    String id,
    String reason, {
    bool refund = false,
  }) async => AdminConsultDetail.fromJson(
    await _call(
      'POST',
      _consultPath(id, '/cancel'),
      body: {'reason': reason, 'refund': refund},
    ),
  );

  Map<String, String> _paymentQuery(
    String? status,
    String? from,
    String? to,
    String q,
  ) => {'status': ?status, 'from': ?from, 'to': ?to, if (q.isNotEmpty) 'q': q};

  /// Newest first. from and to are YYYY-MM-DD in Lagos.
  Future<AdminPaymentList> adminPayments({
    String? status,
    String? from,
    String? to,
    String q = '',
  }) async => AdminPaymentList.fromJson(
    await _call(
      'GET',
      '/v1/admin/payments',
      query: _paymentQuery(status, from, to, q),
    ),
  );

  /// Up to 5,000 payments as CSV text. The export is logged.
  Future<String> adminPaymentsCsv({
    String? status,
    String? from,
    String? to,
    String q = '',
  }) async {
    final query = {'format': 'csv', ..._paymentQuery(status, from, to, q)};
    if (_tokens == null) throw _signedOut;
    var res = await _send('GET', '/v1/admin/payments', null, query, true);
    if (res.statusCode == 401) {
      if (await _refresh() == null) throw _signedOut;
      res = await _send('GET', '/v1/admin/payments', null, query, true);
    }
    if (res.statusCode >= 400) _decode(res);
    return utf8.decode(res.bodyBytes);
  }

  Future<AdminSettings> adminSettings() async =>
      AdminSettings.fromJson(await _call('GET', '/v1/admin/settings'));

  /// Only the fields given change. Fees are in kobo.
  Future<AdminSettings> updateAdminSettings({
    bool? bookingsPaused,
    String? pauseMessage,
    int? feeMinKobo,
    int? feeMaxKobo,
  }) async => AdminSettings.fromJson(
    await _call(
      'PATCH',
      '/v1/admin/settings',
      body: {
        'bookings_paused': ?bookingsPaused,
        'pause_message': ?pauseMessage,
        'fee_min_kobo': ?feeMinKobo,
        'fee_max_kobo': ?feeMaxKobo,
      },
    ),
  );

  Future<AdminAnnouncementList> adminAnnouncements() async =>
      AdminAnnouncementList.fromJson(
        await _call('GET', '/v1/admin/announcements'),
      );

  /// audience: patients, doctors or everyone.
  Future<AdminAnnouncement> sendAnnouncement({
    required String audience,
    required String title,
    required String body,
  }) async => AdminAnnouncement.fromJson(
    await _call(
      'POST',
      '/v1/admin/announcements',
      body: {'audience': audience, 'title': title, 'body': body},
    ),
  );

  /// period: today, week or month.
  Future<AdminOverview> adminOverview(String period) async =>
      AdminOverview.fromJson(
        await _call('GET', '/v1/admin/overview', query: {'period': period}),
      );

  Future<AdminApplicantList> adminApplicants() async =>
      AdminApplicantList.fromJson(await _call('GET', '/v1/admin/doctors'));

  /// decision: approved, asked_more or rejected. [checks] needs every check.
  Future<AdminReviewResult> reviewApplicant(
    String doctorId, {
    required String decision,
    required Map<String, bool> checks,
    String? reason,
  }) async => AdminReviewResult.fromJson(
    await _call(
      'POST',
      '/v1/admin/doctors/${Uri.encodeComponent(doctorId)}/review',
      body: {'decision': decision, 'checks': checks, 'reason': ?reason},
    ),
  );

  /// filter: all, refunds, complaints or tech. status: open, waiting,
  /// escalated or resolved; left out, resolved ones are hidden.
  Future<List<AdminTicket>> adminTickets({
    String filter = 'all',
    String? status,
  }) async {
    final j = await _call(
      'GET',
      '/v1/admin/support',
      query: {'filter': filter, 'status': ?status},
    );
    return [
      for (final t in (j['tickets'] as List? ?? const []))
        AdminTicket.fromJson(t as Map<String, dynamic>),
    ];
  }

  /// Opening a ticket is logged.
  Future<AdminTicketDetail> adminTicket(String id) async =>
      AdminTicketDetail.fromJson(
        await _call('GET', '/v1/admin/support/${Uri.encodeComponent(id)}'),
      );

  /// A reply to the person sets the ticket to waiting and tells them.
  /// [internal] notes stay between admins.
  Future<AdminTicketMessage> replyTicket(
    String id,
    String body, {
    bool internal = false,
  }) async => AdminTicketMessage.fromJson(
    await _call(
      'POST',
      '/v1/admin/support/${Uri.encodeComponent(id)}/reply',
      body: {'body': body, 'internal': internal},
    ),
  );

  Future<AdminTicket> updateTicket(
    String id, {
    String? status,
    String? kind,
    bool assignToMe = false,
    bool unassign = false,
  }) async => AdminTicket.fromJson(
    await _call(
      'PATCH',
      '/v1/admin/support/${Uri.encodeComponent(id)}',
      body: {
        'status': ?status,
        'kind': ?kind,
        'assign_to_me': assignToMe,
        'unassign': unassign,
      },
    ),
  );

  /// Refunds still waiting on a decision, unless [status] says otherwise.
  Future<List<AdminRefund>> adminRefunds({String? status}) async {
    final j = await _call(
      'GET',
      '/v1/admin/refunds',
      query: {'status': ?status},
    );
    return [
      for (final r in (j['refunds'] as List? ?? const []))
        AdminRefund.fromJson(r as Map<String, dynamic>),
    ];
  }

  /// Up to ₦20,000 it's approved at once; above that a second admin must
  /// approve it.
  Future<AdminRefund> requestRefund({
    required String paymentId,
    required String ticketId,
    required int amountKobo,
    required String reason,
  }) async => AdminRefund.fromJson(
    await _call(
      'POST',
      '/v1/admin/refunds',
      body: {
        'payment_id': paymentId,
        'ticket_id': ticketId,
        'amount_kobo': amountKobo,
        'reason': reason,
      },
    ),
  );

  Future<AdminRefund> approveRefund(String id) async => AdminRefund.fromJson(
    await _call('POST', '/v1/admin/refunds/${Uri.encodeComponent(id)}/approve'),
  );

  Future<AdminRefund> rejectRefund(String id, String reason) async =>
      AdminRefund.fromJson(
        await _call(
          'POST',
          '/v1/admin/refunds/${Uri.encodeComponent(id)}/reject',
          body: {'reason': reason},
        ),
      );

  /// type: pharmacy or lab.
  Future<List<AdminPartner>> adminPartners({String? type}) async {
    final j = await _call('GET', '/v1/admin/partners', query: {'type': ?type});
    return [
      for (final p in (j['partners'] as List? ?? const []))
        AdminPartner.fromJson(p as Map<String, dynamic>),
    ];
  }

  Future<AdminPartner> addPartner({
    required String type,
    required String name,
    required String area,
    String address = '',
    String phone = '',
  }) async => AdminPartner.fromJson(
    await _call(
      'POST',
      '/v1/admin/partners',
      body: {
        'type': type,
        'name': name,
        'area': area,
        'address': address,
        'phone': phone,
      },
    ),
  );

  /// [status]: active (needs every requirement in) or paused (needs a
  /// [reason]).
  Future<AdminPartner> updatePartner(
    String id, {
    List<String>? received,
    String? status,
    String reason = '',
  }) async => AdminPartner.fromJson(
    await _call(
      'PATCH',
      '/v1/admin/partners/${Uri.encodeComponent(id)}',
      body: {'received': ?received, 'status': ?status, 'reason': reason},
    ),
  );

  /// One page of the access log, newest first. Viewing it is logged.
  /// area: chart, application, support, partner, audit_log or payment.
  /// action: view, change, emergency, export or decision.
  Future<AdminAuditPage> adminAudit({
    String? before,
    String? area,
    String? action,
  }) async => AdminAuditPage.fromJson(
    await _call(
      'GET',
      '/v1/admin/audit',
      query: {'before': ?before, 'area': ?area, 'action': ?action},
    ),
  );

  /// The whole filtered log as CSV text. The export is logged.
  Future<String> adminAuditCsv({String? area, String? action}) async {
    final query = {'format': 'csv', 'area': ?area, 'action': ?action};
    if (_tokens == null) throw _signedOut;
    var res = await _send('GET', '/v1/admin/audit', null, query, true);
    if (res.statusCode == 401) {
      if (await _refresh() == null) throw _signedOut;
      res = await _send('GET', '/v1/admin/audit', null, query, true);
    }
    if (res.statusCode >= 400) _decode(res);
    return utf8.decode(res.bodyBytes);
  }

  // ---------- doctors ----------

  Future<DoctorPage> doctors({
    String? query,
    String? specialty,
    String? mode,
    bool availableNow = false,
    String? cursor,
    int? limit,
  }) async => DoctorPage.fromJson(
    await _call(
      'GET',
      '/v1/doctors',
      query: {
        'q': ?query,
        'specialty': ?specialty,
        'mode': ?mode,
        if (availableNow) 'available_now': 'true',
        'cursor': ?cursor,
        if (limit != null) 'limit': '$limit',
      },
      auth: false,
    ),
  );

  Future<ApiDoctor> doctor(String id) async => ApiDoctor.fromJson(
    await _call('GET', '/v1/doctors/${Uri.encodeComponent(id)}', auth: false),
  );

  // ---------- consults ----------

  Future<ConsultPage> consults({bool upcoming = true, String? cursor}) async =>
      ConsultPage.fromJson(
        await _call(
          'GET',
          '/v1/consults',
          query: {'scope': upcoming ? 'upcoming' : 'past', 'cursor': ?cursor},
        ),
      );

  Future<Consult> consult(String id) async => Consult.fromJson(
    await _call('GET', '/v1/consults/${Uri.encodeComponent(id)}'),
  );

  /// Free times for a doctor between [from] and [to] (a week at most).
  Future<List<Slot>> slots(
    String doctorId, {
    DateTime? from,
    DateTime? to,
    String? mode,
  }) async {
    final j = await _call(
      'GET',
      '/v1/doctors/${Uri.encodeComponent(doctorId)}/slots',
      query: {
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
        'mode': ?mode,
      },
      auth: false,
    );
    return [
      for (final s in (j['slots'] as List? ?? const []))
        Slot.fromJson(s as Map<String, dynamic>),
    ];
  }

  /// Holds a slot while the patient pays. Asking again for the same slot
  /// during the hold returns the same consult.
  Future<Consult> book({
    required String doctorId,
    required String mode,
    required DateTime start,
    required String reason,
    List<String> redFlags = const [],
    String? patientId,
  }) async => Consult.fromJson(
    await _call(
      'POST',
      '/v1/consults',
      body: {
        'doctor_id': doctorId,
        'patient_id': ?patientId,
        'mode': mode,
        'start': start.toUtc().toIso8601String(),
        'reason': reason,
        'triage': {'red_flags': redFlags},
      },
    ),
  );

  /// Moves a paid consult to a new time. No extra charge.
  Future<Consult> reschedule(String consultId, DateTime start) async =>
      Consult.fromJson(
        await _call(
          'POST',
          '/v1/consults/${Uri.encodeComponent(consultId)}/reschedule',
          body: {'start': start.toUtc().toIso8601String()},
        ),
      );

  // ---------- the live consult ----------

  /// The latest consent answers, or null when none are on file.
  Future<Consent?> currentConsent() async {
    try {
      return Consent.fromJson(await _call('GET', '/v1/consents/current'));
    } on ApiException catch (e) {
      if (e.code == 'no_consent') return null;
      rethrow;
    }
  }

  Future<Consent> giveConsent({
    required bool recordConsults,
    required bool aiNotes,
    required bool shareWithGp,
    bool helpResearch = false,
  }) async => Consent.fromJson(
    await _call(
      'POST',
      '/v1/consents',
      body: {
        'record_consults': recordConsults,
        'ai_notes': aiNotes,
        'share_with_gp': shareWithGp,
        'help_research': helpResearch,
      },
    ),
  );

  /// Enters the waiting room. Call again to hear whether the doctor has let
  /// the patient in: the answer then carries the call.
  Future<LiveConsult> join(String consultId) async => LiveConsult.fromJson(
    await _call('POST', '/v1/consults/${Uri.encodeComponent(consultId)}/join'),
  );

  /// The patient's answer when the doctor asks to record.
  Future<Consult> decideRecording(
    String consultId, {
    required bool allow,
  }) async => Consult.fromJson(
    await _call(
      'POST',
      '/v1/consults/${Uri.encodeComponent(consultId)}/recording',
      body: {'allow': allow},
    ),
  );

  /// The signed visit summary, or null while the doctor is still writing it.
  Future<VisitSummary?> summary(String consultId) async {
    try {
      return VisitSummary.fromJson(
        await _call(
          'GET',
          '/v1/consults/${Uri.encodeComponent(consultId)}/summary',
        ),
      );
    } on ApiException catch (e) {
      if (e.code == 'summary_not_ready') return null;
      rethrow;
    }
  }

  /// Rates a completed consult, once.
  Future<void> rate(String consultId, int stars, {String comment = ''}) =>
      _call(
        'POST',
        '/v1/consults/${Uri.encodeComponent(consultId)}/rating',
        body: {'stars': stars, 'comment': comment},
      );

  // ---------- messages ----------

  /// The chat with the doctor for a consult, opened if it isn't yet.
  Future<Conversation> consultConversation(String consultId) async =>
      Conversation.fromJson(
        await _call(
          'POST',
          '/v1/consults/${Uri.encodeComponent(consultId)}/conversation',
        ),
      );

  /// The newest messages first.
  Future<List<ChatMsg>> messages(
    String conversationId, {
    int limit = 50,
  }) async {
    final j = await _call(
      'GET',
      '/v1/conversations/${Uri.encodeComponent(conversationId)}/messages',
      query: {'limit': '$limit'},
    );
    return [
      for (final m in (j['messages'] as List? ?? const []))
        ChatMsg.fromJson(m as Map<String, dynamic>),
    ];
  }

  /// Sends a message. Retrying with the same [clientId] never sends twice.
  Future<ChatMsg> sendMessage(
    String conversationId,
    String body, {
    required String clientId,
  }) async => ChatMsg.fromJson(
    await _call(
      'POST',
      '/v1/conversations/${Uri.encodeComponent(conversationId)}/messages',
      body: {'client_id': clientId, 'body': body},
    ),
  );

  /// Marks the conversation read up to now.
  Future<void> markRead(String conversationId) => _call(
    'POST',
    '/v1/conversations/${Uri.encodeComponent(conversationId)}/read',
  );

  /// The patient's chats, newest first.
  Future<List<ConversationRow>> conversations() async {
    final j = await _call('GET', '/v1/conversations');
    return [
      for (final c in (j['conversations'] as List? ?? const []))
        ConversationRow.fromJson(c as Map<String, dynamic>),
    ];
  }

  // ---------- notifications ----------

  Future<NotificationPage> notifications({String? cursor}) async =>
      NotificationPage.fromJson(
        await _call('GET', '/v1/notifications', query: {'cursor': ?cursor}),
      );

  Future<void> markNotificationRead(String id) =>
      _call('POST', '/v1/notifications/${Uri.encodeComponent(id)}/read');

  Future<void> markAllNotificationsRead() =>
      _call('POST', '/v1/notifications/read-all');

  // ---------- doctor side ----------

  /// The signed-in doctor's consults today and who is waiting.
  Future<DoctorToday> doctorToday() async =>
      DoctorToday.fromJson(await _call('GET', '/v1/d/today'));

  Future<List<Hours>> availability() async =>
      _hours(await _call('GET', '/v1/d/availability'));

  /// Replaces the weekly hours. Booked consults stay as they are.
  Future<List<Hours>> setAvailability(List<Hours> hours) async => _hours(
    await _call(
      'PUT',
      '/v1/d/availability',
      body: {
        'hours': [for (final h in hours) h.toJson()],
      },
    ),
  );

  static List<Hours> _hours(Map<String, dynamic> j) => [
    for (final h in (j['hours'] as List? ?? const []))
      Hours.fromJson(h as Map<String, dynamic>),
  ];

  /// What patients see. Null fields stay as they are. [feeKobo] is the video
  /// fee; audio and chat are priced from it.
  Future<ApiDoctor> updateDoctorProfile({
    String? bio,
    int? feeKobo,
    List<String>? modes,
    List<String>? languages,
    bool? availableNow,
  }) async => ApiDoctor.fromJson(
    await _call(
      'PATCH',
      '/v1/d/profile',
      body: {
        'bio': ?bio,
        'fee_kobo': ?feeKobo,
        'modes': ?modes,
        'languages': ?languages,
        'available_now': ?availableNow,
      },
    ),
  );

  /// A patient this doctor has a consult with. The server logs the open.
  Future<PatientChart> patientChart(String patientId) async =>
      PatientChart.fromJson(
        await _call('GET', '/v1/d/patients/${Uri.encodeComponent(patientId)}'),
      );

  /// Lets the waiting patient in and starts the call. Again during the call,
  /// a fresh token (rejoining). Fails with patient_not_waiting until they come.
  Future<LiveConsult> admit(String consultId) async => LiveConsult.fromJson(
    await _call('POST', '/v1/consults/${Uri.encodeComponent(consultId)}/admit'),
  );

  /// Asks the patient to allow recording; they answer on their screen.
  Future<Consult> askRecording(String consultId) async => Consult.fromJson(
    await _call(
      'POST',
      '/v1/consults/${Uri.encodeComponent(consultId)}/recording-request',
    ),
  );

  /// Ends the call for both. The consult then waits for the signed note.
  Future<Consult> endCall(String consultId) async => Consult.fromJson(
    await _call('POST', '/v1/consults/${Uri.encodeComponent(consultId)}/end'),
  );

  /// The patient never came. Allowed from 10 minutes after the start.
  Future<Consult> markNoShow(String consultId) async => Consult.fromJson(
    await _call(
      'POST',
      '/v1/consults/${Uri.encodeComponent(consultId)}/no-show',
    ),
  );

  /// This doctor's week. [week] is any day in it; null means this week.
  Future<DoctorSchedule> schedule({DateTime? week}) async {
    String? w;
    if (week != null) {
      final d = week.toUtc().add(const Duration(hours: 1)); // Lagos date
      w =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
    }
    return DoctorSchedule.fromJson(
      await _call('GET', '/v1/d/schedule', query: {'week': ?w}),
    );
  }

  /// Records this doctor opened or changed, newest first.
  Future<DoctorAuditPage> doctorAudit({String? before}) async =>
      DoctorAuditPage.fromJson(
        await _call('GET', '/v1/d/audit', query: {'before': ?before}),
      );

  /// Lab results for this doctor's orders. [signed] false = still to sign.
  Future<List<LabOrder>> labResults({bool signed = false}) async {
    final j = await _call(
      'GET',
      '/v1/d/lab-results',
      query: {'status': signed ? 'signed' : 'to_sign'},
    );
    return [
      for (final o in (j['results'] as List? ?? const []))
        LabOrder.fromJson(o as Map<String, dynamic>),
    ];
  }

  /// Sends the result to the patient. A critical result needs a comment.
  Future<LabOrder> signLabResult(
    String resultId, {
    String comment = '',
    bool critical = false,
  }) async => LabOrder.fromJson(
    await _call(
      'POST',
      '/v1/d/lab-results/${Uri.encodeComponent(resultId)}/sign',
      body: {'comment': comment, 'critical': critical},
    ),
  );

  // ---------- doctor: note, prescribing, labs, escalation ----------

  String _dc(String consultId) =>
      '/v1/d/consults/${Uri.encodeComponent(consultId)}';

  /// The consult note. Empty fields until something is saved.
  Future<ConsultNote> note(String consultId) async =>
      ConsultNote.fromJson(await _call('GET', '${_dc(consultId)}/note'));

  Future<ConsultNote> saveNote(String consultId, ConsultNote note) async =>
      ConsultNote.fromJson(
        await _call('PUT', '${_dc(consultId)}/note', body: note.toJson()),
      );

  /// Locks the note and sends the visit summary. Needs the call ended.
  Future<ConsultNote> signNote(String consultId) async =>
      ConsultNote.fromJson(await _call('POST', '${_dc(consultId)}/note/sign'));

  /// Catalogue search. An empty query gives nothing.
  Future<List<ApiDrug>> drugs(String query) async {
    final j = await _call('GET', '/v1/d/drugs', query: {'q': query});
    return [
      for (final d in (j['drugs'] as List? ?? const []))
        ApiDrug.fromJson(d as Map<String, dynamic>),
    ];
  }

  Future<RxCheckResult> checkRx(String consultId, List<RxOrder> items) async =>
      RxCheckResult.fromJson(
        await _call(
          'POST',
          '${_dc(consultId)}/rx/check',
          body: {
            'items': [for (final i in items) i.toJson()],
          },
        ),
      );

  /// Signs and sends. The server runs the checks again.
  Future<ApiPrescription> signRx(String consultId, List<RxOrder> items) async =>
      ApiPrescription.fromJson(
        await _call(
          'POST',
          '${_dc(consultId)}/prescriptions',
          body: {
            'items': [for (final i in items) i.toJson()],
          },
        ),
      );

  Future<List<ApiLabTest>> labTests() async {
    final j = await _call('GET', '/v1/d/lab-tests');
    return [
      for (final t in (j['tests'] as List? ?? const []))
        ApiLabTest.fromJson(t as Map<String, dynamic>),
    ];
  }

  Future<List<ApiLab>> labPartners() async {
    final j = await _call('GET', '/v1/d/labs');
    return [
      for (final l in (j['labs'] as List? ?? const []))
        ApiLab.fromJson(l as Map<String, dynamic>),
    ];
  }

  Future<LabOrder> orderLabs(
    String consultId, {
    required List<String> testIds,
    required String labId,
    required bool urgent,
  }) async => LabOrder.fromJson(
    await _call(
      'POST',
      '${_dc(consultId)}/lab-orders',
      body: {'test_ids': testIds, 'lab_id': labId, 'urgent': urgent},
    ),
  );

  Future<List<ApiFacility>> facilities() async {
    final j = await _call('GET', '/v1/facilities');
    return [
      for (final f in (j['facilities'] as List? ?? const []))
        ApiFacility.fromJson(f as Map<String, dynamic>),
    ];
  }

  /// urgency: now, same_day or referral.
  Future<void> escalate(
    String consultId, {
    required String urgency,
    required List<String> reasons,
    required String note,
    required String facilityId,
    required bool sendSummary,
    required bool alertContact,
    required bool stayOnCall,
  }) => _call(
    'POST',
    '/v1/consults/${Uri.encodeComponent(consultId)}/escalate',
    body: {
      'urgency': urgency,
      'reasons': reasons,
      'note': note,
      'facility_id': facilityId,
      'send_summary': sendSummary,
      'alert_contact': alertContact,
      'stay_on_call': stayOnCall,
    },
  );

  // ---------- health record ----------

  Future<Chart> chart() async =>
      Chart.fromJson(await _call('GET', '/v1/health'));

  Future<List<TodayMed>> todayMeds() async {
    final j = await _call('GET', '/v1/health/today-meds');
    return [
      for (final m in (j['medicines'] as List? ?? const []))
        TodayMed.fromJson(m as Map<String, dynamic>),
    ];
  }

  /// Ticks (or unticks) today's dose.
  Future<void> setTaken(String itemId, {required bool taken}) => _call(
    taken ? 'PUT' : 'DELETE',
    '/v1/health/today-meds/${Uri.encodeComponent(itemId)}',
  );

  Future<List<LabOrder>> labs() async {
    final j = await _call('GET', '/v1/health/labs');
    return [
      for (final o in (j['lab_orders'] as List? ?? const []))
        LabOrder.fromJson(o as Map<String, dynamic>),
    ];
  }

  // ---------- family ----------

  Future<Family> family() async =>
      Family.fromJson(await _call('GET', '/v1/me/family'));

  /// A child is added at once; an adult gets an SMS invite to agree.
  /// [dateOfBirth] is YYYY-MM-DD.
  Future<void> addFamilyMember({
    required String relation,
    required String fullName,
    String? dateOfBirth,
    String? phone,
  }) => _call(
    'POST',
    '/v1/me/family',
    body: {
      'relation': relation,
      'full_name': fullName,
      'date_of_birth': ?dateOfBirth,
      'phone': ?phone,
      'consent': true,
    },
  );

  /// [action] is accept, decline or cancel.
  Future<void> answerInvite(String id, String action) =>
      _call('POST', '/v1/me/family/invites/${Uri.encodeComponent(id)}/$action');

  // ---------- privacy ----------

  Future<AccessLogPage> accessLog({String? before}) async =>
      AccessLogPage.fromJson(
        await _call('GET', '/v1/me/access-log', query: {'before': ?before}),
      );

  Future<List<DataExport>> exports() async {
    final j = await _call('GET', '/v1/me/exports');
    return [
      for (final x in (j['exports'] as List? ?? const []))
        DataExport.fromJson(x as Map<String, dynamic>),
    ];
  }

  /// [format] is pdf or fhir. The file is made in the background.
  Future<DataExport> requestExport(String format) async => DataExport.fromJson(
    await _call('POST', '/v1/me/exports', body: {'format': format}),
  );

  Future<Deletion> deletion() async =>
      Deletion.fromJson(await _call('GET', '/v1/me/delete'));

  /// Texts the code that confirms deletion.
  Future<void> sendDeleteCode() => _call('POST', '/v1/me/delete/code');

  Future<Deletion> deleteAccount(String code) async => Deletion.fromJson(
    await _call('POST', '/v1/me/delete', body: {'code': code}),
  );

  Future<Deletion> keepAccount() async =>
      Deletion.fromJson(await _call('POST', '/v1/me/delete/undo'));

  // ---------- payments ----------

  /// Opens a payment: [method] is card, transfer or ussd ([bank] for USSD:
  /// 737, 919, 822, 966). Safe to repeat.
  Future<ApiPayment> startPayment(
    String consultId,
    String method, {
    String? bank,
  }) async => ApiPayment.fromJson(
    await _call(
      'POST',
      '/v1/consults/${Uri.encodeComponent(consultId)}/payments',
      body: {'method': method, 'bank': ?bank},
    ),
  );

  /// A payment's status. While it's pending the server asks the provider.
  Future<ApiPayment> payment(String id) async => ApiPayment.fromJson(
    await _call('GET', '/v1/payments/${Uri.encodeComponent(id)}'),
  );

  Future<List<ApiPayment>> payments() async {
    final j = await _call('GET', '/v1/payments');
    return [
      for (final p in (j['payments'] as List? ?? const []))
        ApiPayment.fromJson(p as Map<String, dynamic>),
    ];
  }

  Future<Receipt> receipt(String paymentId) async => Receipt.fromJson(
    await _call(
      'GET',
      '/v1/payments/${Uri.encodeComponent(paymentId)}/receipt',
    ),
  );

  // ---------- plumbing ----------

  Map<String, String> get _device => {
    'device_name': ?deviceName,
    'platform': ?platform,
  };

  Future<void> _keep(Tokens t) async {
    _tokens = t;
    await _store.write(t);
  }

  /// Sends one request and returns the decoded JSON object (empty for 204).
  /// A signed-in call that gets 401 renews the session once and tries again.
  Future<Map<String, dynamic>> _call(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    bool auth = true,
    bool allowRetry = true,
  }) async {
    if (auth && _tokens == null) throw _signedOut;
    if (auth &&
        _tokens!.accessExpiresAt.isBefore(
          DateTime.now().add(const Duration(seconds: 30)),
        )) {
      if (await _refresh() == null && _tokens == null) throw _signedOut;
    }
    var res = await _send(method, path, body, query, auth);
    if (res.statusCode == 401 && auth && allowRetry) {
      if (await _refresh() == null) throw _signedOut;
      res = await _send(method, path, body, query, auth);
    }
    return _decode(res);
  }

  Future<http.Response> _send(
    String method,
    String path,
    Object? body,
    Map<String, String>? query,
    bool auth,
  ) async {
    final uri = _base.replace(
      path: _base.path.replaceFirst(RegExp(r'/$'), '') + path,
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
    final req = http.Request(method, uri)
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    if (auth && _tokens != null) {
      req.headers['Authorization'] = 'Bearer ${_tokens!.accessToken}';
    }
    try {
      final streamed = await _http.send(req).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const ApiException.network(
        'Navid is taking too long to answer. Try again.',
      );
    } on http.ClientException {
      throw const ApiException.network();
    } on Exception {
      // SocketException and friends (dart:io isn't imported so web builds too).
      throw const ApiException.network();
    }
  }

  Map<String, dynamic> _decode(http.Response res) {
    if (res.statusCode == 204 || res.body.isEmpty) {
      if (res.statusCode >= 400) {
        throw ApiException(
          res.statusCode,
          'error',
          'Something went wrong. Try again.',
        );
      }
      return const {};
    }
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const ApiException.network(
        'Navid sent an answer the app could not read.',
      );
    }
    if (res.statusCode >= 400) {
      final e = (j is Map && j['error'] is Map) ? j['error'] as Map : const {};
      throw ApiException(
        res.statusCode,
        e['code'] as String? ?? 'error',
        e['message'] as String? ?? 'Something went wrong. Try again.',
        e['details'],
      );
    }
    if (j is! Map<String, dynamic>) {
      throw const ApiException.network(
        'Navid sent an answer the app could not read.',
      );
    }
    return j;
  }

  /// Renews the access token; only one renewal runs at a time. Null when the
  /// session is over (the person is then signed out).
  Future<Tokens?> _refresh() {
    return _refreshing ??= () async {
      try {
        final t = _tokens;
        if (t == null) return null;
        final res = await _send(
          'POST',
          '/v1/auth/refresh',
          {'refresh_token': t.refreshToken},
          null,
          false,
        );
        if (res.statusCode == 200) {
          final fresh = Tokens.fromJson(_decode(res));
          await _keep(fresh);
          return fresh;
        }
        if (res.statusCode == 401 || res.statusCode == 403) {
          _tokens = null;
          await _store.clear();
          onSignedOut?.call();
          return null;
        }
        _decode(res); // throws the server's error
        return null;
      } finally {
        _refreshing = null;
      }
    }();
  }

  void close() => _http.close();
}
