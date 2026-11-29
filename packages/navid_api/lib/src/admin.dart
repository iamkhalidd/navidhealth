// Admin console JSON: authenticator setup, overview and doctor approvals.

/// POST /v1/me/totp: a new authenticator secret, not on until confirmed.
class TotpSetup {
  const TotpSetup({required this.secret, required this.otpauthUrl});
  factory TotpSetup.fromJson(Map<String, dynamic> j) => TotpSetup(
    secret: j['secret'] as String,
    otpauthUrl: j['otpauth_url'] as String,
  );

  /// Base32, for typing into the app by hand.
  final String secret;

  /// otpauth:// link, for the QR code.
  final String otpauthUrl;
}

/// One number on the overview.
class AdminMetric {
  const AdminMetric({
    required this.key,
    required this.label,
    required this.display,
    required this.target,
    this.onTrack,
  });
  factory AdminMetric.fromJson(Map<String, dynamic> j) => AdminMetric(
    key: j['key'] as String,
    label: j['label'] as String,
    display: j['display'] as String? ?? '—',
    target: j['target'] as String? ?? '',
    onTrack: j['on_track'] as bool?,
  );

  final String key;
  final String label;

  /// Ready to show: "412", "18%", "6 min", "—".
  final String display;
  final String target;

  /// Null when there's nothing to measure yet.
  final bool? onTrack;
}

class AdminQueue {
  const AdminQueue({
    required this.key,
    required this.label,
    required this.count,
    required this.route,
  });
  factory AdminQueue.fromJson(Map<String, dynamic> j) => AdminQueue(
    key: j['key'] as String,
    label: j['label'] as String,
    count: j['count'] as int? ?? 0,
    route: j['route'] as String? ?? '/admin',
  );

  final String key;
  final String label;
  final int count;
  final String route;
}

/// GET /v1/admin/overview?period=today|week|month
class AdminOverview {
  const AdminOverview({
    required this.period,
    required this.kpis,
    required this.funnel,
    required this.biggestDrop,
    required this.queues,
  });
  factory AdminOverview.fromJson(Map<String, dynamic> j) => AdminOverview(
    period: j['period'] as String,
    kpis: [
      for (final k in (j['kpis'] as List? ?? const []))
        AdminMetric.fromJson(k as Map<String, dynamic>),
    ],
    funnel: [
      for (final f in (j['funnel'] as List? ?? const []))
        (
          step: (f as Map<String, dynamic>)['step'] as String,
          count: f['count'] as int? ?? 0,
        ),
    ],
    biggestDrop: j['biggest_drop'] as int? ?? 0,
    queues: [
      for (final q in (j['queues'] as List? ?? const []))
        AdminQueue.fromJson(q as Map<String, dynamic>),
    ],
  );

  final String period;
  final List<AdminMetric> kpis;
  final List<({String step, int count})> funnel;

  /// Index into [funnel] of the step that loses the most people.
  final int biggestDrop;
  final List<AdminQueue> queues;

  int queue(String key) =>
      queues.where((q) => q.key == key).firstOrNull?.count ?? 0;
}

class AdminCheck {
  const AdminCheck({required this.key, required this.label});
  factory AdminCheck.fromJson(Map<String, dynamic> j) =>
      AdminCheck(key: j['key'] as String, label: j['label'] as String);
  final String key;
  final String label;
}

/// A doctor waiting for a decision.
class AdminApplicant {
  const AdminApplicant({
    required this.id,
    required this.name,
    required this.specialty,
    required this.folio,
    required this.years,
    required this.status,
    required this.appliedAt,
    required this.checks,
    this.lastReason,
    required this.approvals,
    required this.approvalsNeeded,
    required this.youApproved,
  });
  factory AdminApplicant.fromJson(Map<String, dynamic> j) => AdminApplicant(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    specialty: j['specialty'] as String? ?? '',
    folio: j['folio_number'] as String? ?? '',
    years: j['years'] as int? ?? 0,
    status: j['status'] as String? ?? 'applied',
    appliedAt: DateTime.parse(j['applied_at'] as String),
    checks: {
      for (final e in ((j['checks'] as Map?) ?? const {}).entries)
        '${e.key}': e.value == true,
    },
    lastReason: j['last_reason'] as String?,
    approvals: j['approvals'] as int? ?? 0,
    approvalsNeeded: j['approvals_needed'] as int? ?? 1,
    youApproved: j['you_approved'] == true,
  );

  final String id;
  final String name;
  final String specialty;
  final String folio;
  final int years;

  /// applied or more_info.
  final String status;
  final DateTime appliedAt;

