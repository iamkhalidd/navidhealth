/// Demo formulary and prescribing safety checks. Not clinical advice: a
/// real build uses a licensed drug database.
library;

import 'demo_data.dart';

class Dose {
  const Dose(this.label, this.mg);
  final String label;
  final int mg;
}

class Drug {
  const Drug({
    required this.id,
    required this.name,
    required this.kind,
    required this.doses,
    required this.maxMg,
    required this.how,
    this.allergyGroup,
    this.controlled = false,
  });

  final String id;
  final String name;

  /// Drug class in plain words, e.g. "Penicillin antibiotic".
  final String kind;
  final List<Dose> doses;

  /// Highest single dose that can be sent.
  final int maxMg;

  /// How often and for how long, e.g. "once daily · 30 days".
  final String how;

  /// Matches an entry in Patient.allergies, e.g. "Penicillin".
  final String? allergyGroup;

  /// Can't be prescribed remotely on Navid.
  final bool controlled;
}

const formulary = [
  Drug(
    id: 'amlodipine',
    name: 'Amlodipine',
    kind: 'Calcium channel blocker',
    doses: [Dose('5 mg', 5), Dose('10 mg', 10), Dose('20 mg', 20)],
    maxMg: 10,
    how: 'once daily · 30 days',
  ),
  Drug(
    id: 'lisinopril',
    name: 'Lisinopril',
    kind: 'ACE inhibitor',
    doses: [Dose('5 mg', 5), Dose('10 mg', 10), Dose('20 mg', 20)],
    maxMg: 40,
    how: 'once daily · 30 days',
  ),
  Drug(
    id: 'atorvastatin',
    name: 'Atorvastatin',
    kind: 'Statin',
    doses: [Dose('10 mg', 10), Dose('20 mg', 20), Dose('40 mg', 40)],
    maxMg: 80,
    how: 'once at night · 30 days',
  ),
  Drug(
    id: 'amoxicillin',
    name: 'Amoxicillin',
    kind: 'Penicillin antibiotic',
    doses: [Dose('250 mg', 250), Dose('500 mg', 500), Dose('1 g', 1000)],
    maxMg: 1000,
    how: 'three times daily · 7 days',
    allergyGroup: 'Penicillin',
  ),
  Drug(
    id: 'clarithromycin',
    name: 'Clarithromycin',
    kind: 'Macrolide antibiotic',
    doses: [Dose('250 mg', 250), Dose('500 mg', 500), Dose('1 g', 1000)],
    maxMg: 500,
    how: 'twice daily · 7 days',
  ),
  Drug(
    id: 'cotrimoxazole',
    name: 'Co-trimoxazole',
    kind: 'Sulfonamide antibiotic',
    doses: [Dose('480 mg', 480), Dose('960 mg', 960)],
    maxMg: 960,
    how: 'twice daily · 5 days',
    allergyGroup: 'Sulfa drugs',
  ),
  Drug(
    id: 'ibuprofen',
    name: 'Ibuprofen',
    kind: 'Anti-inflammatory painkiller',
    doses: [Dose('200 mg', 200), Dose('400 mg', 400), Dose('800 mg', 800)],
    maxMg: 800,
    how: 'three times daily with food · 5 days',
  ),
  Drug(
    id: 'tramadol',
    name: 'Tramadol',
    kind: 'Opioid painkiller',
    doses: [Dose('50 mg', 50), Dose('100 mg', 100)],
    maxMg: 100,
    how: 'up to four times daily · 5 days',
    controlled: true,
  ),
];

Drug drugById(String id) => formulary.firstWhere((d) => d.id == id);

/// Pairs that need care, keyed by drug id. Either side can be the new one.
const _interactions = <(String, String), String>{
  ('clarithromycin', 'atorvastatin'):
      'Clarithromycin raises statin levels and the risk of muscle damage. '
      'Pause atorvastatin during the course, or choose another antibiotic.',
  ('clarithromycin', 'amlodipine'):
      'Clarithromycin raises amlodipine levels. Watch for dizziness and '
      'swollen ankles, or choose another antibiotic.',
  ('ibuprofen', 'lisinopril'):
      'Together they can harm the kidneys and weaken blood pressure control. '
      'Use the shortest course, or choose paracetamol.',
  ('ibuprofen', 'amlodipine'):
      'Ibuprofen can raise blood pressure and weaken amlodipine. Use the '
      'shortest course, or choose paracetamol.',
};

