// Doctor-side JSON: the day's list, weekly hours and a patient's chart.

import 'models.dart';
import 'records.dart';

/// GET /v1/d/today: the doctor's consults for today (Lagos time).
class DoctorToday {
  const DoctorToday({
    required this.date,
    required this.consults,
    required this.waiting,
    this.next,
    required this.redFlags,
    required this.total,
    required this.done,
    required this.waitingCount,
    required this.noShow,
  });

  factory DoctorToday.fromJson(Map<String, dynamic> j) {
    final counts = j['counts'] as Map<String, dynamic>? ?? const {};
    return DoctorToday(
      date: j['date'] as String,
      consults: [
        for (final c in (j['consults'] as List? ?? const []))
          Consult.fromJson(c as Map<String, dynamic>),
      ],
      waiting: [for (final id in (j['waiting'] as List? ?? const [])) '$id'],
      next: j['next'] == null
          ? null
          : Consult.fromJson(j['next'] as Map<String, dynamic>),
      redFlags: j['red_flags'] as int? ?? 0,
      total: counts['total'] as int? ?? 0,
      done: counts['done'] as int? ?? 0,
      waitingCount: counts['waiting'] as int? ?? 0,
      noShow: counts['no_show'] as int? ?? 0,
    );
  }

  /// YYYY-MM-DD.
  final String date;

  /// In time order.
  final List<Consult> consults;

  /// Consult ids in the waiting room, longest wait first.
  final List<String> waiting;
  final Consult? next;
  final int redFlags;
  final int total;
  final int done;
  final int waitingCount;
  final int noShow;
}

/// One weekly window. Weekday is ISO (Monday = 1); times are HH:MM, WAT.
class Hours {
  const Hours({
    required this.weekday,
    required this.starts,
    required this.ends,
    this.slotMins = 30,
  });

  factory Hours.fromJson(Map<String, dynamic> j) => Hours(
    weekday: j['weekday'] as int,
    starts: j['starts'] as String,
    ends: j['ends'] as String,
    slotMins: j['slot_mins'] as int? ?? 30,
  );

  final int weekday;
  final String starts;
  final String ends;

  /// 10, 15, 20, 30, 45 or 60.
  final int slotMins;

  Map<String, dynamic> toJson() => {
    'weekday': weekday,
    'starts': starts,
    'ends': ends,
    'slot_mins': slotMins,
  };
}

/// GET /v1/d/patients/{id}: who the patient is, plus their health record.
/// Opening it is written to the patient's access log on the server.
class PatientChart {
  const PatientChart({
    required this.id,
    required this.navidId,
    required this.fullName,
    this.age,
    this.sex,
    required this.chart,
  });

  factory PatientChart.fromJson(Map<String, dynamic> j) {
    final p = j['profile'] as Map<String, dynamic>? ?? const {};
    return PatientChart(
      id: p['id'] as String? ?? '',
      navidId: p['navid_id'] as String? ?? '',
      fullName: p['full_name'] as String? ?? '',
      age: (p['age'] as num?)?.toInt(),
      sex: p['sex'] as String?,
      chart: Chart.fromJson(j),
    );
  }

  final String id;
  final String navidId;
  final String fullName;
  final int? age;

  /// female, male, or null when not given.
  final String? sex;
  final Chart chart;
}

/// One record this doctor opened or changed (GET /v1/d/audit).
class DoctorAuditItem {
  const DoctorAuditItem({
    required this.id,
    required this.at,
    required this.patientId,
    required this.patient,
    required this.navidId,
    required this.what,
    required this.action,
    required this.record,
  });

  factory DoctorAuditItem.fromJson(Map<String, dynamic> j) => DoctorAuditItem(
    id: (j['id'] as num).toInt(),
    at: DateTime.parse(j['at'] as String),
    patientId: j['patient_id'] as String? ?? '',
    patient: j['patient'] as String? ?? '',
    navidId: j['navid_id'] as String? ?? '',
    what: j['what'] as String? ?? '',
    action: j['action'] as String? ?? '',
    record: j['record'] as String? ?? '',
  );

  final int id;
  final DateTime at;
  final String patientId;
  final String patient;
  final String navidId;

  /// Plain words, e.g. "Opened the health record".
  final String what;

  /// view, change, emergency, export or decision.
  final String action;
  final String record;
}

class DoctorAuditPage {
  const DoctorAuditPage({required this.items, this.next});

  factory DoctorAuditPage.fromJson(Map<String, dynamic> j) => DoctorAuditPage(
    items: [
      for (final x in (j['items'] as List? ?? const []))
        DoctorAuditItem.fromJson(x as Map<String, dynamic>),
    ],
    next: (j['next'] as String?)?.isEmpty ?? true ? null : j['next'] as String,
  );

  final List<DoctorAuditItem> items;

  /// Pass as `before` for older entries; null on the last page.
  final String? next;
}

/// Time off the doctor marked.
class TimeBlock {
  const TimeBlock({
    required this.id,
    required this.start,
    required this.end,
    this.reason,
  });

  factory TimeBlock.fromJson(Map<String, dynamic> j) => TimeBlock(
    id: j['id'] as String,
    start: DateTime.parse(j['start'] as String),
    end: DateTime.parse(j['end'] as String),
    reason: j['reason'] as String?,
  );

  final String id;
  final DateTime start;
  final DateTime end;
  final String? reason;
}

/// GET /v1/d/schedule: a week from Monday 00:00 Lagos time.
class DoctorSchedule {
  const DoctorSchedule({
    required this.weekStart,
    required this.hours,
    required this.consults,
    required this.blocks,
  });

  factory DoctorSchedule.fromJson(Map<String, dynamic> j) => DoctorSchedule(
    weekStart: DateTime.parse(j['week_start'] as String),
    hours: [
      for (final h in (j['hours'] as List? ?? const []))
        Hours.fromJson(h as Map<String, dynamic>),
    ],
    consults: [
      for (final c in (j['consults'] as List? ?? const []))
        Consult.fromJson(c as Map<String, dynamic>),
    ],
    blocks: [
      for (final b in (j['blocks'] as List? ?? const []))
        TimeBlock.fromJson(b as Map<String, dynamic>),
    ],
  );

  final DateTime weekStart;
  final List<Hours> hours;
  final List<Consult> consults;
  final List<TimeBlock> blocks;
}
