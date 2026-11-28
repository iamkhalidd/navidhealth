import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';
import 'package:navid_patient/app/state.dart';
import 'package:navid_patient/data/demo_data.dart';
import 'package:navid_patient/data/from_api.dart';
import 'package:navid_patient/main.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

String _inUtc(Duration d) => DateTime.now().toUtc().add(d).toIso8601String();

Map<String, dynamic> _tokens() => {
  'access_token': 'a1',
  'access_expires_at': _inUtc(const Duration(minutes: 15)),
  'refresh_token': 'r1',
  'refresh_expires_at': _inUtc(const Duration(days: 30)),
};

/// Two days out, on the hour, so it is a free slot inside the next week.
final _start = () {
  final t = DateTime.now().toUtc().add(const Duration(days: 2));
  return DateTime.utc(t.year, t.month, t.day, 9);
}();

Map<String, dynamic> _consult(String status) => {
  'id': 'c1',
  'status': status,
  'mode': 'video',
  'start': _start.toIso8601String(),
  'end': _start.add(const Duration(minutes: 30)).toIso8601String(),
  'hold_expires_at': status == 'held'
      ? _inUtc(const Duration(minutes: 5))
      : null,
  'reason': 'Chest tightness',
  'price_kobo': 2550000,
  'doctor': {
    'id': 'd1',
    'full_name': 'Tunde Bello',
    'title': 'Dr.',
    'specialty': 'Cardiology',
  },
  'patient': {'id': 'p1', 'full_name': 'Ngozi Obi'},
  'rated': false,
  'can_cancel': true,
  'can_reschedule': true,
  'join_opens_at': _start.toIso8601String(),
  'can_join': false,
};

Map<String, dynamic> _payment(String status) => {
  'id': 'pay1',
  'consult_id': 'c1',
  'reference': 'NVD-ABC123',
  'method': 'card',
  'status': status,
  'amount_kobo': 2550000,
  'access_code': 'fake_x',
  'authorization_url': null,
  'ussd_code': null,
  'ussd_bank': null,
  'paid_with': status == 'paid' ? 'Visa 4081' : null,
  'paid_at': status == 'paid' ? _inUtc(Duration.zero) : null,
  'failure_reason': null,
  'consult_status': status == 'paid' ? 'booked' : 'held',
  'pay_by': _inUtc(const Duration(minutes: 30)),
  'created_at': _inUtc(Duration.zero),
};

const _receipt = {
  'reference': 'NVD-ABC123',
  'paid_at': '2026-11-27T10:01:00Z',
  'method': 'card',
  'paid_with': 'Visa 4081',
  'patient_name': 'Ngozi Obi',
  'navid_id': 'NV-7K2Q9',
  'doctor_name': 'Dr. Tunde Bello',
  'specialty': 'Cardiology',
  'mode': 'video',
  'starts_at': '2026-11-30T09:00:00Z',
  'consult_fee_kobo': 2500000,
  'service_fee_kobo': 50000,
  'vat_kobo': 3488,
  'total_kobo': 2550000,
  'refunded_kobo': 0,
  'refund_pending_kobo': 0,
  'status': 'paid',
  'processed_by': 'Paystack',
};

/// A stand-in for the Navid API with one patient and one doctor.
MockClient _fakeApi(
  List<String> phonesTexted, {
  bool doctorsDown = false,
  String name = 'Ngozi Obi',
  bool paid = false,
}) => MockClient((r) async {
  switch ('${r.method} ${r.url.path}') {
    case 'PATCH /v1/me':
      name = (jsonDecode(r.body) as Map)['full_name'] as String;
    case 'GET /v1/doctors/d1/slots':
      return _json({
        'slots': [
          {
            'start': _start.toIso8601String(),
            'end': _start.add(const Duration(minutes: 30)).toIso8601String(),
          },
        ],
      });
    case 'POST /v1/consults':
      return _json(_consult('held'), 201);
    case 'GET /v1/consults':
      return _json({
        'consults': [if (paid) _consult('booked')],
        'next_cursor': null,
      });
    case 'POST /v1/consults/c1/payments':
      return _json(_payment('pending'), 201);
    case 'GET /v1/payments/pay1':
      // The first check finds the money, so no poll is left waiting.
      paid = true;
      return _json(_payment('paid'));
    case 'GET /v1/payments':
      return _json({
        'payments': [if (paid) _payment('paid')],
      });
    case 'GET /v1/payments/pay1/receipt':
      return _json(_receipt);
  }
  switch (r.url.path) {
    case '/v1/auth/otp':
      final phone = (jsonDecode(r.body) as Map)['phone'] as String;
      phonesTexted.add(phone);
      return _json({'phone': phone, 'expires_in': 300, 'resend_in': 60});
    case '/v1/auth/otp/verify':
      if ((jsonDecode(r.body) as Map)['code'] != '482913') {
        return _json({
          'error': {
            'code': 'bad_code',
            'message': "That code didn't match. Try again.",
          },
        }, 400);
      }
      return _json({..._tokens(), 'new_user': false});
    case '/v1/auth/logout':
      return http.Response('', 204);
    case '/v1/me':
      return _json({
        'id': 'u1',
        'role': 'patient',
        'status': 'active',
        'phone': '+2348035550142',
        'language': 'en',
        'totp_enabled': false,
        'patient': {'navid_id': 'NV-7K2Q9', 'full_name': name},
      });
    case '/v1/doctors':
      if (doctorsDown) throw http.ClientException('down');
      return _json({
        'doctors': [
          {
            'id': 'd1',
            'full_name': 'Tunde Bello',
            'title': 'Dr.',
            'specialty': 'Cardiology',
            'years': 12,
            'languages': ['en', 'yo'],
            'modes': ['video', 'chat'],
            'rating': 4.9,
            'rating_count': 320,
            'available_now': true,
            'prices': [
              {
                'mode': 'video',
                'consult_fee_kobo': 2500000,
                'service_fee_kobo': 50000,
                'total_kobo': 2550000,
              },
            ],
          },
        ],
        'next_cursor': null,
      });
  }
  return _json({}, 404);
});

