// Chunk 4 JSON: notifications, chat list, health record, family, privacy.

DateTime _time(Object? v) => DateTime.parse(v as String);
DateTime? _timeOrNull(Object? v) =>
    v == null ? null : DateTime.parse(v as String);
int? _intOrNull(Object? v) => (v as num?)?.toInt();
List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) => [
  for (final e in (v as List? ?? const [])) f(e as Map<String, dynamic>),
];

// ---------- notifications ----------

class ApiNotification {
  const ApiNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.route,
    required this.read,
    required this.createdAt,
  });

  factory ApiNotification.fromJson(Map<String, dynamic> j) => ApiNotification(
    id: j['id'] as String,
    kind: j['kind'] as String? ?? '',
    title: j['title'] as String? ?? '',
    body: j['body'] as String? ?? '',
    route: j['route'] as String? ?? '',
    read: j['read'] == true,
    createdAt: _time(j['created_at']),
  );

  final String id;

  /// consult, message, rx, lab, payment, urgent, account.
  final String kind;
  final String title;
  final String body;

  /// The server's own path, like /consult/ID/summary. The app maps it.
  final String route;
  final bool read;
  final DateTime createdAt;
}

class NotificationPage {
  const NotificationPage(this.items, this.unread, this.nextCursor);
  factory NotificationPage.fromJson(Map<String, dynamic> j) => NotificationPage(
    _list(j['notifications'], ApiNotification.fromJson),
    _intOrNull(j['unread']) ?? 0,
    j['next_cursor'] as String?,
  );
  final List<ApiNotification> items;
  final int unread;
  final String? nextCursor;
}

// ---------- chat list ----------

class ConversationRow {
  const ConversationRow({
    required this.id,
    required this.doctorId,
    required this.doctorName,
    required this.lastMessage,
    required this.lastAt,
    required this.unread,
    required this.canSend,
    this.patientId = '',
    this.patientName = '',
  });

  factory ConversationRow.fromJson(Map<String, dynamic> j) {
    final last = j['last_message'] as Map<String, dynamic>?;
    return ConversationRow(
      id: j['id'] as String,
      doctorId: j['doctor_id'] as String? ?? '',
      doctorName: j['doctor_name'] as String? ?? '',
      lastMessage: last?['body'] as String? ?? '',
      lastAt: _timeOrNull(j['last_message_at']),
      unread: _intOrNull(j['unread']) ?? 0,
      canSend: j['can_send'] == true,
      patientId: j['patient_id'] as String? ?? '',
      patientName: j['patient_name'] as String? ?? '',
    );
  }

  final String id;
  final String patientId;
  final String patientName;
  final String doctorId;
  final String doctorName;
  final String lastMessage;
  final DateTime? lastAt;
  final int unread;
  final bool canSend;
}

// ---------- health record ----------

class Vital {
  const Vital({
    required this.kind,
    required this.value,
    this.value2,
    required this.unit,
    required this.measuredAt,
    this.flag = '',
  });

  factory Vital.fromJson(Map<String, dynamic> j) => Vital(
    kind: j['kind'] as String? ?? '',
    value: (j['value'] as num).toDouble(),
    value2: (j['value2'] as num?)?.toDouble(),
    unit: j['unit'] as String? ?? '',
    measuredAt: _time(j['measured_at']),
    flag: j['flag'] as String? ?? '',
  );

  /// blood_pressure, heart_rate, weight, temperature, glucose, spo2...
  final String kind;
  final double value;
  final double? value2;
  final String unit;
  final DateTime measuredAt;

  /// check_soon when the reading is out of range.
  final String flag;
}

class HealthItem {
  const HealthItem({
    required this.id,
    required this.name,
    this.detail,
    required this.byDoctor,
    required this.canRemove,
  });
  final String id;
  final String name;
  final String? detail;
  final bool byDoctor;
  final bool canRemove;
}

class Chart {
  const Chart({
    required this.allergies,
    required this.conditions,
    required this.latest,
    required this.visits,
    required this.prescriptions,
    required this.labResults,
    this.bloodGroup,
  });

  factory Chart.fromJson(Map<String, dynamic> j) {
    final counts = j['counts'] as Map<String, dynamic>? ?? const {};
    final profile = j['profile'] as Map<String, dynamic>? ?? const {};
    return Chart(
      allergies: _list(
        j['allergies'],
        (a) => HealthItem(
          id: a['id'] as String,
          name: a['substance'] as String? ?? '',
          detail: a['reaction'] as String?,
          byDoctor: a['by_doctor'] == true,
          canRemove: a['can_remove'] == true,
        ),
      ),
      conditions: _list(
        j['conditions'],
        (c) => HealthItem(
          id: c['id'] as String,
          name: c['name'] as String? ?? '',
          detail: c['since'] as String?,
          byDoctor: c['by_doctor'] == true,
          canRemove: c['can_remove'] == true,
        ),
      ),
      latest: _list(j['latest_vitals'], Vital.fromJson),
      visits: _intOrNull(counts['visits']) ?? 0,
      prescriptions: _intOrNull(counts['prescriptions']) ?? 0,
      labResults: _intOrNull(counts['lab_results']) ?? 0,
      bloodGroup: profile['blood_group'] as String?,
    );
  }

