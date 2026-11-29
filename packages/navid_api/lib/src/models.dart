// The API's JSON, as Dart. Field names follow the server; times arrive in UTC.

DateTime _time(Object? v) => DateTime.parse(v as String);
DateTime? _timeOrNull(Object? v) =>
    v == null ? null : DateTime.parse(v as String);
List<String> _strings(Object? v) => [
  for (final s in (v as List? ?? const [])) s as String,
];

class Tokens {
  const Tokens({
    required this.accessToken,
    required this.accessExpiresAt,
    required this.refreshToken,
    required this.refreshExpiresAt,
  });

  factory Tokens.fromJson(Map<String, dynamic> j) => Tokens(
    accessToken: j['access_token'] as String,
    accessExpiresAt: _time(j['access_expires_at']),
    refreshToken: j['refresh_token'] as String,
    refreshExpiresAt: _time(j['refresh_expires_at']),
  );

  final String accessToken;
  final DateTime accessExpiresAt;
  final String refreshToken;
  final DateTime refreshExpiresAt;

  Map<String, dynamic> toJson() => {
    'access_token': accessToken,
    'access_expires_at': accessExpiresAt.toUtc().toIso8601String(),
    'refresh_token': refreshToken,
    'refresh_expires_at': refreshExpiresAt.toUtc().toIso8601String(),
  };
}

class CodeSent {
  const CodeSent({
    required this.phone,
    required this.expiresIn,
    required this.resendIn,
  });
  factory CodeSent.fromJson(Map<String, dynamic> j) => CodeSent(
    phone: j['phone'] as String,
    expiresIn: Duration(seconds: j['expires_in'] as int),
    resendIn: Duration(seconds: j['resend_in'] as int),
  );

  final String phone;
  final Duration expiresIn;
  final Duration resendIn;
}

class Challenge {
  const Challenge({
    required this.id,
    required this.method,
    this.phoneHint,
    required this.expiresIn,
  });
  factory Challenge.fromJson(Map<String, dynamic> j) => Challenge(
    id: j['challenge_id'] as String,
    method: j['method'] as String,
    phoneHint: j['phone_hint'] as String?,
    expiresIn: Duration(seconds: j['expires_in'] as int),
  );

  final String id;

  /// "totp" (authenticator app) or "sms".
  final String method;
  final String? phoneHint;
  final Duration expiresIn;
}

class Me {
  const Me({
    required this.id,
    required this.role,
    required this.status,
    this.phone,
    this.email,
    required this.language,
    required this.totpEnabled,
    this.displayName,
    this.patient,
    this.doctor,
  });

  factory Me.fromJson(Map<String, dynamic> j) => Me(
    id: j['id'] as String,
    role: j['role'] as String,
    status: j['status'] as String,
    phone: j['phone'] as String?,
    email: j['email'] as String?,
    language: j['language'] as String? ?? 'en',
    totpEnabled: j['totp_enabled'] == true,
    displayName: j['display_name'] as String?,
    patient: j['patient'] == null
        ? null
        : PatientInfo.fromJson(j['patient'] as Map<String, dynamic>),
    doctor: j['doctor'] == null
        ? null
        : DoctorSummary.fromJson(j['doctor'] as Map<String, dynamic>),
  );

  final String id;
  final String role; // patient, doctor, pharmacist, lab, admin
  final String status;
  final String? phone;
  final String? email;
  final String language;
  final bool totpEnabled;

  /// Staff accounts: the name shown on decisions.
  final String? displayName;
  final PatientInfo? patient;
  final DoctorSummary? doctor;
}

class PatientInfo {
  const PatientInfo({
    required this.navidId,
    required this.fullName,
    this.dateOfBirth,
    this.sex,
    this.bloodGroup,
  });
  factory PatientInfo.fromJson(Map<String, dynamic> j) => PatientInfo(
    navidId: j['navid_id'] as String,
    fullName: j['full_name'] as String? ?? '',
    dateOfBirth: j['date_of_birth'] as String?,
    sex: j['sex'] as String?,
    bloodGroup: j['blood_group'] as String?,
  );

  final String navidId;

  /// Empty for a new patient who hasn't said their name yet.
  final String fullName;
  final String? dateOfBirth;
  final String? sex;
  final String? bloodGroup;
}

