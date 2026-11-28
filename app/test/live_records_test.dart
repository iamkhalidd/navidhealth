import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';
import 'package:navid_patient/app/state.dart';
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

/// The server's side of the patient's records.
class RecordsServer {
  final calls = <String>[];
  final messages = <Map<String, dynamic>>[]; // oldest first
  bool notificationsRead = false;
  bool sentInvitePending = true;
  bool taken = false;
  String exportStatus = '';
  String deletion = 'active';
  bool codeSent = false;

  Map<String, dynamic> _deletion() => {
    'status': deletion,
    'close_on': deletion == 'deletion_pending'
        ? _inUtc(const Duration(days: 30))
        : null,
    'upcoming_visits': [
      {'name': 'Dr. Tunde Bello'},
    ],
    'children_closing': <Object>[],
    'we_keep': ['Signed notes'],
    'we_remove': ['Messages'],
  };

  Map<String, dynamic> _export() => {
    'id': 'x1',
    'format': 'pdf',
    'status': exportStatus,
    'size_bytes': exportStatus == 'ready' ? 2 * 1024 * 1024 : null,
    'created_at': _inUtc(Duration.zero),
    'expires_at': null,
  };

  late final client = MockClient((r) async {
    final route = '${r.method} ${r.url.path}';
    calls.add(route);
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
        return _json({'consults': <Object>[], 'next_cursor': null});
      case 'GET /v1/payments':
        return _json({'payments': <Object>[]});
      case 'GET /v1/consents/current':
        return _error(404, 'no_consent', 'No consent yet.');
      case 'GET /v1/notifications':
        return _json({
          'notifications': [
            {
              'id': 'n1',
              'kind': 'lab',
              'title': 'Your lab results are ready',
              'body': 'Full blood count from Synlab Lekki.',
              'route': '/health/labs',
              'read': notificationsRead,
              'created_at': _inUtc(const Duration(minutes: -5)),
            },
          ],
          'unread': notificationsRead ? 0 : 1,
          'next_cursor': null,
        });
      case 'POST /v1/notifications/read-all':
        notificationsRead = true;
        return http.Response('', 204);
      case 'GET /v1/conversations':
        return _json({
          'conversations': [
            {
              'id': 'cv1',
              'doctor_id': 'd1',
              'doctor_name': 'Dr. Tunde Bello',
              'last_message': null,
              'last_message_at': null,
              'unread': 0,
              'can_send': true,
            },
          ],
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
      case 'GET /v1/health':
        return _json({
          'allergies': <Object>[],
          'conditions': <Object>[],
          'latest_vitals': [
            {
              'kind': 'heart_rate',
              'value': 72,
              'unit': 'bpm',
              'measured_at': _inUtc(const Duration(days: -1)),
            },
          ],
          'counts': {'visits': 1, 'prescriptions': 1, 'lab_results': 1},
          'profile': {'blood_group': 'O+'},
        });
      case 'GET /v1/health/today-meds':
        return _json({
          'medicines': [
            {
              'item_id': 'i1',
              'drug_name': 'Amlodipine 5mg',
              'dose': '1 tablet',
              'frequency': 'once a day',
              'doctor_name': 'Dr. Tunde Bello',
              'day': 3,
              'days': 30,
              'taken': taken,
            },
          ],
        });
      case 'PUT /v1/health/today-meds/i1':
        taken = true;
        return http.Response('', 204);
      case 'DELETE /v1/health/today-meds/i1':
        taken = false;
        return http.Response('', 204);
      case 'GET /v1/health/labs':
        return _json({
          'lab_orders': [
            {
              'id': 'l1',
              'code': 'LAB-9Q2',
              'lab': {'name': 'Synlab', 'area': 'Lekki'},
              'tests': [
                {'name': 'Full blood count', 'fasting': false},
              ],
              'urgent': false,
              'doctor_name': 'Dr. Tunde Bello',
              'status': 'ready',
              'created_at': _inUtc(const Duration(days: -3)),
              'result': {
                'summary': 'All counts in the normal range.',
                'abnormal': false,
                'critical': false,
                'released_at': _inUtc(const Duration(days: -1)),
              },
            },
          ],
        });
      case 'GET /v1/me/family':
        return _json({
          'members': [
            {
              'patient_id': 'p2',
              'full_name': 'Chidi Obi',
              'relation': 'child',
              'age': 7,
              'has_own_account': false,
              'since': _inUtc(const Duration(days: -90)),
            },
          ],
          'invites_sent': [
            if (sentInvitePending)
              {
                'id': 'i2',
                'full_name': 'Emeka Obi',
                'relation': 'parent',
                'status': 'pending',
                'expires_at': _inUtc(const Duration(days: 6)),
              },
          ],
          'invites_received': [
            {
              'id': 'i3',
              'full_name': 'Ngozi Obi',
              'relation': 'parent',
              'from': 'Ada Obi',
              'status': 'pending',
              'expires_at': _inUtc(const Duration(days: 6)),
            },
          ],
          'carers': <Object>[],
        });
      case 'POST /v1/me/family/invites/i2/cancel':
        sentInvitePending = false;
        return http.Response('', 204);
      case 'GET /v1/me/access-log':
        return _json({
          'entries': [
            {
              'at': _inUtc(const Duration(hours: -2)),
              'who': 'Dr. Tunde Bello',
              'role': 'doctor',
              'detail': 'Opened your chart',
              'what': 'chart',
              'action': 'view',
              'is_you': false,
            },
            {
              'at': _inUtc(const Duration(hours: -1)),
              'who': 'Ngozi Obi',
              'role': 'patient',
              'detail': 'You opened your chart',
              'what': 'chart',
              'action': 'view',
              'is_you': true,
            },
          ],
          'next': '',
        });
      case 'GET /v1/me/exports':
        return _json({
          'exports': [if (exportStatus.isNotEmpty) _export()],
        });
      case 'POST /v1/me/exports':
        exportStatus = 'queued';
        return _json(_export(), 202);
      case 'GET /v1/me/delete':
        return _json(_deletion());
      case 'POST /v1/me/delete/code':
        codeSent = true;
        return http.Response('', 204);
      case 'POST /v1/me/delete':
        final code = (jsonDecode(r.body) as Map)['code'];
        if (code != '424242') {
          return _error(400, 'bad_code', 'That code is not right.');
        }
        deletion = 'deletion_pending';
        return _json(_deletion());
      case 'POST /v1/me/delete/undo':
        deletion = 'active';
        return _json(_deletion());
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
}

void main() {
  Future<void> phoneSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<AppState> signedIn(RecordsServer server) async {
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
    );
    await state.restoreSession();
    await pumpEventQueue();
    return state;
  }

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

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('live: notifications load and mark all read', (tester) async {
    await phoneSize(tester);
    final server = RecordsServer();
    final state = await tester.runAsync(() => signedIn(server));
    expect(state!.notifications.single.route, '/health?tab=labs');

    await tester.pumpWidget(app(state, '/notifications'));
    await step(tester);
    expect(find.text('Your lab results are ready'), findsOneWidget);
    expect(find.text('Unread · 1'), findsOneWidget);

    await tester.tap(find.text('Mark all read'));
    await step(tester);
    expect(server.notificationsRead, isTrue);
    expect(state.notifications.single.unread, isFalse);
    await finish(tester);
  });

  testWidgets('live: chat opens the conversation, sends and receives', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = RecordsServer()..doctorSays('How is the cough?');
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(app(state!, '/chat'));
    await step(tester, 6);
    expect(find.text('How is the cough?'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Much better');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await step(tester);
    expect(server.messages.last['body'], 'Much better');
    expect(find.text('Much better'), findsOneWidget);
    expect(server.calls, contains('POST /v1/conversations/cv1/read'));
    await finish(tester);
  });

  testWidgets('live: health shows medicines and labs, ticks a dose', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = RecordsServer();
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(app(state!, '/health'));
    await step(tester);
    expect(state.chart?.bloodGroup, 'O+');

    await tester.tap(find.text('Prescriptions'));
    await step(tester);
    expect(find.text('Amlodipine 5mg'), findsOneWidget);
    await tester.tap(find.text('Taken today'));
    await step(tester);
    expect(server.taken, isTrue);
    expect(state.meds!.single.taken, isTrue);

    await tester.tap(find.text('Labs'));
    await step(tester);
    expect(
      find.textContaining('All counts in the normal range.'),
      findsOneWidget,
    );
    await finish(tester);
  });

  testWidgets('live: family lists members and invites, cancels one', (
    tester,
  ) async {
    await phoneSize(tester);
    final server = RecordsServer();
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(app(state!, '/family'));
    await step(tester);
    expect(find.text('Ada Obi wants to add you'), findsOneWidget);
    expect(find.text('Chidi Obi'), findsOneWidget);
    expect(find.text('Emeka Obi'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await step(tester);
    expect(server.sentInvitePending, isFalse);
    expect(find.text('Emeka Obi'), findsNothing);
    await finish(tester);
  });

  testWidgets('live: privacy shows who opened the record', (tester) async {
    await phoneSize(tester);
    final server = RecordsServer();
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(app(state!, '/privacy'));
    await step(tester);
    await tester.scrollUntilVisible(find.text('Opened your chart'), 300);
    expect(find.text('Dr. Tunde Bello'), findsOneWidget);
    expect(find.text('You opened your chart'), findsNothing);
    await finish(tester);
  });

  testWidgets('live: export asks the server for a file', (tester) async {
    await phoneSize(tester);
    final server = RecordsServer();
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(app(state!, '/export'));
    await step(tester);
    await tester.tap(find.text('Prepare my file'));
    await step(tester);
    expect(find.text('We’re putting it together'), findsOneWidget);

    server.exportStatus = 'ready';
    await tester.tap(find.text('Check again'));
    await step(tester);
    expect(find.text('Ngozi-Obi-records.pdf'), findsOneWidget);
    expect(find.text('Ready · 2.0 MB'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('live: delete account with a code, then undo', (tester) async {
    await phoneSize(tester);
    final server = RecordsServer();
    final state = await tester.runAsync(() => signedIn(server));
    await tester.pumpWidget(app(state!, '/delete'));
    await step(tester);
    expect(find.text('1 booking will be cancelled'), findsOneWidget);
    expect(find.text('Fill code (demo)'), findsNothing);

    await tester.tap(find.text('Continue'));
    await step(tester);
    expect(server.codeSent, isTrue);

    await tester.enterText(find.byType(TextField), '111111');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete my account'));
    await step(tester);
    expect(find.text('That code is not right.'), findsOneWidget);
    expect(server.deletion, 'active');

    await tester.enterText(find.byType(TextField), '424242');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete my account'));
    await step(tester);
    expect(server.deletion, 'deletion_pending');
    expect(state.deletionPending, isTrue);
    expect(find.textContaining('Your account closes on'), findsOneWidget);

    await tester.tap(find.text('Undo, keep my account'));
    await step(tester);
    expect(server.deletion, 'active');
    expect(state.deletionPending, isFalse);
    await finish(tester);
  });
}
