/// Demo data, used when the app runs without the API (tests, NAVID_API unset).
library;

enum ConsultMode { video, audio, chat }

extension ConsultModeLabel on ConsultMode {
  String get label => switch (this) {
    ConsultMode.video => 'Video',
    ConsultMode.audio => 'Audio',
    ConsultMode.chat => 'Chat',
  };
}

class Doctor {
  const Doctor({
    required this.id,
    required this.name,
    required this.role,
    required this.specialty,
    required this.years,
    required this.rating,
    required this.reviews,
    required this.availableNow,
    required this.credentials,
    required this.languages,
    required this.modes,
    this.nextSlot,
    this.fees = const {},
  });

  final String id;
  final String name;

  /// What the patient sees, e.g. "Cardiologist" or "GP".
  final String role;

  /// The filter key, e.g. "Cardiology" or "General".
  final String specialty;
  final int years;
  final double rating;
  final int reviews;
  final bool availableNow;
  final String credentials;
  final List<String> languages;
  final List<ConsultMode> modes;
  final String? nextSlot;

  /// Consult fee in naira per mode, from the API. Empty for demo doctors.
  final Map<ConsultMode, int> fees;

  String get initials {
    final parts = name.replaceFirst('Dr. ', '').split(' ');
    return parts.map((p) => p[0]).take(2).join();
  }
}

const patientName = 'Amara Okafor';
const patientFirstName = 'Amara';

const specialties = ['General', 'Cardiology', 'Dermatology', 'Pediatrics'];

const demoDoctors = <Doctor>[
  Doctor(
    id: 'bello',
    name: 'Dr. Tunde Bello',
    role: 'Cardiologist',
    specialty: 'Cardiology',
    years: 12,
    rating: 4.9,
    reviews: 320,
    availableNow: true,
    credentials: 'MBBS, FWACP',
    languages: ['EN', 'YO'],
    modes: ConsultMode.values,
  ),
  Doctor(
    id: 'adeyemi',
    name: 'Dr. Kemi Adeyemi',
    role: 'GP',
    specialty: 'General',
    years: 8,
    rating: 4.8,
    reviews: 512,
    availableNow: true,
    credentials: 'MBBS',
    languages: ['EN', 'YO'],
    modes: ConsultMode.values,
  ),
  Doctor(
    id: 'lin',
    name: 'Dr. Sarah Lin',
    role: 'Cardiologist',
    specialty: 'Cardiology',
    years: 15,
    rating: 4.9,
    reviews: 210,
    availableNow: false,
    nextSlot: 'Tomorrow, 9:00 AM',
    credentials: 'MBBS, FMCP',
    languages: ['EN'],
    modes: [ConsultMode.video, ConsultMode.audio],
  ),
  Doctor(
    id: 'eze',
    name: 'Dr. Chidi Eze',
    role: 'Dermatologist',
    specialty: 'Dermatology',
    years: 10,
    rating: 4.7,
    reviews: 188,
    availableNow: true,
    credentials: 'MBBS, FMCP',
    languages: ['EN', 'IG'],
    modes: [ConsultMode.video, ConsultMode.chat],
  ),
  Doctor(
    id: 'yusuf',
    name: 'Dr. Halima Yusuf',
    role: 'Pediatrician',
    specialty: 'Pediatrics',
    years: 9,
    rating: 4.8,
    reviews: 276,
    availableNow: false,
    nextSlot: 'Today, 4:30 PM',
    credentials: 'MBBS, FWACP',
    languages: ['EN', 'HA'],
    modes: ConsultMode.values,
  ),
];

Doctor? doctorById(String id) {
  for (final d in demoDoctors) {
    if (d.id == id) return d;
  }
  return null;
}

/// Symptom words that point to a specialty, used by search.
const symptomHints = <String, String>{
  'chest': 'Cardiology',
  'heart': 'Cardiology',
  'palpitation': 'Cardiology',
  'skin': 'Dermatology',
  'rash': 'Dermatology',
  'acne': 'Dermatology',
  'child': 'Pediatrics',
  'baby': 'Pediatrics',
  'fever': 'General',
  'cough': 'General',
  'headache': 'General',
};

class BookDay {
  const BookDay(
    this.label,
    this.date,
    this.taken, {
    this.month = 'Nov',
    this.monthName = 'November',
    this.times,
    this.starts = const {},
  });
  final String label;
  final int date;
  final String month;
  final String monthName;

  /// Slots already booked by someone else on this day.
  final Set<String> taken;

  /// Live: the free times this day. Null means [timeSlots].
  final List<String>? times;

  /// Live: when each time starts, for booking.
  final Map<String, DateTime> starts;

  String get display => label == 'Today' ? 'Today' : '$label $date $month';
}

/// November 2026, West Africa Time. No consults on Sunday.
const bookDays = <BookDay>[
  BookDay('Today', 25, {'10:00 AM', '1:00 PM'}),
  BookDay('Thu', 26, {'9:00 AM', '2:30 PM'}),
  BookDay('Fri', 27, {'11:30 AM'}),
  BookDay('Sat', 28, {'3:00 PM', '4:30 PM'}),
  BookDay('Mon', 30, <String>{}),
];

const timeSlots = [
  '9:00 AM',
  '9:30 AM',
  '10:00 AM',
  '11:30 AM',
  '1:00 PM',
  '2:30 PM',
  '3:00 PM',
  '4:30 PM',
];