  /// From the last review; empty before one.
  final Map<String, bool> checks;
  final String? lastReason;
  final int approvals;
  final int approvalsNeeded;
  final bool youApproved;
}

class AdminApplicantList {
  const AdminApplicantList({required this.checks, required this.applicants});
  factory AdminApplicantList.fromJson(Map<String, dynamic> j) =>
      AdminApplicantList(
        checks: [
          for (final c in (j['checks'] as List? ?? const []))
            AdminCheck.fromJson(c as Map<String, dynamic>),
        ],
        applicants: [
          for (final a in (j['applicants'] as List? ?? const []))
            AdminApplicant.fromJson(a as Map<String, dynamic>),
        ],
      );

  final List<AdminCheck> checks;
  final List<AdminApplicant> applicants;
}

/// POST /v1/admin/doctors/{id}/review
class AdminReviewResult {
  const AdminReviewResult({
    required this.status,
    required this.approvals,
    required this.approvalsNeeded,
    required this.message,
  });
  factory AdminReviewResult.fromJson(Map<String, dynamic> j) =>
      AdminReviewResult(
        status: j['status'] as String? ?? '',
        approvals: j['approvals'] as int? ?? 0,
        approvalsNeeded: j['approvals_needed'] as int? ?? 1,
        message: j['message'] as String? ?? '',
      );

  /// The doctor's status after this: applied, more_info, approved, rejected.
  final String status;
  final int approvals;
  final int approvalsNeeded;
  final String message;
}

// ---------- support and refunds ----------

DateTime _at(Object? v) => DateTime.parse(v as String).toLocal();
DateTime? _atOrNull(Object? v) => v == null ? null : _at(v);

/// A row in the support queue.
class AdminTicket {
  const AdminTicket({
    required this.id,
    required this.number,
    required this.kind,
    required this.status,
    required this.subject,
    required this.who,
    required this.contact,
    required this.clinical,
    this.assignedTo,
    required this.createdAt,
    required this.updatedAt,
    this.lastMessageAt,
  });
  factory AdminTicket.fromJson(Map<String, dynamic> j) => AdminTicket(
    id: j['id'] as String,
    number: j['number'] as int? ?? 0,
    kind: j['kind'] as String? ?? 'tech',
    status: j['status'] as String? ?? 'open',
    subject: j['subject'] as String? ?? '',
    who: j['who'] as String? ?? '',
    contact: j['contact'] as String? ?? '',
    clinical: j['clinical'] == true,
    assignedTo: j['assigned_to'] as String?,
    createdAt: _at(j['created_at']),
    updatedAt: _at(j['updated_at']),
    lastMessageAt: _atOrNull(j['last_message_at']),
  );

  final String id;
  final int number;

  /// refund, complaint, clinical_complaint or tech.
  final String kind;

  /// open, waiting, escalated or resolved.
  final String status;
  final String subject;
  final String who;

  /// Masked, for example "Patient · +234 803 ••• 4471".
  final String contact;
  final bool clinical;
  final String? assignedTo;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastMessageAt;
}

class AdminTicketMessage {
  const AdminTicketMessage({
    required this.id,
    required this.from,
    required this.fromStaff,
    required this.body,
    required this.internal,
    required this.at,
  });
  factory AdminTicketMessage.fromJson(Map<String, dynamic> j) =>
      AdminTicketMessage(
        id: j['id'] as int? ?? 0,
        from: j['from'] as String? ?? '',
        fromStaff: j['from_staff'] == true,
        body: j['body'] as String? ?? '',
        internal: j['internal'] == true,
        at: _at(j['at']),
      );

  final int id;
  final String from;
  final bool fromStaff;
  final String body;

  /// A note between admins, never shown to the person.
  final bool internal;
  final DateTime at;
}

/// GET /v1/admin/support/{id}
class AdminTicketDetail {
  const AdminTicketDetail({
    required this.ticket,
    required this.facts,
    this.paymentId,
    this.priceKobo,
    required this.refunds,
    required this.messages,
    required this.secondAdminOverKobo,
  });
  factory AdminTicketDetail.fromJson(Map<String, dynamic> j) =>
      AdminTicketDetail(
        ticket: AdminTicket.fromJson(j),
        facts: [
          for (final f in (j['facts'] as List? ?? const []))
            (
              label: (f as Map<String, dynamic>)['label'] as String? ?? '',
              value: f['value'] as String? ?? '',
            ),
        ],
        paymentId: j['payment_id'] as String?,
        priceKobo: j['price_kobo'] as int?,
        refunds: [
          for (final r in (j['refunds'] as List? ?? const []))
            AdminRefund.fromJson(r as Map<String, dynamic>),
        ],
        messages: [
          for (final m in (j['messages'] as List? ?? const []))
            AdminTicketMessage.fromJson(m as Map<String, dynamic>),
        ],
        secondAdminOverKobo: j['second_admin_over_kobo'] as int? ?? 2000000,
      );

