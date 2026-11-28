/// Demo support tickets for the admin Support & refunds screen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import 'overview_data.dart';

enum TicketKind {
  refund('Refund'),
  complaint('Complaint'),
  tech('Tech');

  const TicketKind(this.label);
  final String label;

  (Color, Color) get colors => switch (this) {
    TicketKind.refund => (NavidColors.warnSoft, NavidColors.warn),
    TicketKind.complaint => (NavidColors.dangerSoft, NavidColors.danger),
    TicketKind.tech => (NavidColors.line, NavidColors.muted),
  };
}

enum SupportFilter {
  all('All'),
  refunds('Refunds'),
  complaints('Complaints');

  const SupportFilter(this.label);
  final String label;

  bool keeps(Ticket t) => switch (this) {
    SupportFilter.all => true,
    SupportFilter.refunds => t.kind == TicketKind.refund,
    SupportFilter.complaints => t.kind == TicketKind.complaint,
  };
}

class Ticket {
  const Ticket({
    required this.id,
    required this.number,
    required this.kind,
    required this.who,
    required this.age,
    required this.subject,
    required this.contact,
    required this.facts,
    required this.message,
    this.price,
    this.clinical = false,
    this.urgent = false,
  });

  final String id;
  final int number;
  final TicketKind kind;
  final String who;
  final String age;
  final String subject;

  /// Masked phone or MDCN number. Never full contact details.
  final String contact;
  final List<(String, String)> facts;
  final String message;

  /// What one consult cost, in naira, for refunds.
  final int? price;

  /// About medical care: support can't judge it.
  final bool clinical;
  final bool urgent;

  String get ref => '${kind.label.toUpperCase()} · #$number';
}

/// Refunds above this need a second admin.
const secondAdminOver = 20000;

enum RefundChoice {
  full,
  half,
  credit;

  int amount(int price) => switch (this) {
    RefundChoice.full => price,
    RefundChoice.half => price ~/ 2,
    RefundChoice.credit => 0,
  };

  String label(int price) => switch (this) {
    RefundChoice.full => 'Full · ₦${withCommas(price)}',
    RefundChoice.half => 'Half · ₦${withCommas(price ~/ 2)}',
    RefundChoice.credit => 'Free new consult instead',
  };
}

const demoTickets = [
  Ticket(
    id: 't1',
    number: 4400,
    kind: TicketKind.refund,
    who: 'Amara Okafor',
    age: '35 min',
    subject: 'Call dropped after 3 minutes',
    contact: 'Patient · +234 803 ••• 4471',
    price: 8000,
    facts: [
      ('Paid', '₦8,000 · card'),
      ('Consult', '25 Nov · video'),
      ('Call length', '3 min 10 s'),
      ('Cause', 'Network (patient)'),
    ],
    message:
        'The call cut off and I could not get back in. The doctor did not '
        'finish. Can I get my money back or a new time?',
  ),
  Ticket(
    id: 't2',
    number: 4401,
    kind: TicketKind.complaint,
    who: 'Ibrahim Musa',
    age: '2 h',
    subject: 'Doctor did not explain my new medicine',
    contact: 'Patient · +234 806 ••• 1180',
    clinical: true,
    urgent: true,
    facts: [
      ('Consult', '24 Nov · audio'),
      ('Doctor', 'Dr. Kemi Adeyemi'),
      ('Rating', '2 of 5'),
    ],
    message:
        'I was given a new tablet but nobody told me how long to take it. '
        'I feel dizzy since yesterday.',
  ),
  Ticket(
    id: 't3',
    number: 4402,
    kind: TicketKind.refund,
    who: 'Halima Bako',
    age: '5 h',
    subject: 'Charged twice for one booking',
    contact: 'Patient · +234 809 ••• 2290',
    price: 12000,
    facts: [
      ('Paid', '₦12,000 × 2 · transfer'),
      ('Consult', '24 Nov · video'),
      ('Status', 'Completed'),
    ],
    message: 'My bank shows two payments for the same consult.',
  ),
  Ticket(
    id: 't4',
    number: 4403,
    kind: TicketKind.refund,
    who: 'Chidi Nnamdi',
    age: '8 h',
    subject: 'Specialist never joined the call',
    contact: 'Patient · +234 802 ••• 7731',
    price: 25000,
    facts: [
      ('Paid', '₦25,000 · card'),
      ('Consult', '24 Nov · video'),
      ('Doctor joined', 'No'),
      ('Cause', 'Doctor no-show'),
    ],
    message:
        'I waited 30 minutes and the cardiologist never came on. I want my '
        'money back.',
  ),
  Ticket(
    id: 't5',
    number: 4404,
    kind: TicketKind.tech,
    who: 'Dr. Tunde Bello',
    age: 'Yesterday',
    subject: 'Cannot upload lab PDF on tablet',
    contact: 'Doctor · MDCN 40218',
    facts: [('Device', 'Android tablet'), ('App', '1.4.2')],
    message: 'The upload spins and never finishes on the clinic Wi-Fi.',
  ),
];

enum TicketStatus {
  open('Open'),
  replied('Replied'),
  waiting('Second admin'),
  done('Done');

  const TicketStatus(this.label);
  final String label;
}

/// What happened to a ticket, shown under it.
class TicketOutcome {
  const TicketOutcome(this.status, this.text);
  final TicketStatus status;
  final String text;
}

/// Words that suggest asking for card or bank details. Support never does.
final _sensitive = RegExp(
  r'\b(card number|card details|cvv|pin|otp|one[- ]time code|bank details|'
  r'account number|bvn|password)\b',
  caseSensitive: false,
);

/// Whether a reply asks for payment details.
bool asksForPaymentDetails(String text) => _sensitive.hasMatch(text);
