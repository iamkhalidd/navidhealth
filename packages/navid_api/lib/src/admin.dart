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