class DoctorSummary {
  const DoctorSummary({
    required this.folioNumber,
    required this.fullName,
    required this.title,
    required this.specialty,
    required this.status,
  });
  factory DoctorSummary.fromJson(Map<String, dynamic> j) => DoctorSummary(
    folioNumber: j['folio_number'] as String,
    fullName: j['full_name'] as String,
    title: j['title'] as String,
    specialty: j['specialty'] as String,
    status: j['status'] as String,
  );

  final String folioNumber;
  final String fullName;
  final String title;
  final String specialty;
  final String status;
}

class Price {
  const Price({
    required this.mode,
    required this.consultFeeKobo,
    required this.serviceFeeKobo,
    required this.totalKobo,
  });
  factory Price.fromJson(Map<String, dynamic> j) => Price(
    mode: j['mode'] as String,
    consultFeeKobo: j['consult_fee_kobo'] as int,
    serviceFeeKobo: j['service_fee_kobo'] as int,
    totalKobo: j['total_kobo'] as int,
  );

  final String mode; // video, audio, chat
  final int consultFeeKobo;
  final int serviceFeeKobo;
  final int totalKobo;
}

class ApiDoctor {
  const ApiDoctor({
    required this.id,
    required this.fullName,
    required this.title,
    required this.specialty,
    required this.years,
    required this.languages,
    required this.modes,
    required this.prices,
    this.rating,
    required this.ratingCount,
    required this.availableNow,
    this.bio,
    this.credentials,
  });

  factory ApiDoctor.fromJson(Map<String, dynamic> j) => ApiDoctor(
    id: j['id'] as String,
    fullName: j['full_name'] as String,
    title: j['title'] as String? ?? 'Dr.',
    specialty: j['specialty'] as String,
    years: j['years'] as int? ?? 0,
    languages: _strings(j['languages']),
    modes: _strings(j['modes']),
    prices: [
      for (final p in (j['prices'] as List? ?? const []))
        Price.fromJson(p as Map<String, dynamic>),
    ],
    rating: (j['rating'] as num?)?.toDouble(),
    ratingCount: j['rating_count'] as int? ?? 0,
    availableNow: j['available_now'] == true,
    bio: j['bio'] as String?,
    credentials: j['credentials'] as String?,
  );

  final String id;
  final String fullName;
  final String title;
  final String specialty;
  final int years;
  final List<String> languages; // en, yo, ig, ha, pcm
  final List<String> modes;
  final List<Price> prices;

  /// Null until someone rates them.
  final double? rating;
  final int ratingCount;
  final bool availableNow;

  /// Only on the single-doctor call.
  final String? bio;
  final String? credentials;

  String get displayName => '$title $fullName';
}

class DoctorPage {
  const DoctorPage(this.doctors, this.nextCursor);
  factory DoctorPage.fromJson(Map<String, dynamic> j) => DoctorPage([
    for (final d in (j['doctors'] as List? ?? const []))
      ApiDoctor.fromJson(d as Map<String, dynamic>),
  ], j['next_cursor'] as String?);

  final List<ApiDoctor> doctors;
  final String? nextCursor;
}

class ConsultDoctor {
  const ConsultDoctor({
    required this.id,
    required this.fullName,
    required this.title,
    required this.specialty,
  });
  factory ConsultDoctor.fromJson(Map<String, dynamic> j) => ConsultDoctor(
    id: j['id'] as String,
    fullName: j['full_name'] as String,
    title: j['title'] as String? ?? 'Dr.',
    specialty: j['specialty'] as String,
  );

  final String id;
  final String fullName;
  final String title;
  final String specialty;
}

class Consult {
  const Consult({
    required this.id,
    required this.status,
    required this.mode,
    required this.start,
    required this.end,
    this.holdExpiresAt,
    required this.reason,
    required this.priceKobo,
    required this.doctor,
    required this.patientId,
    required this.patientName,
    required this.rated,
    required this.canCancel,
    required this.canReschedule,
    required this.joinOpensAt,
    required this.canJoin,
    this.startedAt,
    this.waitingSince,
    this.endedAt,
    this.recordingAsked = false,
    this.recordingAllowed = false,
    this.recordingDecided = false,
    this.redFlag = false,
  });

