// Turns API answers into the doctor app's own models.

import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;

import 'package:material_symbols_icons/symbols.dart';

import '../data/admin_data.dart';
import '../data/audit_data.dart';
import '../data/demo_data.dart';

/// Lagos is UTC+1 all year (no daylight saving).
DateTime wat(DateTime t) => t.toUtc().add(const Duration(hours: 1));

/// "2:30 PM", Lagos time.
String clock(DateTime t) {
  final l = wat(t);
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final m = l.minute.toString().padLeft(2, '0');
  return '$h:$m ${l.hour < 12 ? 'AM' : 'PM'}';
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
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

/// "2026-11-27" → "Fri 27 Nov".
String dayLabelFor(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return date;
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

ConsultStatus statusFrom(String s) => switch (s) {
  'waiting' || 'in_progress' => ConsultStatus.waiting,
  'note_to_sign' => ConsultStatus.noteToSign,
  'completed' => ConsultStatus.done,
  'no_show' => ConsultStatus.noShow,
  _ => ConsultStatus.upcoming,
};

ConsultMode modeFrom(String m) => switch (m) {
  'audio' => ConsultMode.audio,
  'chat' => ConsultMode.chat,
  _ => ConsultMode.video,
};

Consult consultFrom(n.Consult c) => Consult(
  id: c.id,
  // Age and sex come with the chart; the day list only has the name.
  patient: Patient(
    id: c.patientId,
    name: c.patientName.trim().isEmpty ? 'Patient' : c.patientName.trim(),
    age: 0,
    sex: '',
  ),
  time: clock(c.start),
  mode: modeFrom(c.mode),
  reason: c.reason.trim().isEmpty ? 'No reason given' : c.reason.trim(),
  status: statusFrom(c.status),
  flag: c.redFlag ? 'The safety check raised a red flag.' : null,
);

/// "09:00" → 9:00.
TimeOfDay timeFrom(String hhmm) {
  final parts = hhmm.split(':');
  return TimeOfDay(
    hour: int.tryParse(parts.first) ?? 0,
    minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
  );
}

String hhmm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

int minutes(TimeOfDay t) => t.hour * 60 + t.minute;

/// The chart's patient, with what the day list lacks (age, sex, allergies).
Patient patientFrom(n.PatientChart c) => Patient(
  id: c.id,
  name: c.fullName.trim().isEmpty ? 'Patient' : c.fullName.trim(),
  age: c.age ?? 0,
  sex: switch (c.sex) {
    'female' => 'F',
    'male' => 'M',
    _ => '',
  },
  allergies: [for (final a in c.chart.allergies) a.name],
  conditions: [for (final x in c.chart.conditions) x.name],
);

const _vitalOrder = [
  'blood_pressure',
  'heart_rate',
  'spo2',
  'temperature',
  'glucose',
  'weight',
];

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

Vital vitalFrom(n.Vital v) {
  final (label, value, unit) = switch (v.kind) {
    'blood_pressure' => (
      'BP',
      '${_num(v.value)}/${_num(v.value2 ?? 0)}',
      v.unit.isEmpty ? 'mmHg' : v.unit,
    ),
    'heart_rate' => ('Pulse', _num(v.value), v.unit.isEmpty ? 'bpm' : v.unit),
    'spo2' => ('SpO₂', _num(v.value), '%'),
    'temperature' => ('Temp', _num(v.value), v.unit.isEmpty ? '°C' : v.unit),
    'glucose' => ('Glucose', _num(v.value), v.unit),
    'weight' => ('Weight', _num(v.value), v.unit.isEmpty ? 'kg' : v.unit),
    _ => (v.kind, _num(v.value), v.unit),
  };
  return Vital(
    label,
    value,
    unit,
    level: v.flag == 'check_soon' ? VitalLevel.check : VitalLevel.normal,
  );
}

/// "Today, 2:10 PM" or "12 Aug, 2:10 PM", Lagos time.
String whenLabel(DateTime t, {DateTime? now}) {
  final l = wat(t);
  final today = wat(now ?? DateTime.now());
  final sameDay =
      l.year == today.year && l.month == today.month && l.day == today.day;
  return '${sameDay ? 'Today' : '${l.day} ${_months[l.month - 1]}'}, ${clock(t)}';
}

Chart chartFrom(n.PatientChart c) {
  final latest = [...c.chart.latest]
    ..sort((a, b) {
      int rank(String k) {
        final i = _vitalOrder.indexOf(k);
        return i < 0 ? _vitalOrder.length : i;
      }

      return rank(a.kind).compareTo(rank(b.kind));
    });
  final newest = latest.isEmpty
      ? null
      : latest.map((v) => v.measuredAt).reduce((a, b) => a.isAfter(b) ? a : b);
  return Chart(
    navidId: c.navidId,
    bloodGroup: c.chart.bloodGroup,
    vitals: [for (final v in latest) vitalFrom(v)],
    vitalsWhen: newest == null ? null : whenLabel(newest),
    visitCount: c.chart.visits,
    medicinesShared: false,
  );
}

/// "2:10 PM" today, "Yesterday", or "12 Aug" for inbox rows.
String shortWhen(DateTime t, {DateTime? now}) {
  final l = wat(t);
  final today = wat(now ?? DateTime.now());
  final day = DateTime(l.year, l.month, l.day);
  final diff = DateTime(today.year, today.month, today.day).difference(day);
  if (diff.inDays == 0) return clock(t);
  if (diff.inDays == 1) return 'Yesterday';
  return '${l.day} ${_months[l.month - 1]}';
}

/// One of this doctor's own audit entries, as the access log shows it.
AccessEntry accessFrom(n.DoctorAuditItem x) {
  final kind = switch (x.action) {
    'view' => AccessKind.view,
    'emergency' => AccessKind.emergency,
    _ => AccessKind.change,
  };
  final l = wat(x.at);
  return AccessEntry(
    kind: kind,
    icon: switch (kind) {
      AccessKind.view => Symbols.visibility_rounded,
      AccessKind.emergency => Symbols.emergency_rounded,
      AccessKind.change => Symbols.edit_rounded,
    },
    who: me,
    what: x.what,
    note: x.record.isEmpty ? null : x.record,
    when: '${l.day} ${_months[l.month - 1]}\n${clock(x.at)}',
  );
}

/// A doctor applicant from the admin queue.
Applicant applicantFrom(n.AdminApplicant a, {DateTime? now}) {
  final waited = (now ?? DateTime.now()).difference(a.appliedAt);
  final waiting = switch (waited) {
    Duration(inMinutes: < 60) => 'Just now',
    Duration(inHours: < 24) => '${waited.inHours} h',
    Duration(inDays: 1) => '1 day',
    _ => '${waited.inDays} days',
  };
  return Applicant(
    id: a.id,
    name: a.name,
    specialty: a.specialty,
    waiting: waiting,
    meta: [
      'MDCN ${a.folio}',
      if (a.years > 0)
        '${a.years} ${a.years == 1 ? 'year' : 'years'} practising',
    ].join(' · '),
    live: true,
    askedMore: a.status == 'more_info',
    lastReason: a.lastReason,
    approvals: a.approvals,
    needs: a.approvalsNeeded,
    youApproved: a.youApproved,
  );
}
