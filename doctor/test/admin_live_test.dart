import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';
import 'package:navid_doctor/app/state.dart';
import 'package:navid_doctor/main_admin.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

String _inUtc(Duration d) => DateTime.now().toUtc().add(d).toIso8601String();

/// A small stand-in for the admin side of the Navid API.
class AdminServer {
  AdminServer({this.role = 'admin', this.totpOn = false});
  final String role;
  bool totpOn;
  final calls = <String>[];
  Map<String, dynamic>? review;

  late final client = MockClient((r) async {
    final route = '${r.method} ${r.url.path}';
    calls.add(route);
    final body = r.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(r.body) as Map<String, dynamic>;
    switch (route) {
      case 'POST /v1/auth/login':
        return _json({
          'challenge_id': 'c1',
          'method': totpOn ? 'totp' : 'sms',
          'phone_hint': '•••• 0142',
          'expires_in': 300,
        });
      case 'POST /v1/auth/2fa':
        return _json({
          'access_token': 'a1',
          'access_expires_at': _inUtc(const Duration(minutes: 15)),
          'refresh_token': 'r1',
          'refresh_expires_at': _inUtc(const Duration(days: 30)),
        });
      case 'GET /v1/me':
        return _json({
          'id': 'u1',
          'role': role,
          'status': 'active',
          'email': 'ops@navid.test',
          'display_name': 'Ops Lead',
          'totp_enabled': totpOn,
        });
      case 'POST /v1/me/totp':
        return _json({
          'secret': 'JBSWY3DPEHPK3PXP',
          'otpauth_url': 'otpauth://totp/Navid:ops?secret=JBSWY3DPEHPK3PXP',
        });
      case 'POST /v1/me/totp/confirm':
        totpOn = true;
        return _json({'ok': true});
      case 'POST /v1/auth/logout':
        return _json({'ok': true});
      case 'GET /v1/admin/overview':
        return _json({
          'period': r.url.queryParameters['period'],
          'kpis': [
            {
              'key': 'completed_consults',
              'label': 'Completed consults',
              'display': '7',
              'target': 'Goal: up each week',
              'on_track': null,
            },
          ],
          'funnel': [
            {'step': 'Picked a time', 'count': 10},
            {'step': 'Paid', 'count': 8},
            {'step': 'Joined the call', 'count': 7},
            {'step': 'Completed', 'count': 7},
          ],
          'biggest_drop': 1,
          'queues': [
            {
              'key': 'applicants',
              'label': 'Doctor applications',
              'count': 1,
              'route': '/admin/doctors',
            },
          ],
        });
      case 'GET /v1/admin/doctors':
        return _json({
          'checks': [
            {'key': 'mdcn_register', 'label': 'On the MDCN register'},
            {'key': 'licence_in_date', 'label': 'Licence in date'},
          ],
          'applicants': [
            {
              'id': 'd1',
              'name': 'Dr. Tunde Bello',
              'specialty': 'Paediatrics',
              'folio_number': 'MDCN/R/1234',
              'years': 6,
              'status': 'applied',
              'applied_at': _inUtc(const Duration(hours: -5)),
              'checks': const {},
              'approvals': 0,
              'approvals_needed': 2,
              'you_approved': false,
            },
          ],
        });
      case 'POST /v1/admin/doctors/d1/review':
        review = body;
        return _json({
          'status': 'applied',
          'approvals': 1,
          'approvals_needed': 2,
          'message': 'Approved. A second admin must approve too.',
        });
    }
    return _json({
      'error': {'code': 'not_found', 'message': 'No route $route'},
    }, 404);
  });
}

void main() {
  NavidApi apiFor(AdminServer server) => NavidApi(
    baseUrl: Uri.parse('http://api.test'),
    tokens: MemoryTokenStore(),
    httpClient: server.client,
  );

  Future<void> desktop(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> step(WidgetTester tester, [int times = 4]) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  testWidgets('live admin: sign-in, SMS code, authenticator setup, overview', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer();
    final state = DoctorState(api: apiFor(server), adminApp: true);
    await tester.pumpWidget(NavidAdminApp(state: state));
    await step(tester);
    expect(find.text('Admin sign in'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Work email'),
      'ops@navid.test',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'secret-pass',
    );
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await step(tester);
    expect(find.textContaining('by SMS to •••• 0142'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify'));
    await step(tester);
    expect(find.text('Set up your authenticator'), findsOneWidget);
    expect(find.text('JBSW Y3DP EHPK 3PXP'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '654321');
    await tester.pump();
    await tester.tap(find.text('Turn on and continue'));
    await step(tester, 8);
    expect(server.totpOn, isTrue);
    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Ops Lead'), findsOneWidget);
    expect(find.text('7'), findsWidgets);
    expect(find.text('Doctor applications'), findsOneWidget);
    expect(server.calls, contains('GET /v1/admin/overview'));
  });

  testWidgets('live admin: a doctor account is turned away', (tester) async {
    await desktop(tester);
    final server = AdminServer(role: 'doctor', totpOn: true);
    final state = DoctorState(api: apiFor(server), adminApp: true);
    await tester.pumpWidget(NavidAdminApp(state: state));
    await step(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Work email'),
      'dr@navid.test',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await step(tester);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify'));
    await step(tester);
    expect(
      find.text('This account is not a Navid admin account.'),
      findsOneWidget,
    );
    expect(state.signedIn, isFalse);
  });

  testWidgets('live admin: mark checks, then approve', (tester) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = DoctorState(api: apiFor(server), adminApp: true);
    final c = await state.startLogin('ops@navid.test', 'pw');
    await state.finishLogin(c.id, '123456');
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/doctors'),
    );
    await step(tester);
    expect(find.text('Dr. Tunde Bello'), findsWidgets);
    expect(find.text('To review'), findsOneWidget);

    final approve = find.widgetWithText(FilledButton, 'Approve');
    expect(tester.widget<FilledButton>(approve).onPressed, isNull);
    await tester.tap(find.byTooltip('On the MDCN register: passed'));
    await tester.tap(find.byTooltip('Licence in date: passed'));
    await tester.pump();
    expect(tester.widget<FilledButton>(approve).onPressed, isNotNull);

    await tester.tap(approve);
    await step(tester);
    expect(server.review?['decision'], 'approved');
    expect(server.review?['checks'], {
      'mdcn_register': true,
      'licence_in_date': true,
    });
    expect(
      find.text('Approved. A second admin must approve too.'),
      findsOneWidget,
    );
  });
}