  final AdminTicket ticket;
  final List<({String label, String value})> facts;
  final String? paymentId;

  /// What the payment was, for the refund choices.
  final int? priceKobo;
  final List<AdminRefund> refunds;
  final List<AdminTicketMessage> messages;
  final int secondAdminOverKobo;
}

class AdminRefund {
  const AdminRefund({
    required this.id,
    required this.paymentId,
    this.ticketId,
    required this.amountKobo,
    required this.amount,
    required this.reason,
    required this.status,
    required this.requestedBy,
    this.approvedBy,
    this.secondApprover,
    this.rejectReason,
    required this.needsSecondAdmin,
    required this.who,
    required this.createdAt,
  });
  factory AdminRefund.fromJson(Map<String, dynamic> j) => AdminRefund(
    id: j['id'] as String,
    paymentId: j['payment_id'] as String? ?? '',
    ticketId: j['ticket_id'] as String?,
    amountKobo: j['amount_kobo'] as int? ?? 0,
    amount: j['amount'] as String? ?? '',
    reason: j['reason'] as String? ?? '',
    status: j['status'] as String? ?? 'requested',
    requestedBy: j['requested_by'] as String? ?? '',
    approvedBy: j['approved_by'] as String?,
    secondApprover: j['second_approver'] as String?,
    rejectReason: j['reject_reason'] as String?,
    needsSecondAdmin: j['needs_second_admin'] == true,
    who: j['who'] as String? ?? '',
    createdAt: _at(j['created_at']),
  );

  final String id;
  final String paymentId;
  final String? ticketId;
  final int amountKobo;

  /// Ready to show: "₦25,000".
  final String amount;
  final String reason;

  /// requested, awaiting_second_approval, approved, paid or rejected.
  final String status;
  final String requestedBy;
  final String? approvedBy;
  final String? secondApprover;
  final String? rejectReason;
  final bool needsSecondAdmin;
  final String who;
  final DateTime createdAt;

  bool get waiting =>
      status == 'requested' || status == 'awaiting_second_approval';
}

// ---------- partners ----------

/// A partner pharmacy or lab.
class AdminPartner {
  const AdminPartner({
    required this.id,
    required this.type,
    required this.name,
    required this.area,
    this.address,
    this.phone,
    required this.status,
    required this.received,
    required this.missing,
    this.pausedReason,
    required this.staff,
    required this.createdAt,
  });
  factory AdminPartner.fromJson(Map<String, dynamic> j) => AdminPartner(
    id: j['id'] as String,
    type: j['type'] as String? ?? 'pharmacy',
    name: j['name'] as String? ?? '',
    area: j['area'] as String? ?? '',
    address: j['address'] as String?,
    phone: j['phone'] as String?,
    status: j['status'] as String? ?? 'pending',
    received: [for (final r in (j['received'] as List? ?? const [])) '$r'],
    missing: [for (final r in (j['missing'] as List? ?? const [])) '$r'],
    pausedReason: j['paused_reason'] as String?,
    staff: j['staff'] as int? ?? 0,
    createdAt: _at(j['created_at']),
  );

  final String id;

  /// pharmacy or lab.
  final String type;
  final String name;
  final String area;
  final String? address;
  final String? phone;

  /// pending, active or paused.
  final String status;

  /// Requirement keys handed in: licence, superintendent, payout, test_scan.
  final List<String> received;
  final List<String> missing;
  final String? pausedReason;
  final int staff;
  final DateTime createdAt;
}

// ---------- audit log ----------

class AdminAuditEntry {
  const AdminAuditEntry({
    required this.id,
    required this.at,
    required this.actorId,
    required this.actor,
    required this.actorRole,
    required this.area,
    required this.action,
    required this.recordType,
    this.recordId,
    this.navidId,
    this.reason,
    this.ip,
  });
  factory AdminAuditEntry.fromJson(Map<String, dynamic> j) => AdminAuditEntry(
    id: j['id'] as int? ?? 0,
    at: _at(j['at']),
    actorId: j['actor_id'] as String? ?? '',
    actor: j['actor'] as String? ?? '',
    actorRole: j['actor_role'] as String? ?? '',
    area: j['area'] as String? ?? '',
    action: j['action'] as String? ?? '',
    recordType: j['record_type'] as String? ?? '',
    recordId: j['record_id'] as String?,
    navidId: j['navid_id'] as String?,
    reason: j['reason'] as String?,
    ip: j['ip'] as String?,
  );