  factory Consult.fromJson(Map<String, dynamic> j) => Consult(
    id: j['id'] as String,
    status: j['status'] as String,
    mode: j['mode'] as String,
    start: _time(j['start']),
    end: _time(j['end']),
    holdExpiresAt: _timeOrNull(j['hold_expires_at']),
    reason: j['reason'] as String? ?? '',
    priceKobo: j['price_kobo'] as int? ?? 0,
    doctor: ConsultDoctor.fromJson(j['doctor'] as Map<String, dynamic>),
    patientId: (j['patient'] as Map?)?['id'] as String? ?? '',
    patientName: (j['patient'] as Map?)?['full_name'] as String? ?? '',
    rated: j['rated'] == true,
    canCancel: j['can_cancel'] == true,
    canReschedule: j['can_reschedule'] == true,
    joinOpensAt: _time(j['join_opens_at']),
    canJoin: j['can_join'] == true,
    startedAt: _timeOrNull(j['started_at']),
    waitingSince: _timeOrNull(j['waiting_since']),
    endedAt: _timeOrNull(j['ended_at']),
    recordingAsked: j['recording_asked'] == true,
    recordingAllowed: j['recording_allowed'] == true,
    recordingDecided: j['recording_decided'] == true,
    redFlag: j['red_flag'] == true,
  );

  final String id;

  /// held, expired, booked, waiting, in_progress, note_to_sign, completed,
  /// cancelled, no_show.
  final String status;
  final String mode;
  final DateTime start;
  final DateTime end;
  final DateTime? holdExpiresAt;
  final String reason;
  final int priceKobo;
  final ConsultDoctor doctor;
  final String patientId;
  final String patientName;
  final bool rated;
  final bool canCancel;
  final bool canReschedule;
  final DateTime joinOpensAt;
  final bool canJoin;
  final DateTime? startedAt;
  final DateTime? waitingSince;
  final DateTime? endedAt;

  /// The doctor asked to record the call; [recordingAllowed] is the answer.
  final bool recordingAsked;
  final bool recordingAllowed;

  /// The patient has answered the recording request.
  final bool recordingDecided;

  /// The patient's safety check raised something the doctor should see.
  final bool redFlag;

  /// The call has finished (the summary may still be unsigned).
  bool get isOver =>
      const {'note_to_sign', 'completed', 'no_show'}.contains(status);
}

class ConsultPage {
  const ConsultPage(this.consults, this.nextCursor);
  factory ConsultPage.fromJson(Map<String, dynamic> j) => ConsultPage([
    for (final c in (j['consults'] as List? ?? const []))
      Consult.fromJson(c as Map<String, dynamic>),
  ], j['next_cursor'] as String?);

  final List<Consult> consults;
  final String? nextCursor;
}

/// A free time on a doctor's calendar.
class Slot {
  const Slot(this.start, this.end);
  factory Slot.fromJson(Map<String, dynamic> j) =>
      Slot(_time(j['start']), _time(j['end']));
  final DateTime start;
  final DateTime end;
}

/// A payment for a consult. Pending until the bank says yes.
class ApiPayment {
  const ApiPayment({
    required this.id,
    required this.consultId,
    required this.reference,
    required this.method,
    required this.status,
    required this.amountKobo,
    this.authorizationUrl,
    this.ussdCode,
    this.ussdBank,
    this.paidWith,
    this.paidAt,
    this.failureReason,
    required this.consultStatus,
    this.payBy,
  });

  factory ApiPayment.fromJson(Map<String, dynamic> j) => ApiPayment(
    id: j['id'] as String,
    consultId: j['consult_id'] as String,
    reference: j['reference'] as String,
    method: j['method'] as String,
    status: j['status'] as String,
    amountKobo: j['amount_kobo'] as int? ?? 0,
    authorizationUrl: j['authorization_url'] as String?,
    ussdCode: j['ussd_code'] as String?,
    ussdBank: j['ussd_bank'] as String?,
    paidWith: j['paid_with'] as String?,
    paidAt: _timeOrNull(j['paid_at']),
    failureReason: j['failure_reason'] as String?,
    consultStatus: j['consult_status'] as String? ?? '',
    payBy: _timeOrNull(j['pay_by']),
  );

  final String id;
  final String consultId;
  final String reference;

  /// card, transfer, ussd.
  final String method;

  /// pending, paid, failed, refunded, partly_refunded.
  final String status;
  final int amountKobo;

  /// The provider's checkout page (card and transfer).
  final String? authorizationUrl;
  final String? ussdCode;
  final String? ussdBank;
  final String? paidWith;
  final DateTime? paidAt;
  final String? failureReason;
  final String consultStatus;

