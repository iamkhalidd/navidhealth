/// Demo data for consult notes: ICD-10 codes and AI drafts.
library;

class Icd {
  const Icd(this.code, this.name);
  final String code;
  final String name;

  /// The name up to the first comma, for short chips.
  String get shortName => name.split(',').first;
}

/// A small slice of ICD-10 for the demo search.
const icdCatalog = [
  Icd('I10', 'Essential (primary) hypertension'),
  Icd('R03.0', 'Elevated blood-pressure reading, no diagnosis of hypertension'),
  Icd('R07.89', 'Other chest pain'),
  Icd('R07.9', 'Chest pain, unspecified'),
  Icd('I20.9', 'Angina pectoris, unspecified'),
  Icd('R00.0', 'Tachycardia, unspecified'),
  Icd('R00.2', 'Palpitations'),
  Icd('E78.5', 'Hyperlipidaemia, unspecified'),
  Icd('R51.9', 'Headache, unspecified'),
  Icd('R60.0', 'Localised oedema'),
  Icd('I50.9', 'Heart failure, unspecified'),
  Icd('E11.9', 'Type 2 diabetes without complications'),
];

/// A code saved on the server may not be in this list: show the code alone.
Icd icdByCode(String code) =>
    icdCatalog.firstWhere((i) => i.code == code, orElse: () => Icd(code, code));

/// Codes whose code or name contains [query], ignoring case.
List<Icd> searchIcd(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  return icdCatalog
      .where(
        (i) =>
            i.code.toLowerCase().contains(q) ||
            i.name.toLowerCase().contains(q),
      )
      .toList();
}

/// What Navid Assist wrote from a recorded call. The doctor must check it.
class AiDraft {
  const AiDraft({
    required this.subjective,
    required this.objective,
    this.suggestedCodes = const [],
    this.tests,
    this.followUp,
  });

  final String subjective;
  final String objective;
  final List<String> suggestedCodes;
  final String? tests;
  final String? followUp;
}

const aiDrafts = <String, AiDraft>{
  'c2': AiDraft(
    subjective:
        'Heart races at night for 2 weeks, a few minutes at a time. '
        'No fainting, no chest pain. Drinks 3 or more coffees a day.',
    objective:
        'Audio call. Speaking comfortably, no breathlessness heard. '
        'Home pulse 96.',
    suggestedCodes: ['R00.2', 'R00.0'],
    tests: '24-hour heart monitor, thyroid test',
    followUp: '2 weeks · audio',
  ),
  'c3': AiDraft(
    subjective:
        'Chest tightness on stairs for 3 days, settles with rest within a '
        'few minutes. No pain at rest, no breathlessness, no palpitations. '
        'Non-smoker. On the oral contraceptive pill. Allergic to penicillin.',
    objective:
        'Seen on video. Alert, talking in full sentences, no distress. '
        'No ankle swelling shown on camera.',
    suggestedCodes: ['R07.89', 'I20.9', 'R03.0'],
    tests: 'ECG, lipid panel, full blood count',
    followUp: '1 week · video',
  ),
};