  final int id;
  final DateTime at;
  final String actorId;
  final String actor;
  final String actorRole;

  /// chart, application, support, partner, audit_log or payment.
  final String area;

  /// view, change, emergency, export or decision.
  final String action;
  final String recordType;
  final String? recordId;

  /// The patient, when there is one.
  final String? navidId;
  final String? reason;
  final String? ip;
}

class AdminAuditPage {
  const AdminAuditPage({required this.entries, this.next});
  factory AdminAuditPage.fromJson(Map<String, dynamic> j) {
    final next = j['next'] as String?;
    return AdminAuditPage(
      entries: [
        for (final e in (j['entries'] as List? ?? const []))
          AdminAuditEntry.fromJson(e as Map<String, dynamic>),
      ],
      next: (next == null || next.isEmpty) ? null : next,
    );
  }

  final List<AdminAuditEntry> entries;

  /// Pass as `before` for the next page; null on the last one.
  final String? next;
}

// ---------- staff and my account ----------

/// What a page needs. Matches the API's permission names.
abstract final class AdminPerm {
  static const overview = 'overview';
  static const doctors = 'doctors';
  static const partners = 'partners';
  static const support = 'support';
  static const refunds = 'refunds';
  static const refundRequest = 'refunds.request';
  static const refundDecide = 'refunds.decide';
  static const audit = 'audit';
  static const staff = 'staff';
  static const patients = 'patients';
  static const consults = 'consults';
  static const payments = 'payments';
  static const settings = 'settings';
  static const announcements = 'announcements';
}

class AdminRole {
  const AdminRole({required this.id, required this.name, required this.about});
  factory AdminRole.fromJson(Map<String, dynamic> j) => AdminRole(
    id: j['id'] as String,
    name: j['name'] as String? ?? j['id'] as String,
    about: j['about'] as String? ?? '',
  );
  final String id;
  final String name;
  final String about;
}

/// A signed-in device on my account.
class AdminDevice {
  const AdminDevice({
    required this.id,
    required this.device,
    required this.platform,
    required this.lastUsedAt,
    required this.current,
  });
  factory AdminDevice.fromJson(Map<String, dynamic> j) => AdminDevice(
    id: j['id'] as String,
    device: j['device'] as String? ?? '',
    platform: j['platform'] as String? ?? '',
    lastUsedAt: DateTime.parse(j['last_used_at'] as String),
    current: j['current'] as bool? ?? false,
  );
  final String id;
  final String device;
  final String platform;
  final DateTime lastUsedAt;
  final bool current;
}

