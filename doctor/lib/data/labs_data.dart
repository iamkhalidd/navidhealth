/// Demo lab catalogue and partner labs for ordering tests.
library;

enum Sample {
  blood('Blood tests'),
  urine('Urine'),
  heart('Heart tests');

  const Sample(this.label);
  final String label;
}

class LabTest {
  const LabTest(
    this.id,
    this.name,
    this.sample,
    this.price,
    this.turnaround, {
    this.fasting = false,
  });

  final String id;
  final String name;
  final Sample sample;

  /// In naira.
  final int price;
  final String turnaround;
  final bool fasting;

  /// Blood and urine can be collected at home; heart tests need a visit.
  bool get homeOk => sample != Sample.heart;
}

const labTests = [
  LabTest('fbc', 'Full blood count', Sample.blood, 6500, '24 h'),
  LabTest('kidney', 'Kidney function (eGFR)', Sample.blood, 9000, '24 h'),
  LabTest('lipid', 'Lipid panel', Sample.blood, 12000, '24 h', fasting: true),
  LabTest('hba1c', 'HbA1c', Sample.blood, 10500, '48 h'),
  LabTest(
    'glucose',
    'Fasting blood sugar',
    Sample.blood,
    3500,
    'Same day',
    fasting: true,
  ),
  LabTest('tsh', 'Thyroid (TSH)', Sample.blood, 11000, '48 h'),
  LabTest('urine', 'Urinalysis', Sample.urine, 4000, 'Same day'),
  LabTest('ecg', 'ECG (12-lead)', Sample.heart, 15000, 'Same day'),
  LabTest('holter', '24-hour heart monitor', Sample.heart, 45000, '3 days'),
];

LabTest labTestById(String id) => labTests.firstWhere((t) => t.id == id);

/// What the AI draft suggests for each consult.
const suggestedTests = {
  'c1': ['kidney', 'lipid'],
  'c2': ['holter', 'tsh'],
  'c3': ['ecg', 'lipid', 'fbc'],
  'c4': ['kidney', 'fbc', 'urine'],
  'c5': ['ecg'],
};

class Lab {
  const Lab(this.id, this.name, this.detail, {this.fee = 0});
  final String id;
  final String name;
  final String detail;
  final int fee;
  bool get home => id == 'home';
}

const labs = [
  Lab(
    'clearpath',
    'Clearpath Diagnostics, Ikeja',
    '1.8 km · open 7 AM to 6 PM',
  ),
  Lab(
    'home',
    'Home sample collection',
    'A Navid nurse visits tomorrow morning',
    fee: 3000,
  ),
];

Lab labById(String id) => labs.firstWhere((l) => l.id == id);

class LabOrder {
  const LabOrder({
    required this.tests,
    required this.lab,
    required this.urgent,
    required this.code,
  });

  final List<LabTest> tests;
  final Lab lab;
  final bool urgent;
  final String code;
  bool get fasting => tests.any((t) => t.fasting);
  int get total => tests.fold(lab.fee, (sum, t) => sum + t.price);
  String get names => tests.map((t) => t.name).join(', ');
}
