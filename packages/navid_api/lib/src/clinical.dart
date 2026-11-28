// Doctor-side clinical JSON: notes, prescribing, lab orders, escalation.

List<String> _strings(Object? v) => [
  for (final s in (v as List? ?? const [])) s as String,
];

DateTime? _when(Object? v) => v == null ? null : DateTime.parse(v as String);

/// GET/PUT /v1/d/consults/{id}/note: the SOAP note for one consult.
class ConsultNote {
  const ConsultNote({
    required this.consultId,
    this.subjective = '',
    this.objective = '',
    this.assessment = '',
    this.plan = '',
    this.icd10 = const [],
    this.advice = const [],
    this.followUp,
    this.warningSigns,
    this.aiUsed = false,
    this.signed = false,
    this.signedAt,
    this.updatedAt,
  });

  factory ConsultNote.fromJson(Map<String, dynamic> j) => ConsultNote(
    consultId: j['consult_id'] as String? ?? '',
    subjective: j['subjective'] as String? ?? '',
    objective: j['objective'] as String? ?? '',
    assessment: j['assessment'] as String? ?? '',
    plan: j['plan'] as String? ?? '',
    icd10: _strings(j['icd10_codes']),
    advice: _strings(j['advice']),
    followUp: j['follow_up'] as String?,
    warningSigns: j['warning_signs'] as String?,
    aiUsed: j['ai_used'] == true,
    signed: j['signed'] == true,
    signedAt: _when(j['signed_at']),
    updatedAt: _when(j['updated_at']),
  );

  final String consultId;
  final String subjective;
  final String objective;
  final String assessment;
  final String plan;
  final List<String> icd10;
  final List<String> advice;
  final String? followUp;
  final String? warningSigns;
  final bool aiUsed;
  final bool signed;
  final DateTime? signedAt;

  /// Null until something has been saved.
  final DateTime? updatedAt;

  Map<String, dynamic> toJson() => {
    'subjective': subjective,
    'objective': objective,
    'assessment': assessment,
    'plan': plan,
    'icd10_codes': icd10,
    'advice': advice,
    'follow_up': followUp ?? '',
    'warning_signs': warningSigns ?? '',
    'ai_used': aiUsed,
  };
}

/// A medicine from the catalogue.
class ApiDrug {
  const ApiDrug({
    required this.id,
    required this.name,
    required this.kind,
    required this.dosesMg,
    required this.maxDailyMg,
    this.howToTake,
    this.controlled = false,
  });

  factory ApiDrug.fromJson(Map<String, dynamic> j) => ApiDrug(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    kind: j['kind'] as String? ?? '',
    dosesMg: [
      for (final d in (j['doses_mg'] as List? ?? const [])) (d as num).toInt(),
    ],
    maxDailyMg: (j['max_daily_mg'] as num?)?.toInt() ?? 0,
    howToTake: j['how_to_take'] as String?,
    controlled: j['controlled'] == true,
  );

  final String id;
  final String name;

  /// tablet, capsule, ...
  final String kind;
  final List<int> dosesMg;
  final int maxDailyMg;
  final String? howToTake;
  final bool controlled;
}

/// One medicine as the doctor enters it (sent to check and sign).
class RxOrder {
  const RxOrder({
    required this.drugId,
    required this.doseMg,
    required this.timesPerDay,
    required this.durationDays,
    required this.quantity,
    this.instructions = '',
    this.overrideReason = '',
  });

  final String drugId;
  final int doseMg;
  final int timesPerDay;
  final int durationDays;

  /// What the pharmacy hands over, e.g. "21 capsules".
  final String quantity;
  final String instructions;

  /// Needed to go past a warning.
  final String overrideReason;

  Map<String, dynamic> toJson() => {
    'drug_id': drugId,
    'dose_mg': doseMg,
    'times_per_day': timesPerDay,
    'duration_days': durationDays,
    'quantity': quantity,
    'instructions': instructions,
    'override_reason': overrideReason,
  };
}

class RxIssue {
  const RxIssue({
    required this.kind,
    required this.severity,
    required this.message,
    this.withDrug,
  });

  factory RxIssue.fromJson(Map<String, dynamic> j) => RxIssue(
    kind: j['kind'] as String? ?? '',
    severity: j['severity'] as String? ?? '',
    message: j['message'] as String? ?? '',
    withDrug: j['with'] as String?,
  );

  /// allergy, interaction, duplicate, max_dose, strength, child,
  /// controlled, unlisted, current.
  final String kind;

  /// stop, warn, or info.
  final String severity;
  final String message;
  final String? withDrug;
}

/// POST /v1/d/consults/{id}/rx/check: the safety checks for each medicine.
class RxCheckResult {
  const RxCheckResult({
    required this.issues,
    required this.blocked,
    required this.needsReason,
    required this.canSign,
  });

  factory RxCheckResult.fromJson(Map<String, dynamic> j) => RxCheckResult(
    issues: [
      for (final it in (j['items'] as List? ?? const []))
        for (final i in ((it as Map)['issues'] as List? ?? const []))
          RxIssue.fromJson(i as Map<String, dynamic>),
    ],
    blocked: j['blocked'] == true,
    needsReason: j['needs_reason'] == true,
    canSign: j['can_sign'] == true,
  );

  final List<RxIssue> issues;
  final bool blocked;
  final bool needsReason;
  final bool canSign;
}

/// A test that can be ordered.
class ApiLabTest {
  const ApiLabTest({
    required this.id,
    required this.name,
    required this.sample,
    required this.priceKobo,
    required this.turnaround,
    this.fasting = false,
  });

  factory ApiLabTest.fromJson(Map<String, dynamic> j) => ApiLabTest(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    sample: j['sample'] as String? ?? '',
    priceKobo: (j['price_kobo'] as num?)?.toInt() ?? 0,
    turnaround: j['turnaround'] as String? ?? '',
    fasting: j['fasting'] == true,
  );

  final String id;
  final String name;

  /// blood, urine, heart, ...
  final String sample;
  final int priceKobo;
  final String turnaround;
  final bool fasting;
}

/// A partner lab taking Navid orders.
class ApiLab {
  const ApiLab({
    required this.id,
    required this.name,
    required this.area,
    this.address,
  });

  factory ApiLab.fromJson(Map<String, dynamic> j) => ApiLab(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    area: j['area'] as String? ?? '',
    address: j['address'] as String?,
  );

  final String id;
  final String name;
  final String area;
  final String? address;
}

/// A hospital or clinic a patient can be sent to.
class ApiFacility {
  const ApiFacility({
    required this.id,
    required this.name,
    this.detail,
    this.area,
  });

  factory ApiFacility.fromJson(Map<String, dynamic> j) => ApiFacility(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    detail: j['detail'] as String?,
    area: j['area'] as String?,
  );

  final String id;
  final String name;
  final String? detail;
  final String? area;
}