/// GET /v1/admin/me: who I am and what my role lets me do.
class AdminMe {
  const AdminMe({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.roleName,
    required this.permissions,
    this.sessions = const [],
  });
  factory AdminMe.fromJson(Map<String, dynamic> j) => AdminMe(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    email: j['email'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    role: j['role'] as String? ?? '',
    roleName: j['role_name'] as String? ?? '',
    permissions: {
      for (final p in (j['permissions'] as List? ?? const [])) p as String,
    },
    sessions: [
      for (final s in (j['sessions'] as List? ?? const []))
        AdminDevice.fromJson(s as Map<String, dynamic>),
    ],
  );
  final String id;
  final String name;
  final String email;

  /// Masked.
  final String phone;
  final String role;
  final String roleName;
  final Set<String> permissions;
  final List<AdminDevice> sessions;

  bool can(String perm) => permissions.contains(perm);
}

class AdminStaff {
  const AdminStaff({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.roleName,
    required this.status,
    required this.authenticator,
    required this.you,
    this.lastActiveAt,
    this.inviteExpiresAt,
  });
  factory AdminStaff.fromJson(Map<String, dynamic> j) => AdminStaff(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    email: j['email'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    role: j['role'] as String? ?? '',
    roleName: j['role_name'] as String? ?? '',
    status: j['status'] as String? ?? 'active',
    authenticator: j['authenticator'] as bool? ?? false,
    you: j['you'] as bool? ?? false,
    lastActiveAt: j['last_active_at'] == null
        ? null
        : DateTime.parse(j['last_active_at'] as String),
    inviteExpiresAt: j['invite_expires_at'] == null
        ? null
        : DateTime.parse(j['invite_expires_at'] as String),
  );
  final String id;
  final String name;
  final String email;

  /// Masked.
  final String phone;
  final String role;
  final String roleName;

  /// active, invited, invite_expired or disabled.
  final String status;
  final bool authenticator;
  final bool you;
  final DateTime? lastActiveAt;
  final DateTime? inviteExpiresAt;

  bool get invited => status == 'invited' || status == 'invite_expired';
}

class AdminStaffList {
  const AdminStaffList({required this.staff, required this.roles});
  factory AdminStaffList.fromJson(Map<String, dynamic> j) => AdminStaffList(
    staff: [
      for (final s in (j['staff'] as List? ?? const []))
        AdminStaff.fromJson(s as Map<String, dynamic>),
    ],
    roles: [
      for (final r in (j['roles'] as List? ?? const []))
        AdminRole.fromJson(r as Map<String, dynamic>),
    ],
  );
  final List<AdminStaff> staff;
  final List<AdminRole> roles;
}

/// A sign-up link. The token is shown once.
class AdminInvite {
  const AdminInvite({
    required this.staff,
    required this.token,
    required this.expiresAt,
  });
  factory AdminInvite.fromJson(Map<String, dynamic> j) => AdminInvite(
    staff: AdminStaff.fromJson(j['staff'] as Map<String, dynamic>),
    token: j['token'] as String,
    expiresAt: DateTime.parse(j['expires_at'] as String),
  );
  final AdminStaff staff;
  final String token;
  final DateTime expiresAt;
}

/// Who an invite link is for.
class AdminInviteInfo {
  const AdminInviteInfo({
    required this.name,
    required this.email,
    required this.roleName,
    required this.expiresAt,
  });
  factory AdminInviteInfo.fromJson(Map<String, dynamic> j) => AdminInviteInfo(
    name: j['name'] as String? ?? '',
    email: j['email'] as String? ?? '',
    roleName: j['role_name'] as String? ?? '',
    expiresAt: DateTime.parse(j['expires_at'] as String),
  );
  final String name;
  final String email;
  final String roleName;
  final DateTime expiresAt;
}

DateTime? _when(Object? v) => v == null ? null : DateTime.parse(v as String);

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) => [
  for (final e in (v as List? ?? const [])) f(e as Map<String, dynamic>),
];

/// A doctor in the admin directory.
class AdminDoctor {
  const AdminDoctor({
    required this.id,
    required this.name,
    required this.specialty,
    required this.folio,
    required this.status,
    required this.phone,
    required this.email,
    required this.fee,
    required this.rating,
    required this.ratings,
    required this.consults,
    required this.upcoming,
    required this.online,
    this.approvedAt,
    this.lastConsultAt,
  });

  factory AdminDoctor.fromJson(Map<String, dynamic> j) => AdminDoctor(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    specialty: j['specialty'] as String? ?? '',
    folio: j['folio_number'] as String? ?? '',
    status: j['status'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    email: j['email'] as String? ?? '',
    fee: j['fee'] as String? ?? '',
    rating: (j['rating'] as num? ?? 0).toDouble(),
    ratings: j['ratings'] as int? ?? 0,
    consults: j['consults'] as int? ?? 0,
    upcoming: j['upcoming'] as int? ?? 0,
    online: j['online'] as bool? ?? false,
    approvedAt: _when(j['approved_at']),
    lastConsultAt: _when(j['last_consult_at']),
  );

  final String id;
  final String name;
  final String specialty;
  final String folio;

  /// approved, suspended, rejected, applied or more_info.
  final String status;
  final String phone;
  final String email;
  final String fee;
  final double rating;
  final int ratings;
  final int consults;
  final int upcoming;
  final bool online;
  final DateTime? approvedAt;
  final DateTime? lastConsultAt;
}

/// One consult on an account page. No reason for the visit, no notes.
class AdminConsultLine {
  const AdminConsultLine({
    required this.at,
    required this.mode,
    required this.status,
    required this.price,
    this.withName = '',
    this.payment = '',
  });

  factory AdminConsultLine.fromJson(Map<String, dynamic> j) => AdminConsultLine(
    at: DateTime.parse(j['at'] as String),
    mode: j['mode'] as String? ?? '',
    status: j['status'] as String? ?? '',
    price: j['price'] as String? ?? '',
    withName: j['with'] as String? ?? '',
    payment: j['payment'] as String? ?? '',
  );

  final DateTime at;
  final String mode;
  final String status;
  final String price;

  /// The other side of the consult: the patient on a doctor page, the doctor
  /// on a patient page.
  final String withName;
  final String payment;
}

/// One decision on a doctor's application.
class AdminReviewLine {
  const AdminReviewLine({
    required this.at,
    required this.decision,
    required this.by,
    this.reason,
  });

  factory AdminReviewLine.fromJson(Map<String, dynamic> j) => AdminReviewLine(
    at: DateTime.parse(j['at'] as String),
    decision: j['decision'] as String? ?? '',
    by: j['by'] as String? ?? '',
    reason: j['reason'] as String?,
  );

