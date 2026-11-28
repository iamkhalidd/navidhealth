/// Demo data for escalating care out of a video consult.
library;

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'demo_data.dart';

enum Urgency {
  now(
    'Emergency now',
    'Patient calls 112. You stay on the line.',
    Symbols.emergency_rounded,
  ),
  sameDay(
    'Same-day, in person',
    'Patient goes to a hospital or clinic today',
    Symbols.local_hospital_rounded,
  ),
  referral(
    'Specialist referral',
    'Appointment within 7 days',
    Symbols.medical_services_rounded,
  );

  const Urgency(this.label, this.detail, this.icon);
  final String label;
  final String detail;
  final IconData icon;
}

const escalateReasons = [
  'Abnormal vitals',
  'Chest pain',
  'Needs physical exam',
  'Needs tests or imaging',
  'Getting worse',
];

class Facility {
  const Facility(this.id, this.name, this.detail);
  final String id;
  final String name;
  final String detail;
}

const facilities = [
  Facility(
    'f1',
    'Westbridge General Hospital · Emergency',
    '2.4 km · accepts Navid referrals',
  ),
  Facility('f2', 'Greenfield Heart Clinic', '3.8 km · open until 9 PM'),
];

Facility facilityById(String id) => facilities.firstWhere((f) => f.id == id);

/// Next of kin on file, who can get an SMS.
const emergencyContacts = {
  'amara': 'Chidi Okafor (husband)',
  'chinedu': 'Ada Eze (wife)',
  'halima': 'Fatima Sule (sister)',
  'bola': 'Tolu Adebayo (son)',
  'musa': 'Aisha Ibrahim (wife)',
};

/// A sent escalation. Saved to the consult record.
class Escalation {
  const Escalation({
    required this.urgency,
    required this.reasons,
    required this.note,
    required this.facility,
    required this.sendSummary,
    required this.alertContact,
    required this.stayOnCall,
  });

  final Urgency urgency;
  final List<String> reasons;
  final String note;
  final Facility facility;
  final bool sendSummary;
  final bool alertContact;
  final bool stayOnCall;

  /// The SMS the patient gets.
  String smsFor(String firstName) => switch (urgency) {
    Urgency.now =>
      '$firstName, call 112 now. $doctorName is staying with you. '
          'Nearest emergency unit: ${facility.name}.',
    Urgency.sameDay =>
      '$firstName, please go to ${facility.name} today. '
          'They have your consult summary.',
    Urgency.referral =>
      '$firstName, ${facility.name} will call you to book within 7 days.',
  };
}