  /// When the slot hold runs out, while unpaid.
  final DateTime? payBy;

  bool get isPaid => status == 'paid' || status == 'partly_refunded';
  bool get isPending => status == 'pending';
}

class Receipt {
  const Receipt({
    required this.reference,
    required this.paidAt,
    required this.method,
    this.paidWith,
    required this.patientName,
    required this.navidId,
    required this.doctorName,
    required this.specialty,
    required this.mode,
    required this.startsAt,
    required this.consultFeeKobo,
    required this.serviceFeeKobo,
    required this.vatKobo,
    required this.totalKobo,
    required this.refundedKobo,
    required this.refundPendingKobo,
    required this.status,
    required this.processedBy,
  });

  factory Receipt.fromJson(Map<String, dynamic> j) => Receipt(
    reference: j['reference'] as String,
    paidAt: _time(j['paid_at']),
    method: j['method'] as String,
    paidWith: j['paid_with'] as String?,
    patientName: j['patient_name'] as String? ?? '',
    navidId: j['navid_id'] as String? ?? '',
    doctorName: j['doctor_name'] as String? ?? '',
    specialty: j['specialty'] as String? ?? '',
    mode: j['mode'] as String,
    startsAt: _time(j['starts_at']),
    consultFeeKobo: j['consult_fee_kobo'] as int? ?? 0,
    serviceFeeKobo: j['service_fee_kobo'] as int? ?? 0,
    vatKobo: j['vat_kobo'] as int? ?? 0,
    totalKobo: j['total_kobo'] as int? ?? 0,
    refundedKobo: j['refunded_kobo'] as int? ?? 0,
    refundPendingKobo: j['refund_pending_kobo'] as int? ?? 0,
    status: j['status'] as String,
    processedBy: j['processed_by'] as String? ?? '',
  );

  final String reference;
  final DateTime paidAt;
  final String method;
  final String? paidWith;
  final String patientName;
  final String navidId;
  final String doctorName;
  final String specialty;
  final String mode;
  final DateTime startsAt;
  final int consultFeeKobo;

  /// Includes VAT.
  final int serviceFeeKobo;
  final int vatKobo;
  final int totalKobo;
  final int refundedKobo;
  final int refundPendingKobo;
  final String status;
  final String processedBy;
}

/// What an app needs to connect to the video room.
class CallInfo {
  const CallInfo({
    required this.url,
    required this.room,
    required this.token,
    required this.expiresAt,
  });

  factory CallInfo.fromJson(Map<String, dynamic> j) => CallInfo(
    url: j['url'] as String,
    room: j['room'] as String,
    token: j['token'] as String,
    expiresAt: _time(j['expires_at']),
  );

  final String url;
  final String room;
  final String token;
  final DateTime expiresAt;
}

/// The consult, plus a call once the doctor has let the patient in.
class LiveConsult {
  const LiveConsult({required this.consult, this.call});

  factory LiveConsult.fromJson(Map<String, dynamic> j) => LiveConsult(
    consult: Consult.fromJson(j['consult'] as Map<String, dynamic>),
    call: j['call'] == null
        ? null
        : CallInfo.fromJson(j['call'] as Map<String, dynamic>),
  );

  final Consult consult;
  final CallInfo? call;
}

