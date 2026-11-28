/// Chart access log: who viewed or changed a patient's record.
library;

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'demo_data.dart';

enum AccessKind {
  view('Viewed'),
  change('Changed'),
  emergency('Emergency');

  const AccessKind(this.label);
  final String label;
}

class AccessEntry {
  const AccessEntry({
    required this.kind,
    required this.icon,
    required this.who,
    required this.what,
    required this.when,
    this.note,
  });

  final AccessKind kind;
  final IconData icon;
  final String who;
  final String what;

  /// Shown on two lines: day, then time.
  final String when;
  final String? note;
}

const me = '$doctorName · $doctorRole';

/// "Today\n2:24 PM" for something that just happened.
String stampNow([DateTime? at]) {
  final t = at ?? DateTime.now();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return 'Today\n$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Entries from before this demo session, newest first.
const pastAccess = <String, List<AccessEntry>>{
  'amara': [
    AccessEntry(
      kind: AccessKind.emergency,
      icon: Symbols.emergency_rounded,
      who: 'Dr. Ifeoma Nwosu · On-call GP',
      what: 'Opened chart without a booking',
      note: 'Reason: “Patient called urgent line with chest pain”',
      when: '22 Nov\n11:40 PM',
    ),
    AccessEntry(
      kind: AccessKind.view,
      icon: Symbols.visibility_rounded,
      who: 'Bisi A. · Navid support',
      what: 'Viewed payments only',
      note: 'Medical notes hidden from support staff',
      when: '20 Nov\n9:15 AM',
    ),
    AccessEntry(
      kind: AccessKind.change,
      icon: Symbols.edit_rounded,
      who: 'Amara Okafor · Patient',
      what: 'Added blood pressure 168/104',
      when: '19 Nov\n7:02 AM',
    ),
  ],
  'chinedu': [
    AccessEntry(
      kind: AccessKind.change,
      icon: Symbols.prescriptions_rounded,
      who: me,
      what: 'Prescribed lisinopril 10 mg',
      when: '28 Oct\n10:12 AM',
    ),
    AccessEntry(
      kind: AccessKind.view,
      icon: Symbols.visibility_rounded,
      who: me,
      what: 'Opened chart for booked consult',
      when: '28 Oct\n9:58 AM',
    ),
  ],
  'bola': [
    AccessEntry(
      kind: AccessKind.view,
      icon: Symbols.visibility_rounded,
      who: 'Tunde O. · Partner lab',
      what: 'Uploaded kidney function result',
      note: 'Lab staff see test orders only',
      when: 'Today\n8:12 AM',
    ),
  ],
};

/// What an audit entry is about.
enum AuditArea {
  chart('Chart'),
  application('Doctor application'),
  support('Support ticket'),
  partner('Partner'),
  log('Audit log');

  const AuditArea(this.label);
  final String label;
}

/// One line of the admin audit log: an entry plus what it was about.
class AuditItem {
  const AuditItem({
    required this.record,
    required this.area,
    required this.entry,
  });

  /// Patient or applicant name, or "Audit log".
  final String record;
  final AuditArea area;
  final AccessEntry entry;

  bool get isAdmin => area != AuditArea.chart;
}

const _adminWho = 'Funke Adebayo · Operations lead';

/// The whole platform's log from before this demo session, newest first.
final List<AuditItem> pastTrail = [
  AuditItem(
    record: 'Bola Adebayo',
    area: AuditArea.chart,
    entry: pastAccess['bola']![0],
  ),
  const AuditItem(
    record: 'Dr. Kemi Adeyemi',
    area: AuditArea.application,
    entry: AccessEntry(
      kind: AccessKind.change,
      icon: Symbols.verified_user_rounded,
      who: _adminWho,
      what: 'Approved: Dr. Kemi Adeyemi',
      note: 'Second approval by Dr. Emeka N. · Medical director',
      when: '24 Nov\n4:10 PM',
    ),
  ),
  AuditItem(
    record: 'Amara Okafor',
    area: AuditArea.chart,
    entry: pastAccess['amara']![0],
  ),
  AuditItem(
    record: 'Amara Okafor',
    area: AuditArea.chart,
    entry: pastAccess['amara']![1],
  ),
  AuditItem(
    record: 'Amara Okafor',
    area: AuditArea.chart,
    entry: pastAccess['amara']![2],
  ),
  const AuditItem(
    record: 'Dr. Paul Okon',
    area: AuditArea.application,
    entry: AccessEntry(
      kind: AccessKind.change,
      icon: Symbols.block_rounded,
      who: _adminWho,
      what: 'Rejected: Dr. Paul Okon',
      note: 'Not on the MDCN register',
      when: '15 Nov\n11:02 AM',
    ),
  ),
  AuditItem(
    record: 'Chinedu Eze',
    area: AuditArea.chart,
    entry: pastAccess['chinedu']![0],
  ),
  AuditItem(
    record: 'Chinedu Eze',
    area: AuditArea.chart,
    entry: pastAccess['chinedu']![1],
  ),
];

/// The log as CSV, one row per entry, for spreadsheets.
String auditCsv(Iterable<AuditItem> items) {
  String cell(String? v) {
    final s = (v ?? '').replaceAll('\n', ' ');
    return s.contains(RegExp(r'[",]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final rows = [
    'When,Who,Action,Note,Record,Area,Kind',
    for (final i in items)
      [
        i.entry.when,
        i.entry.who,
        i.entry.what,
        i.entry.note,
        i.record,
        i.area.label,
        i.entry.kind.label,
      ].map(cell).join(','),
  ];
  return rows.join('\n');
}
