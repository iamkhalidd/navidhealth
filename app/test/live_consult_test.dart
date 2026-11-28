import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';
import 'package:navid_patient/app/state.dart';
import 'package:navid_patient/call/call_session.dart';
import 'package:navid_patient/main.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _error(int status, String code, String message) => _json({
  'error': {'code': code, 'message': message},
}, status);

String _inUtc(Duration d) => DateTime.now().toUtc().add(d).toIso8601String();

/// A call that connects at once, with the doctor in the room.
class FakeCallSession extends CallSession {
  CallInfo? joined;
  bool? joinedWithVideo;
  bool left = false;
  CallState _state = CallState.connecting;
  bool _mic = true;
  bool _cam = false;

  @override
  CallState get state => _state;
  @override
  String? get error => null;
  @override
  bool get doctorHere => _state == CallState.connected;
  @override
  bool get doctorVideo => false;
  @override
  bool get weak => false;
  @override
  bool get micOn => _mic;
  @override
  bool get camOn => _cam;

  @override
  Future<void> connect(CallInfo call, {required bool video}) async {
    joined = call;
    joinedWithVideo = video;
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
  Widget doctorView() => const SizedBox.shrink();
  @override
  Widget selfView() => const ColoredBox(color: Color(0xFF000000));
}

/// The server's side of one consult that starts in a minute.
class FakeServer {
  FakeServer({this.mode = 'video', this.consented = true});

  final String mode;
  bool consented;
  String status = 'booked';
  bool recordingAsked = false;
  bool recordingDecided = false;
  bool? recordingAllowed;
  bool signed = false;
  Map<String, dynamic>? rating;
  final messages = <Map<String, dynamic>>[]; // oldest first
  final start = DateTime.now().toUtc().add(const Duration(minutes: 1));

  bool get over => const {'note_to_sign', 'completed'}.contains(status);

  Map<String, dynamic> consult() => {
    'id': 'c1',
    'status': status,
    'mode': mode,
    'start': start.toIso8601String(),
    'end': start.add(const Duration(minutes: 30)).toIso8601String(),
    'reason': 'Headache',
    'price_kobo': 2550000,
    'doctor': {
      'id': 'd1',
      'full_name': 'Tunde Bello',
      'title': 'Dr.',
      'specialty': 'Cardiology',
    },
    'patient': {'id': 'p1', 'full_name': 'Ngozi Obi'},
    'rated': rating != null,
    'can_cancel': false,
    'can_reschedule': false,
    'join_opens_at': start
        .subtract(const Duration(minutes: 10))
        .toIso8601String(),
    'can_join': true,
    'started_at': status == 'booked' || status == 'waiting'
        ? null
        : start.toIso8601String(),
    'ended_at': over
        ? start.add(const Duration(minutes: 12)).toIso8601String()
        : null,
    'recording_asked': recordingAsked,
    'recording_allowed': recordingAllowed ?? false,
    'recording_decided': recordingDecided,
  };

  Map<String, dynamic> summary() => {
    'consult_id': 'c1',
    'patient_name': 'Ngozi Obi',
    'doctor': 'Dr. Tunde Bello',
    'folio_number': 'F-1',
    'mode': mode,
    'date': start.toIso8601String(),
    'signed_at': _inUtc(Duration.zero),
    'assessment': 'Tension headache, no warning signs.',
    'plan': 'Rest, fluids and simple pain relief.',
    'icd10_codes': ['G44.2'],
    'advice': ['Drink 2 litres of water a day'],
    'follow_up': 'Book again if it lasts more than a week.',
    'warning_signs': 'Go to hospital if you get a stiff neck or fever.',
    'prescriptions': [
      {
        'id': 'rx1',
        'code': 'RX-48K2',
        'status': 'active',
        'valid_until': _inUtc(const Duration(days: 30)),
        'items': [
          {
            'drug_name': 'Paracetamol 500mg',
            'dose': '2 tablets',
            'frequency': 'every 6 hours',
            'duration_days': 3,
            'quantity': 24,
            'instructions': null,
          },
        ],
      },
    ],
    'escalation': null,
  };

