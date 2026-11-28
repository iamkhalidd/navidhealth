/// Demo inbox: message threads and requests that need the doctor.
library;

enum ThreadKind { patient, colleague, team }

class InboxThread {
  const InboxThread({
    required this.id,
    required this.from,
    required this.initials,
    required this.preview,
    required this.time,
    required this.kind,
    this.patientId,
    this.unread = 0,
    this.flag,
  });

  final String id;
  final String from;
  final String initials;
  final String preview;
  final String time;
  final ThreadKind kind;
  final String? patientId;
  final int unread;

  /// Set when the AI triage thinks it needs a reply today.
  final String? flag;
  bool get urgent => flag != null;
}

const demoThreads = [
  InboxThread(
    id: 't1',
    from: 'Amara Okafor',
    initials: 'AO',
    preview: 'Better. It only comes when I climb stairs now.',
    time: '9:05',
    kind: ThreadKind.patient,
    patientId: 'amara',
    unread: 2,
  ),
  InboxThread(
    id: 't2',
    from: 'Musa Ibrahim',
    initials: 'MI',
    preview: 'My BP reading this morning was 162/98',
    time: '8:51',
    kind: ThreadKind.patient,
    patientId: 'musa',
    unread: 1,
    flag: 'BP high · reply today',
  ),
  InboxThread(
    id: 't3',
    from: 'Chinedu Eze',
    initials: 'CE',
    preview: 'Thank you doctor, the new tablets are fine',
    time: 'Tue',
    kind: ThreadKind.patient,
    patientId: 'chinedu',
  ),
  InboxThread(
    id: 't4',
    from: 'Dr. Ngozi Ade',
    initials: 'NA',
    preview: 'Can you take my 3 PM follow-up?',
    time: 'Tue',
    kind: ThreadKind.colleague,
  ),
  InboxThread(
    id: 't5',
    from: 'Navid care team',
    initials: 'NC',
    preview: 'Your November payout summary is ready',
    time: 'Mon',
    kind: ThreadKind.team,
  ),
];

enum RequestKind {
  refill('REFILL', 'Approve refill', 'Refill sent to pharmacy · patient told'),
  lab('LAB RESULT', 'Review & sign', 'Signed · result sent to patient'),
  sickNote('SICK NOTE', 'Issue note', 'Note issued · sent to patient');

  const RequestKind(this.tag, this.yes, this.doneText);
  final String tag;
  final String yes;
  final String doneText;
}

class InboxRequest {
  const InboxRequest({
    required this.id,
    required this.kind,
    required this.when,
    required this.title,
    required this.patientId,
    this.patientName,
    this.detail,
    this.urgent = false,
  });

  final String id;
  final RequestKind kind;
  final String when;
  final String title;
  final String patientId;

  /// Live requests carry the name; demo ones look it up by [patientId].
  final String? patientName;

  /// Extra context after the patient's name, e.g. "last BP 142/90".
  final String? detail;
  final bool urgent;
}

const demoRequests = [
  InboxRequest(
    id: 'r1',
    kind: RequestKind.refill,
    when: 'Requested 40 min ago',
    title: 'Amlodipine 5 mg · 30 days',
    patientId: 'chinedu',
    detail: 'last BP 142/90',
  ),
  InboxRequest(
    id: 'r2',
    kind: RequestKind.lab,
    when: 'Today, 8:12 AM',
    title: 'Kidney function · eGFR 48 (low)',
    patientId: 'bola',
    urgent: true,
  ),
  InboxRequest(
    id: 'r3',
    kind: RequestKind.lab,
    when: 'Today, 7:40 AM',
    title: 'Lipid panel · LDL 4.1 mmol/L (high)',
    patientId: 'amara',
  ),
  InboxRequest(
    id: 'r4',
    kind: RequestKind.sickNote,
    when: 'Yesterday',
    title: 'Work excuse · 2 days',
    patientId: 'halima',
  ),
];

/// Urgent first, then unread, then the original order.
List<T> urgentFirst<T>(
  List<T> items,
  bool Function(T) urgent, [
  bool Function(T)? unread,
]) {
  int rank(T x) => urgent(x)
      ? 0
      : (unread != null && unread(x))
      ? 1
      : 2;
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final r = rank(a.$2).compareTo(rank(b.$2));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
  return [for (final (_, x) in indexed) x];
}