  final DateTime at;
  final String decision;
  final String by;
  final String? reason;
}

class AdminDoctorDetail {
  const AdminDoctorDetail({
    required this.doctor,
    required this.years,
    required this.bio,
    required this.languages,
    required this.modes,
    required this.recent,
    required this.reviews,
    this.suspendedReason,
    this.suspendedAt,
  });

  factory AdminDoctorDetail.fromJson(Map<String, dynamic> j) =>
      AdminDoctorDetail(
        doctor: AdminDoctor.fromJson(j),
        years: j['years'] as int? ?? 0,
        bio: j['bio'] as String? ?? '',
        languages: [
          for (final l in (j['languages'] as List? ?? const [])) l as String,
        ],
        modes: [for (final m in (j['modes'] as List? ?? const [])) m as String],
        recent: _list(j['recent_consults'], AdminConsultLine.fromJson),
        reviews: _list(j['reviews'], AdminReviewLine.fromJson),
        suspendedReason: j['suspended_reason'] as String?,
        suspendedAt: _when(j['suspended_at']),
      );

  final AdminDoctor doctor;
  final int years;
  final String bio;
  final List<String> languages;
  final List<String> modes;
  final List<AdminConsultLine> recent;
  final List<AdminReviewLine> reviews;
  final String? suspendedReason;
  final DateTime? suspendedAt;
}

/// A patient found by an admin search.
class AdminPatient {
  const AdminPatient({
    required this.id,
    required this.navidId,
    required this.name,
    required this.phone,
    required this.email,
    required this.status,
    required this.hasLogin,
    required this.consults,
    required this.createdAt,
    this.age,
    this.sex,
  });

  factory AdminPatient.fromJson(Map<String, dynamic> j) => AdminPatient(
    id: j['id'] as String,
    navidId: j['navid_id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    email: j['email'] as String? ?? '',
    status: j['status'] as String? ?? '',
    hasLogin: j['has_login'] as bool? ?? false,
    consults: j['consults'] as int? ?? 0,
    createdAt: DateTime.parse(j['created_at'] as String),
    age: j['age'] as int?,
    sex: j['sex'] as String?,
  );

  final String id;
  final String navidId;
  final String name;
  final String phone;
  final String email;

  /// active, suspended, deletion_pending, deleted, closed or no_login.
  final String status;
  final bool hasLogin;
  final int consults;
  final DateTime createdAt;
  final int? age;
  final String? sex;
}

class AdminFamilyLine {
  const AdminFamilyLine({
    required this.id,
    required this.navidId,
    required this.name,
    required this.relation,
    required this.kind,
  });

  factory AdminFamilyLine.fromJson(Map<String, dynamic> j) => AdminFamilyLine(
    id: j['id'] as String,
    navidId: j['navid_id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    relation: j['relation'] as String? ?? '',
    kind: j['kind'] as String? ?? '',
  );

  final String id;
  final String navidId;
  final String name;
  final String relation;

  /// guardian (books for this patient) or dependent (this patient books for
  /// them).
  final String kind;
}

class AdminPatientDetail {
  const AdminPatientDetail({
    required this.patient,
    required this.devices,
    required this.family,
    required this.recent,
    this.suspendedReason,
    this.suspendedAt,
    this.deletionRequestedAt,
  });

  factory AdminPatientDetail.fromJson(Map<String, dynamic> j) =>
      AdminPatientDetail(
        patient: AdminPatient.fromJson(j),
        devices: j['devices'] as int? ?? 0,
        family: _list(j['family'], AdminFamilyLine.fromJson),
        recent: _list(j['recent_consults'], AdminConsultLine.fromJson),
        suspendedReason: j['suspended_reason'] as String?,
        suspendedAt: _when(j['suspended_at']),
        deletionRequestedAt: _when(j['deletion_requested_at']),
      );

  final AdminPatient patient;
  final int devices;
  final List<AdminFamilyLine> family;
  final List<AdminConsultLine> recent;
  final String? suspendedReason;
  final DateTime? suspendedAt;
  final DateTime? deletionRequestedAt;
}

/// A booking in the admin consults list. Never the reason for the visit.
class AdminConsult {
  const AdminConsult({
    required this.id,
    required this.at,
    required this.ends,
    required this.mode,
    required this.status,
    required this.doctorId,
    required this.doctor,
    required this.patientId,
    required this.navidId,
    required this.patient,
    required this.price,
    required this.paid,
    required this.payment,
    required this.refunded,
  });