/// A chat between a patient and a doctor.
class Conversation {
  const Conversation({
    required this.id,
    required this.doctorName,
    required this.canSend,
    required this.unread,
  });

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
    id: j['id'] as String,
    doctorName: j['doctor_name'] as String? ?? '',
    canSend: j['can_send'] == true,
    unread: (j['unread'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String doctorName;

  /// False once the chat has closed after the consult.
  final bool canSend;
  final int unread;
}

/// One chat message.
class ChatMsg {
  const ChatMsg({
    required this.id,
    required this.mine,
    required this.body,
    required this.createdAt,
    this.clientId,
  });

  factory ChatMsg.fromJson(Map<String, dynamic> j) => ChatMsg(
    id: j['id'] as String,
    mine: j['mine'] == true,
    body: j['body'] as String? ?? '',
    createdAt: _time(j['created_at']),
    clientId: j['client_id'] as String?,
  );

  final String id;
  final bool mine;
  final String body;
  final DateTime createdAt;
  final String? clientId;
}

/// The patient's consult consent answers.
class Consent {
  const Consent({
    required this.id,
    required this.current,
    required this.recordConsults,
    required this.aiNotes,
    required this.shareWithGp,
    required this.helpResearch,
    required this.acceptedAt,
  });

  factory Consent.fromJson(Map<String, dynamic> j) => Consent(
    id: j['id'] as String,
    current: j['current'] == true,
    recordConsults: j['record_consults'] == true,
    aiNotes: j['ai_notes'] == true,
    shareWithGp: j['share_with_gp'] == true,
    helpResearch: j['help_research'] == true,
    acceptedAt: _time(j['accepted_at']),
  );

  final String id;

  /// False when the consent text has changed since: ask again.
  final bool current;
  final bool recordConsults;
  final bool aiNotes;
  final bool shareWithGp;
  final bool helpResearch;
  final DateTime acceptedAt;
}

class RxItem {
  const RxItem({
    required this.drugName,
    required this.dose,
    required this.frequency,
    required this.durationDays,
    this.instructions,
  });

  factory RxItem.fromJson(Map<String, dynamic> j) => RxItem(
    drugName: j['drug_name'] as String,
    dose: j['dose'] as String? ?? '',
    frequency: j['frequency'] as String? ?? '',
    durationDays: j['duration_days'] as int? ?? 0,
    instructions: j['instructions'] as String?,
  );

  final String drugName;
  final String dose;
  final String frequency;
  final int durationDays;
  final String? instructions;
}

class ApiPrescription {
  const ApiPrescription({
    required this.id,
    required this.code,
    required this.status,
    required this.validUntil,
    required this.items,
  });

  factory ApiPrescription.fromJson(Map<String, dynamic> j) => ApiPrescription(
    id: j['id'] as String,
    code: j['code'] as String? ?? '',
    status: j['status'] as String? ?? '',
    validUntil: _time(j['valid_until']),
    items: [
      for (final i in (j['items'] as List? ?? const []))
        RxItem.fromJson(i as Map<String, dynamic>),
    ],
  );

  final String id;

  /// Shown at the pharmacy.
  final String code;
  final String status;
  final DateTime validUntil;
  final List<RxItem> items;
}

/// Where the doctor sent the patient when the problem needs in-person care.
class Referral {
  const Referral({
    required this.urgency,
    required this.reasons,
    this.facilityName,
    this.facilityDetail,
    this.facilityPhone,
  });

  factory Referral.fromJson(Map<String, dynamic> j) {
    final f = j['facility'] as Map<String, dynamic>?;
    return Referral(
      urgency: j['urgency'] as String? ?? '',
      reasons: _strings(j['reasons']),
      facilityName: f?['name'] as String?,
      facilityDetail: f?['detail'] as String?,
      facilityPhone: f?['phone'] as String?,
    );
  }

  /// now, same_day or referral.
  final String urgency;
  final List<String> reasons;
  final String? facilityName;
  final String? facilityDetail;
  final String? facilityPhone;
}

/// The doctor's signed visit summary, as the patient sees it.
class VisitSummary {
  const VisitSummary({
    required this.consultId,
    required this.doctor,
    required this.mode,
    required this.date,
    required this.signedAt,
    required this.assessment,
    required this.plan,
    required this.advice,
    this.followUp,
    this.warningSigns,
    required this.prescriptions,
    this.referral,
  });

  factory VisitSummary.fromJson(Map<String, dynamic> j) => VisitSummary(
    consultId: j['consult_id'] as String,
    doctor: j['doctor'] as String? ?? '',
    mode: j['mode'] as String? ?? '',
    date: _time(j['date']),
    signedAt: _time(j['signed_at']),
    assessment: j['assessment'] as String? ?? '',
    plan: j['plan'] as String? ?? '',
    advice: _strings(j['advice']),
    followUp: j['follow_up'] as String?,
    warningSigns: j['warning_signs'] as String?,
    prescriptions: [
      for (final p in (j['prescriptions'] as List? ?? const []))
        ApiPrescription.fromJson(p as Map<String, dynamic>),
    ],
    referral: j['escalation'] == null
        ? null
        : Referral.fromJson(j['escalation'] as Map<String, dynamic>),
  );

  final String consultId;
  final String doctor;
  final String mode;
  final DateTime date;
  final DateTime signedAt;
  final String assessment;
  final String plan;
  final List<String> advice;
  final String? followUp;
  final String? warningSigns;
  final List<ApiPrescription> prescriptions;
  final Referral? referral;
}
