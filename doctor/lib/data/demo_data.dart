/// Demo data for the doctor app, used when it runs without the API (tests,
/// NAVID_API unset). Everything here is made up.
library;

const doctorName = 'Dr. Tunde Bello';
const doctorRole = 'Cardiologist';
const todayLabel = 'Wed 25 Nov';

enum ConsultMode {
  video('Video'),
  audio('Audio'),
  chat('Chat');

  const ConsultMode(this.label);
  final String label;
}

enum ConsultStatus {
  /// Finished and the note is signed.
  done,

  /// Finished, but the note still needs the doctor's signature.
  noteToSign,

  /// The patient has joined the waiting room.
  waiting,

  /// Booked for later today.
  upcoming,

  /// The patient never joined (live only).
  noShow,
}

class Patient {
  const Patient({
    required this.id,
    required this.name,
    required this.age,
    required this.sex,
    this.allergies = const [],
    this.conditions = const [],
  });

  final String id;
  final String name;
  final int age;
  final String sex;
  final List<String> allergies;
  final List<String> conditions;

  String get initials =>
      name.split(' ').take(2).map((w) => w.isEmpty ? '' : w[0]).join();

  String get firstName => name.split(' ').first;

  /// "34 · Female", or empty when the age isn't known yet (live lists).
  String get ageSex =>
      age <= 0 ? '' : '$age · ${sex == 'F' ? 'Female' : 'Male'}';

  /// "34 F", or empty when not known.
  String get ageShort =>
      [if (age > 0) '$age', if (sex.isNotEmpty) sex].join(' ');

  /// "Amara Obi · 34 F", or just the name.
  String get nameAge => ageShort.isEmpty ? name : '$name · $ageShort';
}

class Consult {
  const Consult({
    required this.id,
    required this.patient,
    required this.time,
    required this.mode,
    required this.reason,
    required this.status,
    this.flag,
  });

  final String id;
  final Patient patient;
  final String time;
  final ConsultMode mode;
  final String reason;
  final ConsultStatus status;

  /// Something from the patient's safety check the doctor should see first.
  final String? flag;

  Consult withStatus(ConsultStatus s) => Consult(
    id: id,
    patient: patient,
    time: time,
    mode: mode,
    reason: reason,
    status: s,
    flag: flag,
  );
}

const patients = [
  Patient(
    id: 'amara',
    name: 'Amara Okafor',
    age: 34,
    sex: 'F',
    allergies: ['Penicillin'],
  ),
  Patient(
    id: 'chinedu',
    name: 'Chinedu Eze',
    age: 54,
    sex: 'M',
    conditions: ['High blood pressure'],
  ),
  Patient(id: 'halima', name: 'Halima Sule', age: 31, sex: 'F'),
  Patient(
    id: 'bola',
    name: 'Bola Adebayo',
    age: 62,
    sex: 'F',
    allergies: ['Sulfa drugs'],
    conditions: ['Type 2 diabetes', 'High blood pressure'],
  ),
  Patient(id: 'musa', name: 'Musa Ibrahim', age: 45, sex: 'M'),
];

Patient patientById(String id) => patients.firstWhere((p) => p.id == id);

/// Today's list, in time order.
final demoConsults = [
  Consult(
    id: 'c1',
    patient: patientById('chinedu'),
    time: '9:00 AM',
    mode: ConsultMode.video,
    reason: 'Blood pressure follow-up',
    status: ConsultStatus.done,
  ),
  Consult(
    id: 'c2',
    patient: patientById('halima'),
    time: '11:30 AM',
    mode: ConsultMode.audio,
    reason: 'Racing heart at night',
    status: ConsultStatus.noteToSign,
  ),
  Consult(
    id: 'c3',
    patient: patientById('amara'),
    time: '2:30 PM',
    mode: ConsultMode.video,
    reason: 'Chest feels tight when climbing stairs, 3 days',
    status: ConsultStatus.waiting,
    flag: 'Chest tightness on effort. No pain at rest.',
  ),
  Consult(
    id: 'c4',
    patient: patientById('bola'),
    time: '3:00 PM',
    mode: ConsultMode.audio,
    reason: 'Swollen ankles for a week',
    status: ConsultStatus.upcoming,
  ),
  Consult(
    id: 'c5',
    patient: patientById('musa'),
    time: '4:30 PM',
    mode: ConsultMode.chat,
    reason: 'Review ECG results',
    status: ConsultStatus.upcoming,
  ),
];

/// How a patient-reported reading compares with the normal range. Live
/// readings only say whether they need a look ([check]).
enum VitalLevel { normal, high, low, check }

class Vital {
  const Vital(
    this.label,
    this.value,
    this.unit, {
    this.level = VitalLevel.normal,
  });
  final String label;
  final String value;
  final String unit;
  final VitalLevel level;
}

