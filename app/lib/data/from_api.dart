import 'package:navid_api/navid_api.dart';

import '../app/state.dart' show PayMethod;
import 'demo_data.dart';

ConsultMode? modeFromApi(String m) => ConsultMode.values.asNameMap()[m];

String _role(String specialty) => switch (specialty) {
  'General' => 'GP',
  'Cardiology' => 'Cardiologist',
  'Dermatology' => 'Dermatologist',
  'Pediatrics' => 'Paediatrician',
  _ => specialty,
};

/// The app's [Doctor] from the API's directory entry.
Doctor doctorFromApi(ApiDoctor d) => Doctor(
  id: d.id,
  name: d.displayName,
  role: _role(d.specialty),
  specialty: d.specialty,
  years: d.years,
  rating: d.rating ?? 0,
  reviews: d.ratingCount,
  availableNow: d.availableNow,
  credentials: d.credentials ?? '',
  languages: [for (final l in d.languages) l.toUpperCase()],
  modes: [for (final m in d.modes) ?modeFromApi(m)],
  fees: {
    for (final p in d.prices) ?modeFromApi(p.mode): p.consultFeeKobo ~/ 100,
  },
);

/// A bare [Doctor] for a consult whose doctor isn't in the loaded list.
Doctor doctorFromConsult(ConsultDoctor d, String mode) => Doctor(
  id: d.id,
  name: '${d.title} ${d.fullName}',
  role: _role(d.specialty),
  specialty: d.specialty,
  years: 0,
  rating: 0,
  reviews: 0,
  availableNow: false,
  credentials: '',
  languages: const [],
  modes: [?modeFromApi(mode)],
);

/// A bare [Doctor] known only by name, as on a chat.
Doctor doctorNamed(String id, String name) => Doctor(
  id: id,
  name: name,
  role: '',
  specialty: '',
  years: 0,
  rating: 0,
  reviews: 0,
  availableNow: false,
  credentials: '',
  languages: const [],
  modes: const [],
);

// ---------- times ----------
// Navid shows every time in West Africa Time (UTC+1, no daylight saving).

const _wat = Duration(hours: 1);
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// [t] as a wall clock in Lagos. Read its fields, not its time zone.
DateTime inWat(DateTime t) => t.toUtc().add(_wat);

/// "9:00 AM".
String clockLabel(DateTime t) {
  final w = inWat(t);
  final h = w.hour % 12 == 0 ? 12 : w.hour % 12;
  final m = w.minute.toString().padLeft(2, '0');
  return '$h:$m ${w.hour < 12 ? 'AM' : 'PM'}';
}

/// The day tile for [t]: "Today" or "Thu 26 Nov".
BookDay dayFor(
  DateTime t, {
  DateTime? now,
  List<String>? times,
  Map<String, DateTime> starts = const {},
}) {
  final w = inWat(t);
  final today = inWat(now ?? DateTime.now());
  final isToday =
      w.year == today.year && w.month == today.month && w.day == today.day;
  final monthName = _months[w.month - 1];
  return BookDay(
    isToday ? 'Today' : _days[w.weekday - 1],
    w.day,
    const {},
    month: monthName.substring(0, 3),
    monthName: monthName,
    times: times,
    starts: starts,
  );
}

/// Groups free slots into day tiles, in order. Days with no free time are
/// left out.
List<BookDay> daysFromSlots(List<Slot> slots, {DateTime? now}) {
  final byDay = <String, List<Slot>>{};
  for (final s in [...slots]..sort((a, b) => a.start.compareTo(b.start))) {
    final w = inWat(s.start);
    (byDay['${w.year}-${w.month}-${w.day}'] ??= []).add(s);
  }
  return [
    for (final day in byDay.values)
      dayFor(
        day.first.start,
        now: now,
        times: [for (final s in day) clockLabel(s.start)],
        starts: {for (final s in day) clockLabel(s.start): s.start},
      ),
  ];
}

/// "Card", "USSD" or "Bank transfer" as the app's [PayMethod].
PayMethod payMethodFromApi(String m) => switch (m) {
  'ussd' => PayMethod.ussd,
  'transfer' => PayMethod.transfer,
  _ => PayMethod.card,
};

/// "27 Nov 2026".
String dateLabel(DateTime t) {
  final w = inWat(t);
  return '${w.day} ${_months[w.month - 1].substring(0, 3)} ${w.year}';
}
