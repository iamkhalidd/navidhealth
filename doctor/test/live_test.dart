import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';
import 'package:navid_doctor/app/state.dart';
import 'package:navid_doctor/call/call_session.dart';
import 'package:navid_doctor/data/demo_data.dart' show ConsultStatus;
import 'package:navid_doctor/data/rx_data.dart' show overrideReasons;
import 'package:navid_doctor/features/call/consult_call_screen.dart';
import 'package:navid_doctor/main.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _error(int status, String code, String message) => _json({
  'error': {'code': code, 'message': message},
}, status);

String _inUtc(Duration d) => DateTime.now().toUtc().add(d).toIso8601String();

Map<String, dynamic> _tokens() => {
  'access_token': 'a1',
  'access_expires_at': _inUtc(const Duration(minutes: 15)),
  'refresh_token': 'r1',
  'refresh_expires_at': _inUtc(const Duration(days: 30)),
};

/// Stands in for LiveKit: connects at once, the patient is there.
class FakeCall extends CallSession {
  CallInfo? joined;
  bool? video;
  bool left = false;
  bool _mic = true;
  bool _cam = false;
  CallState _state = CallState.connecting;

  @override
  CallState get state => _state;
  @override
  String? get error => null;
  @override
  bool get otherHere => joined != null;
  @override
  bool get otherVideo => joined != null && video == true;
  @override
  bool get weak => false;
  @override
  bool get micOn => _mic;
  @override
  bool get camOn => _cam;

  @override
  Future<void> connect(CallInfo call, {required bool video}) async {
    joined = call;
    this.video = video;
    _cam = video;
    _state = CallState.connected;
    notifyListeners();
  }

  @override
  Future<void> setMic(bool on) async {
    _mic = on;
    notifyListeners();
  }

  @override
  Future<void> setCamera(bool on) async {
    _cam = on;
    notifyListeners();
  }

  @override
  Future<void> flipCamera() async {}

  @override
  Future<void> leave() async {
    left = true;
    _state = CallState.ended;
    notifyListeners();
  }

  @override
  Widget otherView() => const Text('patient video');

  @override
  Widget selfView() => const Text('my camera');
}

/// The server's side of one doctor's day and profile.
class DoctorServer {
  final calls = <String>[];
  final status = <String, String>{
    'k1': 'booked',
    'k2': 'completed',
    'k3': 'booked',
  };
  final modes = <String, String>{'k1': 'video', 'k2': 'video', 'k3': 'chat'};
  bool patientWaiting = false;
  bool noShowTooEarly = true;
  bool recordingAsked = false;
  bool? recordingAnswer;
  final sent = <String>[];
  final messages = <Map<String, dynamic>>[
    {
      'id': 'm1',
      'mine': false,
      'body': 'Good afternoon doctor',
      'created_at': _inUtc(Duration.zero),
    },
  ];
  final patches = <Map<String, dynamic>>[];
  String role = 'doctor';
  bool availableNow = false;
  List<String> doctorModes = ['video', 'audio', 'chat'];
  int feeKobo = 1500000; // ₦15,000
  String? rejectPatch;
  // Clinical: the note, prescriptions, lab orders, escalations.
  Map<String, dynamic>? note;
  bool noteSigned = false;
  final rxSent = <Map<String, dynamic>>[];
  final labOrders = <Map<String, dynamic>>[];
  final escalations = <Map<String, dynamic>>[];
  // Inbox, audit, schedule.
  bool resultSigned = false;
  String? weekAsked;

  /// Lagos noon today, as UTC, plus [hours].
  static String lagosToday(int hours) {
    final l = DateTime.now().toUtc().add(const Duration(hours: 1));
    return DateTime.utc(l.year, l.month, l.day, 11 + hours).toIso8601String();
  }

  static const drugs = [
    {
      'id': 'd-amox',
      'name': 'Amoxicillin',
      'kind': 'capsule',
      'doses_mg': [250, 500],
      'max_daily_mg': 3000,
      'how_to_take': 'After food',
    },
    {
      'id': 'd-ibu',
      'name': 'Ibuprofen',
      'kind': 'tablet',
      'doses_mg': [200, 400],
      'max_daily_mg': 2400,
      'how_to_take': 'After food',
    },
  ];

  Map<String, dynamic> _rxCheck(Map<String, dynamic> body) {
    final items = [
      for (final i in body['items'] as List)
        {
          'issues': switch ((i as Map)['drug_id']) {
            'd-amox' => [
              {
                'kind': 'allergy',
                'severity': 'stop',
                'message': 'Allergic to penicillin.',
              },
            ],
            'd-ibu' => [
              {
                'kind': 'interaction',
                'severity': 'warn',
                'message': 'Can worsen asthma.',
              },
            ],
            _ => const [],
          },
          'reason': i['override_reason'] ?? '',
        },
    ];
    final issues = [for (final i in items) ...(i['issues'] as List)];
    final blocked = issues.any((x) => (x as Map)['severity'] == 'stop');
    final needsReason = items.any(
      (i) =>
          (i['issues'] as List).any((x) => (x as Map)['severity'] == 'warn') &&
          (i['reason'] as String).isEmpty,
    );
    return {
      'items': items,
      'blocked': blocked,
      'needs_reason': needsReason,
      'can_sign': !blocked && !needsReason,
    };
  }