  late final client = MockClient((r) async {
    final route = '${r.method} ${r.url.path}';
    switch (route) {
      case 'GET /v1/me':
        return _json({
          'id': 'u1',
          'role': 'patient',
          'status': 'active',
          'phone': '+2348035550142',
          'language': 'en',
          'totp_enabled': false,
          'patient': {'navid_id': 'NV-7K2Q9', 'full_name': 'Ngozi Obi'},
        });
      case 'GET /v1/doctors':
        return _json({'doctors': <Object>[], 'next_cursor': null});
      case 'GET /v1/consults':
        final upcoming = r.url.queryParameters['scope'] == 'upcoming';
        return _json({
          'consults': [if (upcoming != over) consult()],
          'next_cursor': null,
        });
      case 'GET /v1/payments':
        return _json({'payments': <Object>[]});
      case 'GET /v1/consents/current':
        if (!consented) return _error(404, 'no_consent', 'No consent yet.');
        return _json(_consent());
      case 'POST /v1/consents':
        consented = true;
        return _json(_consent(), 201);
      case 'POST /v1/consults/c1/join':
        if (!consented) {
          return _error(409, 'consent_needed', 'Agree to care first.');
        }
        if (over) return _error(409, 'ended', 'This consult has ended.');
        if (status == 'booked') status = 'waiting';
        return _json({
          'consult': consult(),
          'call': status == 'in_progress' && mode != 'chat'
              ? {
                  'url': 'wss://video.test',
                  'room': 'consult-c1',
                  'token': 'tok',
                  'expires_at': _inUtc(const Duration(hours: 1)),
                }
              : null,
        });
      case 'GET /v1/consults/c1':
        return _json(consult());
      case 'POST /v1/consults/c1/recording':
        recordingDecided = true;
        recordingAllowed = (jsonDecode(r.body) as Map)['allow'] as bool;
        return _json(consult());
      case 'GET /v1/consults/c1/summary':
        if (!signed) {
          return _error(404, 'summary_not_ready', 'Not signed yet.');
        }
        return _json(summary());
      case 'POST /v1/consults/c1/rating':
        if (status != 'completed') {
          return _error(409, 'cannot_rate', 'Wait for the summary.');
        }
        rating = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('', 204);
      case 'POST /v1/consults/c1/conversation':
        return _json({
          'id': 'cv1',
          'doctor_name': 'Dr. Tunde Bello',
          'can_send': true,
          'unread': 0,
        });
      case 'GET /v1/conversations/cv1/messages':
        return _json({'messages': messages.reversed.toList()});
      case 'POST /v1/conversations/cv1/messages':
        final body = jsonDecode(r.body) as Map;
        final m = _message(
          body['body'] as String,
          mine: true,
          clientId: body['client_id'] as String,
        );
        messages.add(m);
        return _json(m, 201);
      case 'POST /v1/conversations/cv1/read':
        return http.Response('', 204);
    }
    return _error(404, 'not_found', 'No route $route');
  });

  Map<String, dynamic> _message(
    String body, {
    required bool mine,
    String? clientId,
  }) => {
    'id': 'm${messages.length + 1}',
    'sender_id': mine ? 'u1' : 'd1',
    'mine': mine,
    'client_id': ?clientId,
    'body': body,
    'file_id': null,
    'created_at': _inUtc(Duration.zero),
  };

  void doctorSays(String body) => messages.add(_message(body, mine: false));