  final List<HealthItem> allergies;
  final List<HealthItem> conditions;

  /// The newest reading of each kind.
  final List<Vital> latest;
  final int visits;
  final int prescriptions;
  final int labResults;
  final String? bloodGroup;
}

/// A medicine the patient is on today, from a signed prescription.
class TodayMed {
  const TodayMed({
    required this.itemId,
    required this.drugName,
    required this.dose,
    required this.frequency,
    this.instructions,
    required this.doctorName,
    required this.day,
    required this.days,
    required this.taken,
  });

  factory TodayMed.fromJson(Map<String, dynamic> j) => TodayMed(
    itemId: j['item_id'] as String,
    drugName: j['drug_name'] as String? ?? '',
    dose: j['dose'] as String? ?? '',
    frequency: j['frequency'] as String? ?? '',
    instructions: j['instructions'] as String?,
    doctorName: j['doctor_name'] as String? ?? '',
    day: _intOrNull(j['day']) ?? 0,
    days: _intOrNull(j['days']) ?? 0,
    taken: j['taken'] == true,
  );

  final String itemId;
  final String drugName;
  final String dose;
  final String frequency;
  final String? instructions;
  final String doctorName;

  /// Day [day] of [days].
  final int day;
  final int days;
  final bool taken;

  int get daysLeft => (days - day + 1).clamp(0, days);
}

class LabOrder {
  const LabOrder({
    required this.id,
    required this.code,
    required this.labName,
    required this.labArea,
    required this.tests,
    required this.fasting,
    required this.urgent,
    required this.doctorName,
    required this.status,
    required this.createdAt,
    this.summary,
    this.abnormal = false,
    this.critical = false,
    this.doctorComment,
    this.releasedAt,
    this.patientId = '',
    this.patientName = '',
    this.resultId,
    this.receivedAt,
  });

  factory LabOrder.fromJson(Map<String, dynamic> j) {
    final lab = j['lab'] as Map<String, dynamic>? ?? const {};
    final tests = j['tests'] as List? ?? const [];
    final result = j['result'] as Map<String, dynamic>?;
    return LabOrder(
      id: j['id'] as String,
      code: j['code'] as String? ?? '',
      labName: lab['name'] as String? ?? '',
      labArea: lab['area'] as String? ?? '',
      tests: [for (final t in tests) (t as Map)['name'] as String? ?? ''],
      fasting: tests.any((t) => (t as Map)['fasting'] == true),
      urgent: j['urgent'] == true,
      doctorName: j['doctor_name'] as String? ?? '',
      status: j['status'] as String? ?? '',
      createdAt: _time(j['created_at']),
      summary: result?['summary'] as String?,
      abnormal: result?['abnormal'] == true,
      critical: result?['critical'] == true,
      doctorComment: result?['doctor_comment'] as String?,
      releasedAt: _timeOrNull(result?['released_at']),
      patientId: j['patient_id'] as String? ?? '',
      patientName: j['patient_name'] as String? ?? '',
      resultId: result?['id'] as String?,
      receivedAt: _timeOrNull(result?['received_at']),
    );
  }

  final String id;
  final String patientId;
  final String patientName;

  /// Set once the lab has sent results.
  final String? resultId;
  final DateTime? receivedAt;

  /// Shown at the lab.
  final String code;
  final String labName;
  final String labArea;
  final List<String> tests;
  final bool fasting;
  final bool urgent;
  final String doctorName;

  /// ordered, with_doctor, ready.
  final String status;
  final DateTime createdAt;
  final String? summary;
  final bool abnormal;
  final bool critical;
  final String? doctorComment;
  final DateTime? releasedAt;

  bool get isReady => status == 'ready';
}

// ---------- family ----------

class FamilyPerson {
  const FamilyPerson({
    required this.patientId,
    required this.fullName,
    required this.relation,
    this.age,
    required this.hasOwnAccount,
    required this.since,
  });

  factory FamilyPerson.fromJson(Map<String, dynamic> j) => FamilyPerson(
    patientId: j['patient_id'] as String,
    fullName: j['full_name'] as String? ?? '',
    relation: j['relation'] as String? ?? '',
    age: _intOrNull(j['age']),
    hasOwnAccount: j['has_own_account'] == true,
    since: _time(j['since']),
  );

  final String patientId;
  final String fullName;

  /// child, parent, spouse, other.
  final String relation;
  final int? age;
  final bool hasOwnAccount;
  final DateTime since;
}