/// Consult fee in naira. Specialists cost more than GPs; chat costs less.
int consultFee(Doctor doctor, ConsultMode mode) {
  if (doctor.fees[mode] case final fee?) return fee;
  final base = doctor.specialty == 'General' ? 8000 : 15000;
  return switch (mode) {
    ConsultMode.video => base,
    ConsultMode.audio => (base * 0.9).round(),
    ConsultMode.chat => (base * 0.6).round(),
  };
}

/// Flat platform fee added to card and transfer payments.
const serviceFee = 500;

/// What the patient pays when their HMO plan covers the consult.
const hmoCopay = 1000;

/// Demo payment details. Not real accounts.
const demoCardLast4 = '4242';
const demoHmoMemberId = 'NV-20931';
const demoTransferBank = 'Demo Bank';
const demoTransferAccount = '0123456789';
const demoTransferName = 'Navid Health (demo)';

/// Formats whole naira with thousands separators, e.g. ₦15,500.
String naira(int amount) {
  final digits = amount.toString();
  final out = StringBuffer('₦');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

class Prescription {
  const Prescription(this.name, this.dose, this.duration);
  final String name;
  final String dose;
  final String duration;
}

/// What the doctor writes up after a consult. Demo text, not medical advice.
class VisitNotes {
  const VisitNotes({
    required this.assessment,
    required this.advice,
    required this.prescriptions,
    required this.tests,
    required this.followUp,
    required this.warning,
  });

  final String assessment;
  final List<String> advice;
  final List<Prescription> prescriptions;
  final List<String> tests;
  final String followUp;
  final String warning;
}

const visitNotes = <String, VisitNotes>{
  'Cardiology': VisitNotes(
    assessment:
        'Chest tightness when climbing stairs for 3 days. No pain at rest '
        'and no shortness of breath. Could be reflux, but a heart cause '
        'needs to be ruled out first.',
    advice: [
      'Avoid heavy exercise until your results are back.',
      'Note when the tightness starts and how long it lasts.',
    ],
    prescriptions: [
      Prescription(
        'Omeprazole 20 mg',
        'Once a day before breakfast',
        '14 days',
      ),
    ],
    tests: ['ECG', 'Full blood count', 'Lipid profile'],
    followUp: 'Review your results in 1 week',
    warning:
        'Call 112 or go to the nearest emergency unit if the pain spreads '
        'to your arm or jaw, you feel faint, or you are short of breath.',
  ),
  'General': VisitNotes(
    assessment:
        'Fever and cough for 2 days. Most likely a viral infection. A '
        'malaria test will rule out malaria.',
    advice: ['Rest and drink plenty of water.', 'Eat light meals.'],
    prescriptions: [
      Prescription(
        'Paracetamol 500 mg',
        '2 tablets up to 4 times a day',
        '3 days',
      ),
    ],
    tests: ['Malaria rapid test'],
    followUp: 'Check in after 3 days if you are not better',
    warning:
        'Get urgent care if you have trouble breathing or the fever lasts '
        'more than 3 days.',
  ),
  'Dermatology': VisitNotes(
    assessment:
        'Itchy rash on both forearms. Looks like contact dermatitis from '
        'something that touched the skin.',
    advice: [
      'Stop using any new soap or cream.',
      'Keep the area clean and dry.',
    ],
    prescriptions: [
      Prescription(
        'Hydrocortisone 1% cream',
        'Thin layer twice a day',
        '7 days',
      ),
      Prescription('Cetirizine 10 mg', 'One tablet at night', '7 days'),
    ],
    tests: [],
    followUp: 'Follow up in 2 weeks with a photo of the rash',
    warning:
        'Call 112 if your face or lips swell or you have trouble breathing.',
  ),
  'Pediatrics': VisitNotes(
    assessment:
        'Mild fever and runny nose. Most likely a common cold. Your child '
        'is feeding and playing normally.',
    advice: [
      'Give plenty of fluids.',
      'Keep your child home until the fever settles.',
    ],
    prescriptions: [
      Prescription(
        'Paracetamol syrup 120 mg/5 ml',
        'Dose by weight, up to 4 times a day',
        '3 days',
      ),
    ],
    tests: [],
    followUp: 'Check in if the fever lasts more than 3 days',
    warning:
        'Get urgent care if your child has a fit, is unusually drowsy or '
        'stops feeding.',
  ),
};

/// Shown on the profile, receipts and the emergency card.
const patientId = 'NV-20481';
const patientAgeSex = '46 · Female';
const patientPhone = '+234 803 412 7781';
const patientPhoneMasked = '+234 ••• 4821';
const emergencyContact = 'Chidi';

/// HMOs for the demo. Made-up names, not real companies.
const demoHmos = <(String, String)>[
  ('harbor', 'Harbor Health HMO'),
  ('greenleaf', 'Greenleaf HMO'),
  ('unity', 'Unity Care HMO'),
  ('other', 'Another HMO'),
];

/// Share of the consult fee the demo HMO plan pays.
const hmoCoverShare = 0.8;

class UssdBank {
  const UssdBank(this.name, this.prefix);
  final String name;

  /// Bank short code, e.g. "*737". Null for "Other bank".
  final String? prefix;

  String codeFor(int amount) =>
      prefix == null ? '*Bank code*000*$amount#' : '$prefix*000*$amount#';
}

const ussdBanks = <UssdBank>[
  UssdBank('GTBank', '*737'),
  UssdBank('Access', '*901'),
  UssdBank('Zenith', '*966'),
  UssdBank('First Bank', '*894'),
  UssdBank('UBA', '*919'),
  UssdBank('Other bank', null),
];

/// VAT on the service charge, as shown on receipts.
const vatRate = 0.075;
