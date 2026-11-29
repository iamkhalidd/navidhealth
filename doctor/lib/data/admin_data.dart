/// Demo data for the admin doctor-approvals queue.
library;

import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

const adminName = 'Funke Adebayo';
const adminRole = 'Operations lead';

/// What Navid checks before a doctor can see patients.
const adminChecks = [
  'Name and number match the MDCN register',
  'Annual practising licence is in date',
  'ID photo matches the selfie video',
  'Medical indemnity cover uploaded',
  'No sanctions on the MDCN list',
];

class Applicant {
  const Applicant({
    required this.id,
    required this.name,
    required this.specialty,
    required this.waiting,
    required this.meta,
    this.fails = const {},
    this.live = false,
    this.askedMore = false,
    this.lastReason,
    this.approvals = 0,
    this.needs = 1,
    this.youApproved = false,
  });

  final String id;
  final String name;
  final String specialty;

  /// How long the application has waited, e.g. "2 days".
  final String waiting;

  /// "MDCN 48791 · Lagos · 9 years practising"
  final String meta;

  /// Indexes into [adminChecks] that did not pass.
  final Set<int> fails;

  bool get blocked => fails.isNotEmpty;

  /// From the server: checks are marked by the admin, not precomputed.
  final bool live;

  /// Live: an admin asked for a document and it hasn't come back yet.
  final bool askedMore;
  final String? lastReason;

  /// Live: approvals so far in this round, and how many are needed.
  final int approvals;
  final int needs;
  final bool youApproved;

  String get initials {
    final parts = name.replaceFirst('Dr. ', '').split(' ');
    return parts.take(2).map((w) => w.isEmpty ? '' : w[0]).join();
  }

  String failResult(int check) => check == 1 ? 'Expired Mar 2026' : 'Missing';
}

const demoApplicants = [
  Applicant(
    id: 'a1',
    name: 'Dr. Chiamaka Eze',
    specialty: 'Paediatrics',
    waiting: '2 days',
    meta: 'MDCN 48791 · Lagos · 9 years practising',
  ),
  Applicant(
    id: 'a2',
    name: 'Dr. Yusuf Abdullahi',
    specialty: 'General practice',
    waiting: '1 day',
    meta: 'MDCN 51077 · Kano · 4 years practising',
    fails: {3},
  ),
  Applicant(
    id: 'a3',
    name: 'Dr. Ola Ogunleye',
    specialty: 'Dermatology',
    waiting: '1 day',
    meta: 'MDCN 39920 · Ibadan · 12 years practising',
  ),
  Applicant(
    id: 'a4',
    name: 'Dr. Ngozi Ibe',
    specialty: 'Obstetrics',
    waiting: '6 h',
    meta: 'MDCN 45102 · Enugu · 7 years practising',
    fails: {1},
  ),
  Applicant(
    id: 'a5',
    name: 'Dr. Sani Musa',
    specialty: 'Psychiatry',
    waiting: '3 h',
    meta: 'MDCN 50311 · Abuja · 5 years practising',
  ),
];

enum Decision {
  approved('Approved'),
  askedMore('Asked for more'),
  rejected('Rejected');

  const Decision(this.label);
  final String label;

  (Color, Color) get colors => switch (this) {
    Decision.approved => (NavidColors.mint, NavidColors.greenDark),
    Decision.askedMore => (NavidColors.warnSoft, NavidColors.warn),
    Decision.rejected => (NavidColors.dangerSoft, NavidColors.danger),
  };
}

const rejectReasons = [
  'Not on the MDCN register',
  'Documents don’t match each other',
  'Sanction on the MDCN list',
  'We don’t offer this specialty yet',
];

const askReasons = [
  'Practising licence that is in date',
  'Medical indemnity cover',
  'Clearer ID photo',
  'New selfie video',
];

/// The document to ask for first, from the check that failed.
String suggestedAsk(Applicant a) {
  if (a.fails.contains(1)) return askReasons[0];
  if (a.fails.contains(3)) return askReasons[1];
  if (a.fails.contains(2)) return askReasons[3];
  return askReasons[0];
}

class AdminDecision {
  const AdminDecision(this.decision, this.reason, [this.message]);
  final Decision decision;
  final String? reason;

  /// Live: the server's own words for what happened.
  final String? message;

  String get text =>
      message ??
      switch (decision) {
        Decision.approved =>
          'Approved. The doctor gets an SMS and can sign in. Logged as '
              '$adminName.',
        Decision.askedMore =>
          'Asked for: $reason. The application waits until a new file arrives.',
        Decision.rejected =>
          'Rejected: $reason. The doctor can apply again in 30 days.',
      };
}
