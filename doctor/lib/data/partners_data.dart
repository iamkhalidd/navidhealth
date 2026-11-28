/// Demo partner pharmacies and labs for the admin Pharmacies & labs screen.
library;

enum PartnerType {
  pharmacy('Pharmacies', 'Codes scanned (7 days)', 'Avg. time to ready'),
  lab('Labs', 'Tests (7 days)', 'Avg. result time');

  const PartnerType(this.label, this.countLabel, this.timeLabel);
  final String label;
  final String countLabel;
  final String timeLabel;
}

enum PartnerStatus { active, paused, pending }

/// What a new partner must hand in before going live.
enum Requirement {
  licence('Premises licence', 'PCN for pharmacies, MLSCN for labs'),
  superintendent(
    'Named superintendent',
    'Pharmacist or lab scientist in charge',
  ),
  payout('Payout account', 'Checked by finance, never typed in here'),
  testScan('Test scan', 'Scanned a sample prescription code');

  const Requirement(this.label, this.hint);
  final String label;
  final String hint;
}

class Partner {
  const Partner({
    required this.id,
    required this.type,
    required this.name,
    required this.area,
    required this.count,
    required this.time,
    required this.note,
    this.pending = false,
    this.late = false,
    this.received = const {},
  });

  final String id;
  final PartnerType type;
  final String name;
  final String area;

  /// Codes scanned or tests run in 7 days.
  final String count;

  /// Average time to ready or to result.
  final String time;
  final String note;

  /// New partner, not live yet.
  final bool pending;

  /// Slower than the 48 h result target.
  final bool late;

  /// For pending partners: what's already in.
  final Set<Requirement> received;
}

const demoPartners = [
  Partner(
    id: 'p1',
    type: PartnerType.pharmacy,
    name: 'HealthPlus · Lekki',
    area: 'Lagos',
    count: '186',
    time: '22 min',
    note: 'Delivers within 5 km',
  ),
  Partner(
    id: 'p2',
    type: PartnerType.pharmacy,
    name: 'MedPlus · Wuse II',
    area: 'Abuja',
    count: '142',
    time: '31 min',
    note: 'Open 24 hours',
  ),
  Partner(
    id: 'p3',
    type: PartnerType.pharmacy,
    name: 'Alpha Pharmacy · Ring Road',
    area: 'Ibadan',
    count: '0',
    time: '—',
    note: 'Paused: 3 codes given without scanning',
  ),
  Partner(
    id: 'p4',
    type: PartnerType.pharmacy,
    name: 'Kano Central Pharmacy',
    area: 'Kano',
    count: '64',
    time: '40 min',
    note: 'Hausa-speaking staff',
  ),
  Partner(
    id: 'p5',
    type: PartnerType.pharmacy,
    name: 'Bayo Chemists',
    area: 'Lagos',
    count: '—',
    time: '—',
    note: 'Waiting for PCN licence copy',
    pending: true,
    received: {
      Requirement.superintendent,
      Requirement.payout,
      Requirement.testScan,
    },
  ),
  Partner(
    id: 'l1',
    type: PartnerType.lab,
    name: 'Synlab · Victoria Island',
    area: 'Lagos',
    count: '91',
    time: '26 h',
    note: 'Home sample collection',
  ),
  Partner(
    id: 'l2',
    type: PartnerType.lab,
    name: 'Clina-Lancet · Garki',
    area: 'Abuja',
    count: '58',
    time: '51 h',
    note: 'Late: target is 48 h',
    late: true,
  ),
  Partner(
    id: 'l3',
    type: PartnerType.lab,
    name: 'Afriglobal Labs',
    area: 'Port Harcourt',
    count: '33',
    time: '30 h',
    note: 'Results by PDF upload',
  ),
];

/// Partners paused when the demo starts.
const startPaused = {'p3'};

/// Reasons an admin can give for pausing.
const pauseReasons = [
  'Gave medicine without scanning the code',
  'Licence expired or under review',
  'Results or orders running late',
  'Patient safety complaint',
];
