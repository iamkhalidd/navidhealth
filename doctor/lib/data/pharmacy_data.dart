/// What a partner pharmacy sees when it checks a prescription code.
/// It shows only this prescription, never the patient's history.
library;

import 'demo_data.dart';

enum RxCodeStatus { valid, used, expired }

class RxRecord {
  const RxRecord({
    required this.code,
    required this.medicine,
    required this.quantity,
    required this.patient,
    required this.prescriber,
    required this.signed,
    required this.validUntil,
    this.status = RxCodeStatus.valid,
    this.usedOn,
  });

  final String code;
  final String medicine;
  final String quantity;

  /// First name, last initial, age and sex, e.g. "Amara O. · 34 F".
  final String patient;
  final String prescriber;
  final String signed;
  final String validUntil;
  final RxCodeStatus status;

  /// Where and when it was dispensed, for used codes.
  final String? usedOn;

  RxRecord copyWith({RxCodeStatus? status, String? usedOn}) => RxRecord(
    code: code,
    medicine: medicine,
    quantity: quantity,
    patient: patient,
    prescriber: prescriber,
    signed: signed,
    validUntil: validUntil,
    status: status ?? this.status,
    usedOn: usedOn ?? this.usedOn,
  );
}

/// "Amara O. · 34 F": enough to match an ID, nothing more.
String pharmacyName(Patient p) {
  final parts = p.name.split(' ');
  final last = parts.length > 1 ? ' ${parts.last[0]}.' : '';
  return '${parts.first}$last · ${p.age} ${p.sex}';
}

const prescriber = '$doctorName · MDCN/R/48213';

/// Codes from before this demo session.
const demoRxCodes = [
  RxRecord(
    code: 'RX-7K2-94Q',
    medicine: 'Amlodipine 10 mg tablets',
    quantity: '30 · one each morning',
    patient: 'Amara O. · 34 F',
    prescriber: prescriber,
    signed: '25 Nov 2026, 2:52 PM',
    validUntil: '25 Dec',
  ),
  RxRecord(
    code: 'RX-3PL-11B',
    medicine: 'Lisinopril 10 mg tablets',
    quantity: '30 · one each morning',
    patient: 'Chinedu E. · 54 M',
    prescriber: prescriber,
    signed: '12 Nov 2026, 10:05 AM',
    validUntil: '12 Dec',
    status: RxCodeStatus.used,
    usedOn: '20 Nov at another pharmacy',
  ),
  RxRecord(
    code: 'RX-9TT-52M',
    medicine: 'Metformin 500 mg tablets',
    quantity: '60 · one twice a day',
    patient: 'Bola A. · 62 F',
    prescriber: prescriber,
    signed: '2 Sep 2026, 11:40 AM',
    validUntil: '2 Oct',
    status: RxCodeStatus.expired,
  ),
];

/// Upper-cases and adds the dashes: "rx7k294q" becomes "RX-7K2-94Q".
String normaliseRxCode(String input) {
  var s = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (s.startsWith('RX')) s = s.substring(2);
  if (s.length != 6) return input.trim().toUpperCase();
  return 'RX-${s.substring(0, 3)}-${s.substring(3)}';
}