class FamilyInvite {
  const FamilyInvite({
    required this.id,
    required this.fullName,
    required this.relation,
    required this.from,
    required this.status,
    required this.expiresAt,
  });

  factory FamilyInvite.fromJson(Map<String, dynamic> j) => FamilyInvite(
    id: j['id'] as String,
    fullName: j['full_name'] as String? ?? '',
    relation: j['relation'] as String? ?? '',
    from: j['from'] as String? ?? '',
    status: j['status'] as String? ?? '',
    expiresAt: _time(j['expires_at']),
  );

  final String id;
  final String fullName;
  final String relation;

  /// Received invites: who asked.
  final String from;

  /// pending, accepted, declined, cancelled, expired.
  final String status;
  final DateTime expiresAt;
}

class Family {
  const Family({
    required this.members,
    required this.sent,
    required this.received,
    required this.carers,
  });

  factory Family.fromJson(Map<String, dynamic> j) => Family(
    members: _list(j['members'], FamilyPerson.fromJson),
    sent: _list(j['invites_sent'], FamilyInvite.fromJson),
    received: _list(j['invites_received'], FamilyInvite.fromJson),
    carers: _list(
      j['carers'],
      (c) => (
        id: c['guardian_id'] as String,
        name: c['full_name'] as String? ?? '',
        relation: c['relation'] as String? ?? '',
      ),
    ),
  );

  final List<FamilyPerson> members;
  final List<FamilyInvite> sent;
  final List<FamilyInvite> received;

  /// People who manage the user's care.
  final List<({String id, String name, String relation})> carers;
}

// ---------- privacy ----------

class AccessEntry {
  const AccessEntry({
    required this.at,
    required this.who,
    required this.role,
    required this.detail,
    required this.what,
    required this.action,
    required this.isYou,
  });

  factory AccessEntry.fromJson(Map<String, dynamic> j) => AccessEntry(
    at: _time(j['at']),
    who: j['who'] as String? ?? '',
    role: j['role'] as String? ?? '',
    detail: j['detail'] as String? ?? '',
    what: j['what'] as String? ?? '',
    action: j['action'] as String? ?? '',
    isYou: j['is_you'] == true,
  );

  final DateTime at;
  final String who;

  /// doctor, pharmacist, lab, admin, patient.
  final String role;
  final String detail;
  final String what;

  /// view, change, emergency, export, decision.
  final String action;
  final bool isYou;
}

class AccessLogPage {
  const AccessLogPage(this.entries, this.next);
  factory AccessLogPage.fromJson(Map<String, dynamic> j) {
    final next = j['next'] as String? ?? '';
    return AccessLogPage(
      _list(j['entries'], AccessEntry.fromJson),
      next.isEmpty ? null : next,
    );
  }
  final List<AccessEntry> entries;
  final String? next;
}

class DataExport {
  const DataExport({
    required this.id,
    required this.format,
    required this.status,
    this.sizeBytes,
    required this.createdAt,
    this.expiresAt,
  });

  factory DataExport.fromJson(Map<String, dynamic> j) => DataExport(
    id: j['id'] as String,
    format: j['format'] as String? ?? '',
    status: j['status'] as String? ?? '',
    sizeBytes: _intOrNull(j['size_bytes']),
    createdAt: _time(j['created_at']),
    expiresAt: _timeOrNull(j['expires_at']),
  );

  final String id;

  /// pdf or fhir.
  final String format;

  /// queued, running, ready, failed, expired.
  final String status;
  final int? sizeBytes;
  final DateTime createdAt;
  final DateTime? expiresAt;

  bool get isReady => status == 'ready';
  bool get isWorking => status == 'queued' || status == 'running';
}

class Deletion {
  const Deletion({
    required this.pending,
    this.closeOn,
    required this.upcomingVisits,
    required this.childrenClosing,
    required this.weKeep,
    required this.weRemove,
  });

  factory Deletion.fromJson(Map<String, dynamic> j) => Deletion(
    pending: j['status'] == 'deletion_pending',
    closeOn: _timeOrNull(j['close_on']),
    upcomingVisits: [
      for (final v in (j['upcoming_visits'] as List? ?? const []))
        (v as Map)['name'] as String? ?? '',
    ],
    childrenClosing: [
      for (final v in (j['children_closing'] as List? ?? const []))
        (v as Map)['name'] as String? ?? '',
    ],
    weKeep: [for (final s in (j['we_keep'] as List? ?? const [])) s as String],
    weRemove: [
      for (final s in (j['we_remove'] as List? ?? const [])) s as String,
    ],
  );

  final bool pending;
  final DateTime? closeOn;

  /// Doctors of visits that must be over or cancelled first.
  final List<String> upcomingVisits;
  final List<String> childrenClosing;
  final List<String> weKeep;
  final List<String> weRemove;
}