class Medicine {
  const Medicine(this.name, this.how);
  final String name;
  final String how;
}

class PastVisit {
  const PastVisit(this.date, this.doctor, this.summary);
  final String date;
  final String doctor;
  final String summary;
}

/// What the doctor sees on the patient chart.
class Chart {
  const Chart({
    required this.navidId,
    this.bloodGroup,
    this.answers = const [],
    this.vitals = const [],
    this.vitalsWhen,
    this.medicines = const [],
    this.visits = const [],
    this.visitCount,
    this.medicinesShared = true,
  });

  final String navidId;
  final String? bloodGroup;

  /// Answers from the safety check the patient filled in before booking.
  final List<String> answers;
  final List<Vital> vitals;
  final String? vitalsWhen;
  final List<Medicine> medicines;
  final List<PastVisit> visits;

  /// Live: how many past consults the patient has had, without details.
  final int? visitCount;

  /// Live: the medicines list isn't shared with doctors yet.
  final bool medicinesShared;
}

const charts = <String, Chart>{
  'amara': Chart(
    navidId: 'NV-20481',
    bloodGroup: 'O+',
    answers: ['No shortness of breath', 'No pain at rest', 'Non-smoker'],
    vitalsWhen: 'Today, 2:10 PM',
    vitals: [
      Vital('BP', '128/84', 'mmHg', level: VitalLevel.high),
      Vital('Pulse', '76', 'bpm'),
      Vital('SpO₂', '98', '%'),
    ],
    medicines: [Medicine('Oral contraceptive pill', 'once daily')],
    visits: [
      PastVisit('12 Aug', 'Dr. Ngozi Ade', 'Malaria. Treated with artemether.'),
    ],
  ),
  'chinedu': Chart(
    navidId: 'NV-11873',
    bloodGroup: 'A+',
    answers: ['Takes BP pills daily', 'No chest pain'],
    vitalsWhen: 'Today, 8:45 AM',
    vitals: [
      Vital('BP', '142/90', 'mmHg', level: VitalLevel.high),
      Vital('Pulse', '81', 'bpm'),
      Vital('SpO₂', '97', '%'),
    ],
    medicines: [
      Medicine('Amlodipine 5 mg', 'once daily'),
      Medicine('Lisinopril 10 mg', 'once daily'),
    ],
    visits: [
      PastVisit('28 Oct', doctorName, 'BP still high. Added lisinopril.'),
      PastVisit(
        '2 Sep',
        doctorName,
        'New high blood pressure. Started amlodipine.',
      ),
    ],
  ),
  'halima': Chart(
    navidId: 'NV-30517',
    answers: ['Heart races at night', 'No fainting', 'Drinks 3+ coffees a day'],
    vitalsWhen: 'Today, 11:20 AM',
    vitals: [
      Vital('BP', '118/76', 'mmHg'),
      Vital('Pulse', '96', 'bpm'),
      Vital('SpO₂', '99', '%'),
    ],
  ),
  'bola': Chart(
    navidId: 'NV-08236',
    bloodGroup: 'B+',
    answers: [
      'Ankles swollen for a week',
      'Breathless lying flat',
      'No chest pain',
    ],
    vitalsWhen: 'Yesterday, 7:30 PM',
    vitals: [
      Vital('BP', '156/94', 'mmHg', level: VitalLevel.high),
      Vital('Pulse', '88', 'bpm'),
      Vital('SpO₂', '94', '%', level: VitalLevel.low),
    ],
    medicines: [
      Medicine('Metformin 500 mg', 'twice daily'),
      Medicine('Amlodipine 10 mg', 'once daily'),
    ],
    visits: [
      PastVisit('3 Nov', 'Dr. Ngozi Ade', 'Diabetes review. HbA1c 7.4%.'),
    ],
  ),
  'musa': Chart(navidId: 'NV-41290'),
};

Chart chartFor(String patientId) =>
    charts[patientId] ?? Chart(navidId: 'NV-$patientId');

class SharedFile {
  const SharedFile(this.name, this.when);
  final String name;
  final String when;
}

/// Files patients have shared with Navid.
const sharedFiles = <String, List<SharedFile>>{
  'amara': [SharedFile('Full blood count.pdf', '12 Oct')],
  'chinedu': [
    SharedFile('Home BP log', '7 days'),
    SharedFile('Kidney function.pdf', '20 Oct'),
  ],
  'musa': [SharedFile('ECG tracing.pdf', 'Yesterday')],
};

/// Doctor's public profile numbers.
const doctorRating = '4.9';
const doctorConsultCount = '1,284';
const payoutAccount = 'GTBank ••• 4821';