void main() {
  Future<void> phoneSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AppState liveState(
    List<String> texted, {
    bool doctorsDown = false,
    String name = 'Ngozi Obi',
    bool paid = false,
    bool saved = false,
  }) => AppState(
    api: NavidApi(
      baseUrl: Uri.parse('http://api.test'),
      // A session saved on the phone, for tests that start signed in.
      tokens: saved ? MemoryTokenStore(Tokens.fromJson(_tokens())) : null,
      httpClient: _fakeApi(
        texted,
        doctorsDown: doctorsDown,
        name: name,
        paid: paid,
      ),
    ),
  );

  testWidgets('live: sign in by SMS code', (tester) async {
    await phoneSize(tester);
    final texted = <String>[];
    final state = liveState(texted);
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/sign-in'),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '0803 555 0142');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(texted, ['+2348035550142']);
    expect(find.text("Didn't get it? Resend in 1:00"), findsOneWidget);
    expect(find.textContaining('Demo:'), findsNothing);

    await tester.enterText(find.byType(TextField), '111111');
    await tester.pumpAndSettle();
    expect(find.text("That code didn't match. Try again."), findsOneWidget);
    expect(find.text('Enter your code'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '482913');
    await tester.pumpAndSettle();
    expect(state.signedIn, isTrue);
    expect(find.text('Ngozi Obi'), findsOneWidget);
    // No made-up consult on a real account.
    expect(find.text('Join waiting room'), findsNothing);
  });

  testWidgets('live: doctor list from the API', (tester) async {
    await phoneSize(tester);
    final state = liveState([])..signIn('+2348035550142');
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/doctors'),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 doctor'), findsOneWidget);
    expect(find.text('Dr. Tunde Bello'), findsOneWidget);
    expect(find.text('Dr. Sarah Lin'), findsNothing);
  });

  testWidgets('live: doctor list offline offers try again', (tester) async {
    await phoneSize(tester);
    final state = liveState([], doctorsDown: true)..signIn('+2348035550142');
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/doctors'),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load doctors"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('live: a new patient is asked for their name', (tester) async {
    await phoneSize(tester);
    final state = liveState([], name: '');
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/sign-in'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0803 555 0142');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '482913');
    await tester.pumpAndSettle();

    expect(find.text('What’s your name?'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your full name.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '  Chidi   Eze ');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(state.patientFullName, 'Chidi Eze');
    expect(find.text('Chidi Eze'), findsOneWidget);
  });

  test('live: slots, hold, pay and receipt', () async {
    final state = liveState([], saved: true);
    await state.restoreSession();
    await pumpEventQueue(); // Lets the directory load.
    final doctor = state.doctorById('d1')!;
    expect(consultFee(doctor, ConsultMode.video), 25000);

    final days = await state.loadSlots('d1', ConsultMode.video);
    final day = days.firstWhere((d) => d.starts.isNotEmpty);
    final time = day.times!.single;
    expect(day.starts[time], _start);

    await state.holdSlot(
      Booking(
        doctor: doctor,
        mode: ConsultMode.video,
        day: day,
        slot: time,
        reason: 'Chest tightness',
        start: day.starts[time],
      ),
    );
    final held = state.booking!;
    expect(held.consultId, 'c1');
    expect(held.holdUntil, isNotNull);
    expect(held.total, 25500);
    expect(held.payment, isNull);

    final p = await state.startPayment(PayMethod.card);
    expect(p.isPending, isTrue);
    final done = await state.waitForPayment(p.id);
    expect(done.isPaid, isTrue);
    expect(state.booking!.payment!.reference, 'NVD-ABC123');

    final r = (await state.loadReceipt())!;
    expect(r.totalKobo, 2550000);
    expect(dateLabel(r.paidAt), '27 Nov 2026');
  });

  testWidgets('live: receipt screen shows the server receipt', (tester) async {
    await phoneSize(tester);
    final state = liveState([], paid: true, saved: true);
    await state.restoreSession();
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/receipt'),
    );
    await tester.pumpAndSettle();
    expect(find.text('NVD-ABC123'), findsOneWidget);
    expect(find.text('Ngozi Obi · NV-7K2Q9'), findsOneWidget);
    expect(find.text('Visa 4081'), findsOneWidget);
    expect(find.text('Paystack'), findsOneWidget);
    // ₦465 + ₦35 VAT = the ₦500 service fee.
    expect(find.text('₦465'), findsOneWidget);
    expect(find.text('₦35'), findsOneWidget);
    expect(find.text('Earlier payments'), findsNothing);
  });

  testWidgets('live: receipt with nothing paid', (tester) async {
    await phoneSize(tester);
    final state = liveState([], saved: true);
    await state.restoreSession();
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/receipt'),
    );
    await tester.pumpAndSettle();
    expect(find.text('No payments yet'), findsOneWidget);
  });
}