  Map<String, dynamic> _note(String id) => {
    'consult_id': id,
    ...?note,
    'signed': noteSigned,
    'signed_at': noteSigned ? _inUtc(Duration.zero) : null,
    'updated_at': note == null ? null : _inUtc(Duration.zero),
  };

  List<Map<String, dynamic>> hours = [
    for (final d in [1, 2, 3, 4, 5])
      {'weekday': d, 'starts': '09:00', 'ends': '17:00', 'slot_mins': 30},
  ];

  Map<String, dynamic> _consult(
    String id,
    String name, {
    bool redFlag = false,
  }) => {
    'id': id,
    'status': status[id],
    'mode': modes[id],
    'recording_asked': recordingAsked,
    'recording_decided': recordingAnswer != null,
    'recording_allowed': recordingAnswer == true,
    'start': _inUtc(const Duration(minutes: 20)),
    'end': _inUtc(const Duration(minutes: 50)),
    'reason': 'Cough for two weeks',
    'price_kobo': 1650000,
    'doctor': {
      'id': 'u9',
      'full_name': 'Amaka Eze',
      'title': 'Dr.',
      'specialty': 'Family medicine',
    },
    'patient': {'id': 'p-$id', 'full_name': name},
    'join_opens_at': _inUtc(const Duration(minutes: 10)),
    'can_join': false,
    'red_flag': redFlag,
  };

  Map<String, dynamic> _doctor() => {
    'id': 'u9',
    'full_name': 'Amaka Eze',
    'title': 'Dr.',
    'specialty': 'Family medicine',
    'years': 9,
    'languages': ['en', 'ig'],
    'modes': doctorModes,
    'prices': [
      for (final m in doctorModes)
        {
          'mode': m,
          'consult_fee_kobo': switch (m) {
            'audio' => feeKobo * 9 ~/ 10,
            'chat' => feeKobo * 6 ~/ 10,
            _ => feeKobo,
          },
          'service_fee_kobo': 150000,
          'total_kobo': feeKobo + 150000,
        },
    ],
    'rating': 4.8,
    'rating_count': 37,
    'available_now': availableNow,
    'bio': 'GP in Enugu.',
  };