  factory AdminConsult.fromJson(Map<String, dynamic> j) => AdminConsult(
    id: j['id'] as String,
    at: DateTime.parse(j['at'] as String),
    ends: DateTime.parse(j['ends'] as String),
    mode: j['mode'] as String? ?? '',
    status: j['status'] as String? ?? '',
    doctorId: j['doctor_id'] as String? ?? '',
    doctor: j['doctor'] as String? ?? '',
    patientId: j['patient_id'] as String? ?? '',
    navidId: j['navid_id'] as String? ?? '',
    patient: j['patient'] as String? ?? '',
    price: j['price'] as String? ?? '',
    paid: j['paid'] as String? ?? '',
    payment: j['payment'] as String? ?? 'unpaid',
    refunded: j['refunded'] as String? ?? '',
  );

  final String id;
  final DateTime at;
  final DateTime ends;
  final String mode;
  final String status;
  final String doctorId;
  final String doctor;
  final String patientId;
  final String navidId;
  final String patient;
  final String price;
  final String paid;

  /// paid, pending, failed, refunded, partly_refunded or unpaid.
  final String payment;
  final String refunded;
}

/// One payment on a consult.
class AdminPaymentLine {
  const AdminPaymentLine({
    required this.id,
    required this.reference,
    required this.method,
    required this.status,
    required this.amount,
    required this.fee,
    this.paidWith,
    this.paidAt,
    required this.refundableKobo,
  });

  factory AdminPaymentLine.fromJson(Map<String, dynamic> j) => AdminPaymentLine(
    id: j['id'] as String,
    reference: j['reference'] as String? ?? '',
    method: j['method'] as String? ?? '',
    status: j['status'] as String? ?? '',
    amount: j['amount'] as String? ?? '',
    fee: j['fee'] as String? ?? '',
    paidWith: j['paid_with'] as String?,
    paidAt: _when(j['paid_at']),
    refundableKobo: j['refundable_kobo'] as int? ?? 0,
  );

  final String id;
  final String reference;
  final String method;
  final String status;
  final String amount;
  final String fee;
  final String? paidWith;
  final DateTime? paidAt;
  final int refundableKobo;
}

class AdminConsultDetail {
  const AdminConsultDetail({
    required this.consult,
    required this.bookedAt,
    this.startedAt,
    this.endedAt,
    this.cancelledAt,
    this.rescheduled = false,
    this.stars,
    this.payments = const [],
    this.refunds = const [],
    this.canCancel = false,
    this.refundableKobo = 0,
  });

  factory AdminConsultDetail.fromJson(Map<String, dynamic> j) =>
      AdminConsultDetail(
        consult: AdminConsult.fromJson(j),
        bookedAt: DateTime.parse(j['booked_at'] as String),
        startedAt: _when(j['started_at']),
        endedAt: _when(j['ended_at']),
        cancelledAt: _when(j['cancelled_at']),
        rescheduled: j['rescheduled'] == true,
        stars: j['stars'] as int?,
        payments: _list(j['payments'], AdminPaymentLine.fromJson),
        refunds: _list(j['refunds'], AdminRefund.fromJson),
        canCancel: j['can_cancel'] == true,
        refundableKobo: j['refundable_kobo'] as int? ?? 0,
      );

  final AdminConsult consult;
  final DateTime bookedAt;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final DateTime? cancelledAt;
  final bool rescheduled;
  final int? stars;
  final List<AdminPaymentLine> payments;
  final List<AdminRefund> refunds;
  final bool canCancel;

  /// Paid and not yet refunded.
  final int refundableKobo;
}

/// A row on the payments page.
class AdminPayment {
  const AdminPayment({
    required this.id,
    required this.reference,
    required this.createdAt,
    this.paidAt,
    required this.method,
    required this.provider,
    required this.status,
    required this.amount,
    required this.fee,
    this.paidWith,
    this.failureReason,
    required this.refunded,
    required this.refundPending,
    required this.payer,
    required this.navidId,
    required this.doctor,
    required this.consultId,
  });

  factory AdminPayment.fromJson(Map<String, dynamic> j) => AdminPayment(
    id: j['id'] as String,
    reference: j['reference'] as String? ?? '',
    createdAt: DateTime.parse(j['created_at'] as String),
    paidAt: _when(j['paid_at']),
    method: j['method'] as String? ?? '',
    provider: j['provider'] as String? ?? '',
    status: j['status'] as String? ?? '',
    amount: j['amount'] as String? ?? '',
    fee: j['fee'] as String? ?? '',
    paidWith: j['paid_with'] as String?,
    failureReason: j['failure_reason'] as String?,
    refunded: j['refunded'] as String? ?? '',
    refundPending: j['refund_pending'] as String? ?? '',
    payer: j['payer'] as String? ?? '',
    navidId: j['navid_id'] as String? ?? '',
    doctor: j['doctor'] as String? ?? '',
    consultId: j['consult_id'] as String? ?? '',
  );