String? interactionText(String a, String b) =>
    _interactions[(a, b)] ?? _interactions[(b, a)];

enum CheckTone { stop, warn, ok, info }

class SafetyCheck {
  const SafetyCheck(this.tone, this.title, this.text);
  final CheckTone tone;
  final String title;
  final String text;
}

/// Overall result: stop blocks sending; warn needs a reason.
enum RxLevel { ok, warn, stop }

class RxCheck {
  const RxCheck(this.level, this.checks);
  final RxLevel level;
  final List<SafetyCheck> checks;
}

/// The ids of formulary drugs in a current medicine list.
String? _drugIdOf(Medicine m) {
  final name = m.name.toLowerCase();
  for (final d in formulary) {
    if (name.startsWith(d.name.toLowerCase())) return d.id;
  }
  return null;
}

RxCheck checkPrescription({
  required Drug drug,
  required Dose dose,
  required Patient patient,
  required List<Medicine> current,
}) {
  final stops = <SafetyCheck>[];
  final warns = <SafetyCheck>[];
  final oks = <SafetyCheck>[];
  final infos = <SafetyCheck>[];

  if (drug.controlled) {
    stops.add(
      SafetyCheck(
        CheckTone.stop,
        'Controlled medicine',
        '${drug.name} can’t be prescribed remotely on Navid. Refer for an '
            'in-person review.',
      ),
    );
  }

  final allergy = drug.allergyGroup;
  final allergic =
      allergy != null &&
      patient.allergies.any((a) => a.toLowerCase() == allergy.toLowerCase());
  if (allergic) {
    stops.add(
      SafetyCheck(
        CheckTone.stop,
        'Allergy: ${allergy.toLowerCase()}',
        '${patient.firstName} is allergic to ${allergy.toLowerCase()}. '
            '${drug.name} is a ${drug.kind.toLowerCase()}. Choose a '
            'different medicine.',
      ),
    );
  } else {
    oks.add(
      SafetyCheck(
        CheckTone.ok,
        'Allergy',
        patient.allergies.isEmpty
            ? 'No known allergies'
            : 'No match with ${patient.allergies.join(', ').toLowerCase()}',
      ),
    );
  }

  if (dose.mg > drug.maxMg) {
    stops.add(
      SafetyCheck(
        CheckTone.stop,
        'Above maximum dose',
        '${drug.name} maximum is ${drug.maxMg} mg per dose. '
            '${dose.label} can’t be sent.',
      ),
    );
  } else {
    oks.add(const SafetyCheck(CheckTone.ok, 'Dose', 'Within normal range'));
  }

  for (final m in current) {
    final id = _drugIdOf(m);
    if (id == null) continue;
    if (id == drug.id) {
      infos.add(
        SafetyCheck(
          CheckTone.info,
          'Replaces ${m.name}',
          'The old prescription stops when you sign.',
        ),
      );
      continue;
    }
    final text = interactionText(drug.id, id);
    if (text != null) {
      warns.add(SafetyCheck(CheckTone.warn, 'Interaction: ${m.name}', text));
    }
  }
  if (warns.isEmpty) {
    oks.add(
      SafetyCheck(
        CheckTone.ok,
        'Interactions',
        current.isEmpty
            ? 'No current medicines'
            : 'None with current medicines',
      ),
    );
  }

  final level = stops.isNotEmpty
      ? RxLevel.stop
      : warns.isNotEmpty
      ? RxLevel.warn
      : RxLevel.ok;
  return RxCheck(level, [
    ...stops,
    ...warns,
    ...oks,
    if (level != RxLevel.stop) ...infos,
  ]);
}

/// Reasons a doctor can give to go ahead despite a warning.
const overrideReasons = [
  'Will review the other medicine',
  'No safer option',
  'Discussed with patient',
];

class Prescription {
  const Prescription({
    required this.drug,
    required this.dose,
    required this.code,
    this.overrideReason,
  });

  final Drug drug;
  final Dose dose;

  /// One-time code a partner pharmacy checks.
  final String code;
  final String? overrideReason;

  String get label => '${drug.name} ${dose.label}';
}