  late final client = MockClient((r) async {
    final route = '${r.method} ${r.url.path}';
    calls.add(route);
    final body = r.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(r.body) as Map<String, dynamic>;
    final names = {'k1': 'Chidi Okafor', 'k2': 'Bisi Ade', 'k3': 'Ngozi Obi'};
    final d = RegExp(r'^(\w+) /v1/d/consults/(k\d)(/[\w/-]+)$')
        .firstMatch(route);
    if (d != null) {
      final id = d.group(2)!;
      switch ('${d.group(1)} ${d.group(3)}') {
        case 'GET /note':
          return _json(_note(id));
        case 'PUT /note':
          if (noteSigned) {
            return _error(409, 'note_signed', 'This note is already signed.');
          }
          note = Map.of(body);
          return _json(_note(id));
        case 'POST /note/sign':
          if (status[id] != 'note_to_sign') {
            return _error(
              409,
              'call_not_ended',
              'End the call before signing the note.',
            );
          }
          if ((note?['assessment'] as String? ?? '').isEmpty ||
              (note?['plan'] as String? ?? '').isEmpty) {
            return _error(
              422,
              'note_incomplete',
              'Add an assessment and a plan before signing.',
            );
          }
          noteSigned = true;
          status[id] = 'completed';
          return _json(_note(id));
        case 'POST /rx/check':
          return _json(_rxCheck(body));
        case 'POST /prescriptions':
          final check = _rxCheck(body);
          if (check['blocked'] == true) {
            return _error(422, 'rx_blocked', 'This prescription is blocked.');
          }
          if (check['needs_reason'] == true) {
            return _error(422, 'reason_needed', 'Give a reason to go ahead.');
          }
          rxSent.addAll((body['items'] as List).cast());
          return _json({
            'id': 'rx1',
            'code': 'RX-7KQ-2MD',
            'status': 'active',
            'valid_until': _inUtc(const Duration(days: 30)),
            'items': const [],
          }, 201);
        case 'POST /lab-orders':
          labOrders.add(body);
          return _json({
            'id': 'lo1',
            'code': 'LAB-4TR-9PX',
            'lab': {'name': 'Clearpath Diagnostics', 'area': 'Ikeja'},
            'tests': [
              {'name': 'Full blood count'},
            ],
            'urgent': body['urgent'],
            'status': 'ordered',
            'created_at': _inUtc(Duration.zero),
          }, 201);
      }
    }
    final m = RegExp(r'^(\w+) /v1/consults/(k\d)(/[\w-]+)?$').firstMatch(route);
    if (m != null) {
      final id = m.group(2)!;
      Map<String, dynamic> c() => _consult(id, names[id]!);
      switch ('${m.group(1)} ${m.group(3) ?? ''}') {
        case 'GET ':
          return _json(c());
        case 'POST /admit':
          if (status[id] == 'booked' && !patientWaiting) {
            return _error(
              409,
              'patient_not_waiting',
              "The patient isn't in the waiting room yet.",
            );
          }
          status[id] = 'in_progress';
          return _json({
            'consult': c(),
            'call': modes[id] == 'chat'
                ? null
                : {
                    'url': 'wss://lk.test',
                    'room': 'consult-$id',
                    'token': 'tok',
                    'expires_at': _inUtc(const Duration(hours: 1)),
                  },
          });
        case 'POST /recording-request':
          recordingAsked = true;
          recordingAnswer = null;
          return _json(c());
        case 'POST /end':
          status[id] = 'note_to_sign';
          return _json(c());
        case 'POST /no-show':
          if (noShowTooEarly) {
            return _error(
              409,
              'too_early',
              'You can mark a no-show 10 minutes after the start.',
            );
          }
          status[id] = 'no_show';
          return _json(c());
        case 'POST /escalate':
          escalations.add(body);
          return _json({'ok': true});
        case 'POST /conversation':
          return _json({'id': 'cv1', 'can_send': true, 'doctor_name': ''});
      }
    }
    switch (route) {
      case 'GET /v1/d/patients/p-k1':
        return _json({
          'profile': {
            'id': 'p-k1',
            'navid_id': 'NV-30117',
            'full_name': 'Chidi Okafor',
            'age': 41,
            'sex': 'male',
            'blood_group': 'B+',
          },
          'allergies': [
            {
              'id': 'a1',
              'substance': 'Penicillin',
              'reaction': 'Rash',
              'by_doctor': false,
              'can_remove': false,
            },
          ],
          'conditions': [
            {'id': 'h1', 'name': 'Asthma', 'by_doctor': false},
          ],
          'latest_vitals': [
            {
              'kind': 'heart_rate',
              'value': 88,
              'unit': 'bpm',
              'measured_at': _inUtc(const Duration(hours: -1)),
              'flag': '',
            },
            {
              'kind': 'blood_pressure',
              'value': 150,
              'value2': 95,
              'unit': 'mmHg',
              'measured_at': _inUtc(const Duration(hours: -1)),
              'flag': 'check_soon',
            },
          ],
          'counts': {'visits': 3, 'prescriptions': 1, 'lab_results': 0},
        });
      case 'GET /v1/d/patients/p-gone':
        return _error(404, 'not_found', 'No consult with this patient.');
      case 'GET /v1/conversations/cv1/messages':
        return _json({'messages': messages.reversed.toList()});
      case 'POST /v1/conversations/cv1/messages':
        sent.add(body['body'] as String);
        final msg = {
          'id': 'm${messages.length + 1}',
          'mine': true,
          'body': body['body'],
          'created_at': _inUtc(Duration.zero),
          'client_id': body['client_id'],
        };
        messages.add(msg);
        return _json(msg);
      case 'POST /v1/auth/login':
        if (body['password'] != 'right-pass') {
          return _error(
            401,
            'bad_login',
            'That folio number or password is wrong.',
          );
        }
        return _json({
          'challenge_id': 'c1',
          'method': 'sms',
          'phone_hint': '•••• 0142',
          'expires_in': 300,
        });
      case 'POST /v1/auth/2fa':
        if (body['code'] != '123456') {
          return _error(400, 'bad_code', 'That code is wrong or has expired.');
        }
        return _json(_tokens());
      case 'POST /v1/auth/logout':
        return _json({'ok': true});
      case 'GET /v1/me':
        return _json({
          'id': 'u9',
          'role': role,
          'status': 'active',
          'language': 'en',
          'totp_enabled': false,
          'doctor': {
            'folio_number': 'MDCN/R/48213',
            'full_name': 'Amaka Eze',
            'title': 'Dr.',
            'specialty': 'Family medicine',
            'status': 'active',
          },
        });
      case 'GET /v1/d/drugs':
        final q = (r.url.queryParameters['q'] ?? '').toLowerCase();
        return _json({
          'drugs': [
            if (q.isNotEmpty)
              for (final d in drugs)
                if ((d['name'] as String).toLowerCase().contains(q)) d,
          ],
        });
      case 'GET /v1/d/lab-tests':
        return _json({
          'tests': [
            {
              'id': 't-fbc',
              'name': 'Full blood count',
              'sample': 'blood',
              'price_kobo': 500000,
              'turnaround': '24 hours',
            },
            {
              'id': 't-ua',
              'name': 'Urinalysis',
              'sample': 'urine',
              'price_kobo': 300000,
              'turnaround': 'Same day',
            },
            {
              'id': 't-scan',
              'name': 'Bone scan',
              'sample': 'imaging',
              'price_kobo': 4000000,
              'turnaround': '3 days',
            },
          ],
        });
      case 'GET /v1/d/labs':
        return _json({
          'labs': [
            {
              'id': 'lab-1',
              'name': 'Clearpath Diagnostics',
              'area': 'Ikeja',
              'address': '12 Allen Avenue',
            },
          ],
        });
      case 'GET /v1/facilities':
        return _json({
          'facilities': [
            {
              'id': 'fac-1',
              'name': 'Lagos University Teaching Hospital',
              'area': 'Idi-Araba',
            },
          ],
        });
      case 'GET /v1/conversations':
        return _json({
          'conversations': [
            {
              'id': 'cv7',
              'patient_id': 'p-k1',
              'patient_name': 'Chidi Okafor',
              'doctor_id': 'u9',
              'doctor_name': 'Amaka Eze',
              'last_message': {'body': 'My chest feels tight'},
              'last_message_at': _inUtc(const Duration(minutes: -5)),
              'unread': 2,
              'can_send': true,
            },
          ],
        });
      case 'POST /v1/conversations/cv7/read':
        return _json({'ok': true});
      case 'GET /v1/d/lab-results':
        final result = {
          'id': 'lo3',
          'code': 'LAB-8QZ-2KD',
          'lab': {'name': 'Clearpath Diagnostics', 'area': 'Ikeja'},
          'tests': [
            {'name': 'Full blood count'},
          ],
          'urgent': false,
          'status': 'resulted',
          'created_at': _inUtc(const Duration(days: -1)),
          'patient_id': 'p-k1',
          'patient_name': 'Chidi Okafor',
          'result': {
            'id': 'res1',
            'summary': 'Hb 9.8 g/dL',
            'abnormal': true,
            'received_at': _inUtc(const Duration(hours: -2)),
          },
        };
        return _json({
          'results': [if (!resultSigned) result],
        });
      case 'POST /v1/d/lab-results/res1/sign':
        if (resultSigned) {
          return _error(409, 'already_signed', 'Already signed.');
        }
        resultSigned = true;
        return _json({
          'id': 'lo3',
          'status': 'resulted',
          'tests': const [],
          'created_at': _inUtc(Duration.zero),
        });
      case 'GET /v1/d/audit':
        return _json({
          'items': [
            {
              'id': 3,
              'at': _inUtc(const Duration(minutes: -10)),
              'patient_id': 'p-k1',
              'patient': 'Chidi Okafor',
              'navid_id': 'NV-30117',
              'what': 'Signed the consult note',
              'action': 'change',
              'record': 'Consult note',
            },
            {
              'id': 2,
              'at': _inUtc(const Duration(minutes: -40)),
              'patient_id': 'p-k1',
              'patient': 'Chidi Okafor',
              'navid_id': 'NV-30117',
              'what': 'Opened the health record',
              'action': 'view',
              'record': '',
            },
            {
              'id': 1,
              'at': _inUtc(const Duration(days: -3)),
              'patient_id': 'p-old',
              'patient': 'Femi Bello',
              'navid_id': 'NV-11220',
              'what': 'Opened the health record',
              'action': 'view',
              'record': '',
            },
          ],
          'next': '',
        });
      case 'GET /v1/d/schedule':
        weekAsked = r.url.queryParameters['week'];
        return _json({
          'week_start': _inUtc(Duration.zero),
          'hours': const [],
          'consults': [
            {
              ..._consult('k1', 'Chidi Okafor'),
              'start': lagosToday(0),
              'end': lagosToday(1),
            },
            {
              ..._consult('k1', 'Ada Nwosu'),
              'id': 'k9',
              'status': 'booked',
              'reason': 'Rash on both arms',
              'start': lagosToday(3),
              'end': lagosToday(4),
            },
          ],
          'blocks': const [],
        });
      case 'GET /v1/d/today':
        return _json({
          'date': '2026-11-27',
          'consults': [
            _consult('k1', 'Chidi Okafor', redFlag: true),
            _consult('k2', 'Bisi Ade'),
            _consult('k3', 'Ngozi Obi'),
          ],
          'waiting': <String>[],
          'next': _consult('k1', 'Chidi Okafor', redFlag: true),
          'red_flags': 1,
          'counts': {'total': 2, 'done': 1, 'waiting': 0, 'no_show': 0},
        });
      case 'GET /v1/doctors/u9':
        return _json(_doctor());
      case 'GET /v1/d/availability':
        return _json({'hours': hours});
      case 'PUT /v1/d/availability':
        hours = [
          for (final h in body['hours'] as List) h as Map<String, dynamic>,
        ];
        return _json({'hours': hours});
      case 'PATCH /v1/d/profile':
        patches.add(body);
        if (rejectPatch case final why?) {
          return _error(422, 'invalid', why);
        }
        if (body['modes'] case final List m) doctorModes = m.cast<String>();
        if (body['fee_kobo'] case final int f) feeKobo = f;
        if (body['available_now'] case final bool a) availableNow = a;
        return _json(_doctor());
    }
    return _error(404, 'not_found', 'No route $route');
  });
}