  Map<String, dynamic> _consent() => {
    'id': 'k1',
    'current': true,
    'record_consults': false,
    'ai_notes': false,
    'share_with_gp': false,
    'help_research': false,
    'accepted_at': _inUtc(Duration.zero),
  };
}

void main() {
  Future<void> phoneSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<AppState> signedIn(FakeServer server, FakeCallSession call) async {
    final state = AppState(
      api: NavidApi(
        baseUrl: Uri.parse('http://api.test'),
        tokens: MemoryTokenStore(
          Tokens.fromJson({
            'access_token': 'a1',
            'access_expires_at': _inUtc(const Duration(minutes: 15)),
            'refresh_token': 'r1',
            'refresh_expires_at': _inUtc(const Duration(days: 30)),
          }),
        ),
        httpClient: server.client,
      ),
      callSession: () => call,
    );
    await state.restoreSession();
    await pumpEventQueue();
    return state;
  }

  /// Short polls so a test can step through them with pump().
  Widget app(AppState state, String at) => NavidApp(
    state: state,
    initialLocation: at,
    livePoll: const Duration(milliseconds: 200),
  );

  Future<void> step(WidgetTester tester, [int times = 3]) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  /// Polling screens keep timers going; leave them before the test ends.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('live: waiting room, call, ended by the doctor, summary, rate', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = FakeServer();
    final call = FakeCallSession();
    final state = await tester.runAsync(() => signedIn(server, call));
    expect(state!.booking?.consultId, 'c1');

    await tester.pumpWidget(app(state, '/waiting'));
    await step(tester);
    expect(server.status, 'waiting');
    expect(find.text('Connection good'), findsOneWidget);
    expect(find.text('Will let you in shortly'), findsOneWidget);
    expect(find.textContaining('Camera preview'), findsNothing);

    // The doctor lets the patient in.
    server.status = 'in_progress';
    await step(tester);
    expect(find.text('Ready for you'), findsOneWidget);
    await tester.tap(find.text('Join video call'));
    await step(tester);
    expect(call.joined?.token, 'tok');
    expect(call.joinedWithVideo, isTrue);
    expect(find.byTooltip('Leave call'), findsOneWidget);

    // The doctor asks to record; the patient says no.
    server.recordingAsked = true;
    await step(tester);
    expect(
      find.text('Dr. Bello would like to record this consult'),
      findsOneWidget,
    );
    await tester.tap(find.text('Don’t allow'));
    await step(tester);
    expect(server.recordingDecided, isTrue);
    expect(server.recordingAllowed, isFalse);

    // In-call chat goes through the server.
    server.doctorSays('Hello Ngozi');
    await step(tester, 6);
    expect(find.bySemanticsLabel('Chat, 1 new'), findsOneWidget);

    // The doctor ends the call: on to the summary, still being written.
    server.status = 'note_to_sign';
    await step(tester);
    expect(call.left, isTrue);
    expect(state.booking, isNull);
    expect(
      find.text('Dr. Tunde Bello is writing your summary'),
      findsOneWidget,
    );

    server
      ..signed = true
      ..status = 'completed';
    await tester.tap(find.text('Check again'));
    await step(tester);
    expect(find.text('Tension headache, no warning signs.'), findsOneWidget);
    expect(find.text('Paracetamol 500mg'), findsOneWidget);
    expect(find.textContaining('RX-48K2'), findsOneWidget);

    await tester.tap(find.byTooltip('4 stars'));
    await step(tester);
    await tester.tap(find.text('On time'));
    await tester.pump();
    await tester.tap(find.text('Send rating'));
    await step(tester);
    expect(server.rating, {'stars': 4, 'comment': 'On time'});
    expect(find.text('Thanks, Ngozi'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('live: no consent on file goes to the consent screen first', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = FakeServer(consented: false);
    final state = await tester.runAsync(
      () => signedIn(server, FakeCallSession()),
    );
    await tester.pumpWidget(app(state!, '/waiting'));
    await step(tester);
    expect(find.text('Before your consult'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Read the full consent form'),
      300,
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Agree & join waiting room'));
    await step(tester);
    expect(server.consented, isTrue);
    expect(find.text('Waiting room'), findsOneWidget);
    expect(server.status, 'waiting');
    await finish(tester);
  });

  testWidgets('live: chat consult sends and receives messages', (tester) async {
    await phoneSize(tester);
    final server = FakeServer(mode: 'chat')..status = 'in_progress';
    final state = await tester.runAsync(
      () => signedIn(server, FakeCallSession()),
    );
    await tester.pumpWidget(app(state!, '/call'));
    server.doctorSays('Hi, what brings you in?');
    await step(tester, 6);
    expect(find.text('Hi, what brings you in?'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'A headache');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await step(tester);
    expect(server.messages.last['body'], 'A headache');
    expect(find.text('A headache'), findsOneWidget);
    await finish(tester);
  });
}