  final String id;
  final String reference;
  final DateTime createdAt;
  final DateTime? paidAt;
  final String method;
  final String provider;
  final String status;
  final String amount;
  final String fee;
  final String? paidWith;
  final String? failureReason;
  final String refunded;
  final String refundPending;
  final String payer;
  final String navidId;
  final String doctor;
  final String consultId;
}

class AdminPaymentTotals {
  const AdminPaymentTotals({
    this.count = 0,
    this.paid = '',
    this.fees = '',
    this.refunded = '',
    this.refundPending = '',
    this.net = '',
  });

  factory AdminPaymentTotals.fromJson(Map<String, dynamic> j) =>
      AdminPaymentTotals(
        count: j['count'] as int? ?? 0,
        paid: j['paid'] as String? ?? '',
        fees: j['fees'] as String? ?? '',
        refunded: j['refunded'] as String? ?? '',
        refundPending: j['refund_pending'] as String? ?? '',
        net: j['net'] as String? ?? '',
      );

  final int count;
  final String paid;
  final String fees;
  final String refunded;
  final String refundPending;

  /// Paid less fees and refunds sent or pending.
  final String net;
}

class AdminPaymentList {
  const AdminPaymentList({
    this.payments = const [],
    this.totals = const AdminPaymentTotals(),
    this.more = false,
  });

  factory AdminPaymentList.fromJson(Map<String, dynamic> j) => AdminPaymentList(
    payments: _list(j['payments'], AdminPayment.fromJson),
    totals: AdminPaymentTotals.fromJson(
      j['totals'] as Map<String, dynamic>? ?? const {},
    ),
    more: j['more'] == true,
  );

  final List<AdminPayment> payments;
  final AdminPaymentTotals totals;

  /// More than the page shows; narrow the dates.
  final bool more;
}

class AdminSettings {
  const AdminSettings({
    this.bookingsPaused = false,
    this.pauseMessage = '',
    this.feeMinKobo = 0,
    this.feeMaxKobo = 10000000,
    this.feeMin = '₦0',
    this.feeMax = '₦100,000',
    this.updatedBy,
    this.updatedAt,
  });

  factory AdminSettings.fromJson(Map<String, dynamic> j) => AdminSettings(
    bookingsPaused: j['bookings_paused'] == true,
    pauseMessage: j['pause_message'] as String? ?? '',
    feeMinKobo: (j['fee_min_kobo'] as num?)?.toInt() ?? 0,
    feeMaxKobo: (j['fee_max_kobo'] as num?)?.toInt() ?? 10000000,
    feeMin: j['fee_min'] as String? ?? '',
    feeMax: j['fee_max'] as String? ?? '',
    updatedBy: (j['updated_by'] as String?)?.isEmpty ?? true
        ? null
        : j['updated_by'] as String,
    updatedAt: j['updated_at'] == null ? null : _at(j['updated_at']),
  );

  final bool bookingsPaused;
  final String pauseMessage;
  final int feeMinKobo;
  final int feeMaxKobo;
  final String feeMin;
  final String feeMax;
  final String? updatedBy;
  final DateTime? updatedAt;
}

class AdminAnnouncement {
  const AdminAnnouncement({
    required this.id,
    required this.audience,
    required this.title,
    required this.body,
    required this.sentBy,
    required this.reached,
    required this.createdAt,
  });

  factory AdminAnnouncement.fromJson(Map<String, dynamic> j) =>
      AdminAnnouncement(
        id: j['id'] as String,
        audience: j['audience'] as String? ?? 'everyone',
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        sentBy: j['sent_by'] as String? ?? '',
        reached: (j['reached'] as num?)?.toInt() ?? 0,
        createdAt: _at(j['created_at']),
      );

  final String id;

  /// patients, doctors or everyone.
  final String audience;
  final String title;
  final String body;
  final String sentBy;

  /// How many people got it in their notifications.
  final int reached;
  final DateTime createdAt;
}

class AdminAnnouncementList {
  const AdminAnnouncementList({
    this.announcements = const [],
    this.patients = 0,
    this.doctors = 0,
  });

  factory AdminAnnouncementList.fromJson(Map<String, dynamic> j) =>
      AdminAnnouncementList(
        announcements: _list(j['announcements'], AdminAnnouncement.fromJson),
        patients: (j['patients'] as num?)?.toInt() ?? 0,
        doctors: (j['doctors'] as num?)?.toInt() ?? 0,
      );

  final List<AdminAnnouncement> announcements;

  /// How many people each audience reaches now.
  final int patients;
  final int doctors;
}