void main() {
  Future<void> phoneSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  NavidApi apiFor(DoctorServer server, {bool signedIn = true}) => NavidApi(
    baseUrl: Uri.parse('http://api.test'),
    tokens: MemoryTokenStore(signedIn ? Tokens.fromJson(_tokens()) : null),
    httpClient: server.client,
  );

  Future<DoctorState> signedIn(
    DoctorServer server, {
    FakeCall? call,
    bool today = false,
  }) async {
    final state = DoctorState(
      api: apiFor(server),
      pollEvery: const Duration(minutes: 5),
      callSession: call == null ? null : () => call,
    );
    await state.restoreSession();
    if (today) await state.loadToday();
    await pumpEventQueue();
    return state;
  }

  Future<void> step(WidgetTester tester, [int times = 4]) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
  }

  // Labels sit inside the field or, in the new design, just above it.
  Finder field(String label) {
    final inside = find.widgetWithText(TextField, label);
    if (inside.evaluate().isNotEmpty) return inside;
    return find
        .descendant(
          of: find
              .ancestor(
                of: find.text(label).first,
                matching: find.byType(Column),
              )
              .first,
          matching: find.byType(TextField),
        )
        .first;
  }

  testWidgets('live: folio sign-in, SMS code, then today from the server', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = DoctorState(
      api: apiFor(server, signedIn: false),
      pollEvery: const Duration(minutes: 5),
    );
    await tester.pumpWidget(
      NavidDoctorApp(state: state, initialLocation: '/d/login'),
    );
    await step(tester);
    expect(find.textContaining('Demo:'), findsNothing);

    await tester.enterText(field('MDCN folio number'), 'MDCN/R/48213');
    await tester.enterText(field('Password'), 'wrong-pass');
    await tap(tester, find.text('Continue'));
    await step(tester);
    expect(
      find.text('That folio number or password is wrong.'),
      findsOneWidget,
    );

    await tester.enterText(field('Password'), 'right-pass');
    await tap(tester, find.text('Continue'));
    await step(tester);
    expect(find.text('We texted a 6-digit code to •••• 0142.'), findsOneWidget);

    await tester.enterText(field('6-digit code'), '000111');
    await tap(tester, find.text('Verify and sign in'));
    await step(tester);
    expect(find.text('That code is wrong or has expired.'), findsOneWidget);
    expect(state.signedIn, isFalse);

    await tester.enterText(field('6-digit code'), '123456');
    await tap(tester, find.text('Verify and sign in'));
    await step(tester, 8);
    expect(state.signedIn, isTrue);
    expect(state.doctorFullName, 'Dr. Amaka Eze');
    expect(find.text('Dr. Amaka Eze'), findsOneWidget);
    expect(find.text('Fri 27 Nov'), findsOneWidget);
    expect(find.textContaining('Chidi Okafor'), findsWidgets);
    expect(state.next?.id, 'k1');
    expect(state.next?.flag, isNotNull);
    expect(state.doneCount, 1);
    expect(server.calls, contains('GET /v1/d/today'));
    await finish(tester);
  });

  testWidgets('live: a patient account cannot sign in here', (tester) async {
    await phoneSize(tester);
    final server = DoctorServer()..role = 'patient';
    final state = DoctorState(api: apiFor(server, signedIn: false));
    await tester.pumpWidget(
      NavidDoctorApp(state: state, initialLocation: '/d/login'),
    );
    await step(tester);
    await tester.enterText(field('MDCN folio number'), 'MDCN/R/48213');
    await tester.enterText(field('Password'), 'right-pass');
    await tap(tester, find.text('Continue'));
    await step(tester);
    await tester.enterText(field('6-digit code'), '123456');
    await tap(tester, find.text('Verify and sign in'));
    await step(tester, 6);
    expect(state.signedIn, isFalse);
    expect(find.textContaining('not a doctor account'), findsOneWidget);
    expect(server.calls, contains('POST /v1/auth/logout'));
    await finish(tester);
  });

  testWidgets('live: profile loads, saves changes, shows a refusal', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/profile'),
    );
    await step(tester, 6);
    expect(state.profileLoaded, isTrue);
    expect(find.text('4.8'), findsOneWidget);
    expect(find.text('37'), findsOneWidget);
    expect(find.text('Ratings'), findsOneWidget);
    expect(find.textContaining('(60% of video)'), findsOneWidget);
    expect(state.profile.videoFee, 15000);
    expect(state.profile.chatFee, 9000);
    expect(state.profile.days.where((d) => d).length, 5);

    // Chat off: modes go up without chat, audio kept.
    state.updateProfile((p) => p.chat = false);
    await step(tester);
    expect(server.patches.last['modes'], ['video', 'audio']);
    expect(server.doctorModes, ['video', 'audio']);

    // Saturday on: the weekly hours are sent whole.
    state.updateProfile((p) => p.days[5] = true);
    await step(tester);
    expect(server.calls, contains('PUT /v1/d/availability'));
    expect(server.hours.map((h) => h['weekday']), [1, 2, 3, 4, 5, 6]);

    // Going online.
    state.setOnline(true);
    await step(tester);
    expect(server.patches.last, {'available_now': true});
    expect(state.online, isTrue);

    // The server says no to a fee: it goes back and the reason shows.
    server.rejectPatch = 'Fee must be at most ₦100,000.';
    state.updateProfile((p) => p.videoFee = 250000);
    await step(tester);
    expect(state.profile.videoFee, 15000);
    expect(
      find.text("Didn't save. Fee must be at most ₦100,000."),
      findsOneWidget,
    );

    // Both consult types off is refused here, before the server.
    server.rejectPatch = null;
    final sent = server.patches.length;
    state.updateProfile((p) => p.video = false);
    await step(tester);
    expect(state.profile.video, isTrue);
    expect(state.saveError, 'Keep at least one consult type on.');
    expect(server.patches.length, sent);

    state.signOut();
    await step(tester);
    expect(state.signedIn, isFalse);
    expect(server.calls, contains('POST /v1/auth/logout'));
    await finish(tester);
  });
  testWidgets('live: chart from the server, no-show refused then marked', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/patient/p-k1'),
    );
    await step(tester, 6);
    expect(server.calls, contains('GET /v1/d/patients/p-k1'));
    expect(find.text('Chidi Okafor'), findsOneWidget);
    expect(find.text('41 · Male · B+ · ID NV-30117'), findsOneWidget);
    expect(find.text('Allergy: Penicillin'), findsOneWidget);
    expect(find.text('Asthma'), findsOneWidget);
    expect(find.text('150/95'), findsOneWidget);
    expect(find.text('mmHg · check soon'), findsOneWidget);
    expect(find.text('88'), findsOneWidget);
    expect(find.text('Not shared with doctors yet.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('3 earlier consults.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('3 earlier consults.'), findsOneWidget);
    expect(find.text('Start consult'), findsOneWidget);

    await tap(tester, find.text("Patient didn't come"));
    await step(tester);
    expect(
      find.text('You can mark a no-show 10 minutes after the start.'),
      findsOneWidget,
    );
    expect(state.consultForPatient('p-k1')?.status, ConsultStatus.upcoming);

    server.noShowTooEarly = false;
    await tap(tester, find.text("Patient didn't come"));
    await step(tester);
    expect(state.consultForPatient('p-k1')?.status, ConsultStatus.noShow);
    expect(find.textContaining('patient did not come'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('live: a chart the server refuses says why', (tester) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/patient/p-gone'),
    );
    await step(tester, 6);
    expect(find.text('No consult with this patient.'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('live: video call waits, admits, records with consent, ends', (
    tester,
  ) async {
    await phoneSize(tester);
    ConsultCallScreen.retryEvery = const Duration(seconds: 2);
    final server = DoctorServer();
    final call = FakeCall();
    final state = await tester.runAsync(
      () => signedIn(server, call: call, today: true),
    );
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/consult/k1/call'),
    );
    await step(tester);
    expect(find.text('Waiting for Chidi to join'), findsOneWidget);
    expect(call.joined, isNull);

    // The patient comes into the waiting room; the next try lets them in.
    server.patientWaiting = true;
    await step(tester, 10);
    expect(call.joined?.token, 'tok');
    expect(call.video, isTrue);
    expect(find.text('patient video'), findsOneWidget);
    expect(find.text('my camera'), findsOneWidget);
    expect(state.consults.first.status, ConsultStatus.waiting);

    await tap(tester, find.byTooltip('Mute microphone'));
    await step(tester, 1);
    expect(call.micOn, isFalse);

    // Recording waits for the patient's answer.
    await tap(tester, find.text('Ask to record'));
    await step(tester, 2);
    expect(server.calls, contains('POST /v1/consults/k1/recording-request'));
    expect(find.text('Waiting for Chidi · Cancel'), findsOneWidget);
    server.recordingAnswer = false;
    await step(tester, 14);
    expect(find.text('Declined · Ask again'), findsOneWidget);

    await tap(tester, find.text('Declined · Ask again'));
    await step(tester, 2);
    server.recordingAnswer = true;
    await step(tester, 14);
    expect(find.text('Recording · Stop'), findsOneWidget);

    await tap(tester, find.byTooltip('End consult'));
    await step(tester, 2);
    await tap(tester, find.widgetWithText(FilledButton, 'End consult'));
    await step(tester, 6);
    expect(server.calls, contains('POST /v1/consults/k1/end'));
    expect(call.left, isTrue);
    expect(state.consults.first.status, ConsultStatus.noteToSign);
    await finish(tester);
  });

  testWidgets('live: chat consult reads and sends messages', (tester) async {
    await phoneSize(tester);
    final server = DoctorServer()..patientWaiting = true;
    final call = FakeCall();
    final state = await tester.runAsync(
      () => signedIn(server, call: call, today: true),
    );
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/consult/k3/call'),
    );
    await step(tester, 6);
    expect(call.joined, isNull);
    expect(find.text('Good afternoon doctor'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Message'),
      'Hello Ngozi',
    );
    await tap(tester, find.byTooltip('Send'));
    await step(tester);
    expect(server.sent, ['Hello Ngozi']);
    expect(find.text('Hello Ngozi'), findsOneWidget);

    // Leaving while nothing is wrong still asks first.
    await tap(tester, find.byTooltip('End consult'));
    await step(tester, 2);
    expect(find.text('End consult with Ngozi?'), findsOneWidget);
    await tap(tester, find.text('Keep talking'));
    await step(tester, 2);
    await finish(tester);
  });

  testWidgets('live: note saves while typing, signs once the call ends', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/consult/k1/note'),
    );
    await step(tester, 6);
    expect(server.calls, contains('GET /v1/d/consults/k1/note'));

    await tester.enterText(field('Subjective'), 'Cough for two weeks');
    await step(tester, 6);
    expect(server.note?['subjective'], 'Cough for two weeks');
    expect(find.text('Saved'), findsOneWidget);

    state.noteFor('k1').codes.add('I10');
    await tap(tester, find.text('Plan'));
    await step(tester, 2);
    await tester.enterText(field('Advice for the patient'), 'Rest and fluids');
    await tap(tester, find.text('Safety advice given'));
    await step(tester, 6);
    expect(server.note?['icd10_codes'], ['I10']);
    expect(server.note?['plan'], 'Rest and fluids');
    expect(server.note?['warning_signs'], isNotEmpty);

    // The call has not ended yet: the server says no.
    await tap(tester, find.text('Sign note'));
    await step(tester);
    expect(find.text('End the call before signing the note.'), findsOneWidget);
    expect(server.noteSigned, isFalse);

    server.status['k1'] = 'note_to_sign';
    await tap(tester, find.text('Sign note'));
    await step(tester);
    expect(server.noteSigned, isTrue);
    expect(find.text('Note signed and locked'), findsOneWidget);
    expect(state.consults.first.status, ConsultStatus.done);
    await finish(tester);
  });

  testWidgets('live: prescribe searches, a stop blocks, a warning needs why', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/consult/k1/rx'),
    );
    await step(tester);
    expect(find.text('Type a medicine name to search.'), findsOneWidget);
    expect(find.text('Current medicines not shared'), findsOneWidget);

    final search = find.widgetWithText(TextField, 'Search medicines');
    await tester.enterText(search, 'amox');
    await step(tester);
    await tap(tester, find.text('Amoxicillin'));
    await step(tester);
    expect(find.text('Allergic to penicillin.'), findsOneWidget);
    expect(find.text('Can’t send this'), findsOneWidget);

    await tester.enterText(search, 'ibu');
    await step(tester);
    await tap(tester, find.text('Ibuprofen'));
    await step(tester);
    expect(find.text('Can worsen asthma.'), findsOneWidget);
    expect(find.text('Pick a reason first'), findsOneWidget);
    await tap(tester, find.text(overrideReasons[1]));
    await step(tester, 1);
    await tap(tester, find.text('Sign with override'));
    await step(tester);
    expect(server.rxSent.single['drug_id'], 'd-ibu');
    expect(server.rxSent.single['override_reason'], overrideReasons[1]);
    expect(server.rxSent.single['quantity'], '7 tablets');
    expect(find.text('RX-7KQ-2MD'), findsOneWidget);
    expect(state.prescriptionsFor('k1').single.code, 'RX-7KQ-2MD');
    await finish(tester);
  });

  testWidgets('live: lab order from the server catalogue', (tester) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/consult/k1/labs'),
    );
    await step(tester, 6);
    expect(find.text('Full blood count'), findsOneWidget);
    expect(find.text('Urinalysis'), findsOneWidget);
    expect(find.text('Bone scan'), findsNothing);
    expect(find.text('Clearpath Diagnostics'), findsOneWidget);

    await tap(tester, find.text('Full blood count'));
    await step(tester, 1);
    await tap(tester, find.text('Send lab order'));
    await step(tester);
    expect(server.labOrders.single['test_ids'], ['t-fbc']);
    expect(server.labOrders.single['lab_id'], 'lab-1');
    expect(find.text('Lab order sent'), findsOneWidget);
    expect(find.text('LAB-4TR-9PX'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('live: escalate refers to a hospital from the server', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/consult/k1/escalate'),
    );
    await step(tester, 6);
    expect(find.text('Lagos University Teaching Hospital'), findsOneWidget);
    expect(find.text('Alert emergency contact'), findsNothing);

    await tap(tester, find.text('Send referral & tell patient'));
    await step(tester);
    final sent = server.escalations.single;
    expect(sent['urgency'], 'same_day');
    expect(sent['facility_id'], 'fac-1');
    expect(sent['reasons'], isNotEmpty);
    expect(find.text('Referral sent · patient notified'), findsOneWidget);
    expect(state.escalationFor('k1')?.facility.id, 'fac-1');
    await finish(tester);
  });

  testWidgets('live: inbox chats and a lab result to sign', (tester) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/inbox'),
    );
    await step(tester, 6);
    expect(server.calls, contains('GET /v1/conversations'));
    expect(find.text('Messages · 1'), findsOneWidget);
    expect(find.text('Requests · 1'), findsOneWidget);
    expect(find.text('My chest feels tight'), findsOneWidget);
    expect(state.labsToReview, 1);

    await tap(tester, find.text('Requests · 1'));
    await step(tester, 2);
    expect(find.text('Full blood count · Hb 9.8 g/dL'), findsOneWidget);
    expect(find.text('Chidi Okafor · outside normal range'), findsOneWidget);
    expect(find.text('Decline'), findsNothing);
    await tap(tester, find.text('Sign & send to patient'));
    await step(tester);
    expect(server.resultSigned, isTrue);
    expect(find.text('Signed · result sent to patient'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(state.labsToReview, 0);

    await tap(tester, find.text('Messages · 1'));
    await step(tester, 2);
    await tap(tester, find.text('Chidi Okafor'));
    await step(tester, 6);
    expect(server.calls, contains('POST /v1/conversations/cv7/read'));
    expect(state.unreadThreads, 0);
    await finish(tester);
  });

  testWidgets('live: access log shows the doctor’s own entries', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/patient/p-k1/audit'),
    );
    await step(tester, 6);
    expect(server.calls, contains('GET /v1/d/audit'));
    expect(find.text('Signed the consult note'), findsOneWidget);
    expect(find.text('Opened the health record'), findsOneWidget);
    expect(find.textContaining('shows your own entries'), findsOneWidget);

    await tap(tester, find.widgetWithText(ChoiceChip, 'Viewed'));
    await step(tester, 2);
    expect(find.text('Signed the consult note'), findsNothing);
    expect(find.text('Opened the health record'), findsOneWidget);
    await finish(tester);

    // Not on today's list: the name comes from the log itself.
    await tester.pumpWidget(
      NavidDoctorApp(state: state, initialLocation: '/d/patient/p-old/audit'),
    );
    await step(tester, 6);
    expect(find.text('Femi Bello'), findsOneWidget);
    expect(find.text('Opened the health record'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('live: schedule shows the week from the server', (tester) async {
    await phoneSize(tester);
    final server = DoctorServer();
    final state = await tester.runAsync(() => signedIn(server, today: true));
    await tester.pumpWidget(
      NavidDoctorApp(state: state!, initialLocation: '/d/web/schedule'),
    );
    await step(tester, 6);
    expect(server.calls, contains('GET /v1/d/schedule'));
    expect(server.weekAsked, isNotNull);
    expect(find.textContaining('2 consults'), findsOneWidget);
    expect(find.text('Chidi Okafor'), findsOneWidget);
    expect(find.text('Ada Nwosu'), findsOneWidget);

    // Not on today's list yet: it can't be opened from here.
    await tap(tester, find.text('Ada Nwosu'));
    await step(tester, 2);
    expect(find.text('Rash on both arms'), findsOneWidget);
    await tap(tester, find.text('Open consult'));
    await step(tester, 2);
    expect(find.textContaining('opens on the day'), findsOneWidget);

    await tap(tester, find.byTooltip('Next week'));
    await step(tester, 6);
    expect(server.calls.where((c) => c == 'GET /v1/d/schedule').length, 2);
    await finish(tester);
  });
}
