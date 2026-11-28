import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navid_api/navid_api.dart';
import 'package:test/test.dart';

Map<String, dynamic> tokens(String access, {Duration life = const Duration(minutes: 15)}) => {
  'access_token': access,
  'access_expires_at': DateTime.now().toUtc().add(life).toIso8601String(),
  'refresh_token': 'refresh-$access',
  'refresh_expires_at': DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String(),
};

http.Response json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final base = Uri.parse('http://api.test');

  test('patient sign-in keeps the tokens and sends them', () async {
    final seen = <String>[];
    final store = MemoryTokenStore();
    final api = NavidApi(
      baseUrl: base,
      tokens: store,
      platform: 'android',
      httpClient: MockClient((r) async {
        seen.add('${r.method} ${r.url.path} ${r.headers['authorization'] ?? '-'}');
        switch (r.url.path) {
          case '/v1/auth/otp':
            return json({'phone': '+2348035550142', 'expires_in': 300, 'resend_in': 60});
          case '/v1/auth/otp/verify':
            final b = jsonDecode(r.body) as Map;
            expect(b['platform'], 'android');
            expect(b.containsKey('device_name'), isFalse);
            if (b['code'] == '000000') {
              return json({
                'error': {'code': 'bad_code', 'message': "That code didn't match."},
              }, 400);
            }
            return json({...tokens('a1'), 'new_user': true});
          case '/v1/me':
            return json({
              'id': 'u1',
              'role': 'patient',
              'status': 'active',
              'phone': '+2348035550142',
              'email': null,
              'language': 'en',
              'totp_enabled': false,
              'patient': {
                'navid_id': 'NV-7K2Q9',
                'full_name': 'Amara Okafor',
                'date_of_birth': null,
                'sex': null,
                'blood_group': null,
              },
            });
        }
        return json({}, 404);
      }),
    );
    final sent = await api.requestCode('0803 555 0142');
    expect(sent.resendIn, const Duration(seconds: 60));
    await expectLater(
      api.verifyCode('+2348035550142', '000000'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'bad_code')
            .having((e) => e.status, 'status', 400),
      ),
    );
    expect(await api.verifyCode('+2348035550142', '123456'), isTrue);
    expect((await store.read())!.accessToken, 'a1');
    final me = await api.me();
    expect(me.patient!.fullName, 'Amara Okafor');
    expect(seen.last, 'GET /v1/me Bearer a1');
  });

  test('a 401 renews the session once and retries', () async {
    var refreshes = 0;
    final api = NavidApi(
      baseUrl: base,
      tokens: MemoryTokenStore(Tokens.fromJson(tokens('old'))),
      httpClient: MockClient((r) async {
        if (r.url.path == '/v1/auth/refresh') {
          refreshes++;
          expect((jsonDecode(r.body) as Map)['refresh_token'], 'refresh-old');
          return json(tokens('new'));
        }
        if (r.headers['authorization'] == 'Bearer old') {
          return json({
            'error': {'code': 'unauthorized', 'message': 'Please sign in.'},
          }, 401);
        }
        return json({'consults': [], 'next_cursor': null});
      }),
    );
    expect(await api.restore(), isTrue);
    final page = await api.consults();
    expect(page.consults, isEmpty);
    expect(refreshes, 1);
  });

  test('an ended session signs out and clears the store', () async {
    var signedOut = false;
    final store = MemoryTokenStore(Tokens.fromJson(tokens('old', life: Duration.zero)));
    final api = NavidApi(
      baseUrl: base,
      tokens: store,
      httpClient: MockClient(
        (r) async => json({
          'error': {'code': 'session_ended', 'message': 'Please sign in again.'},
        }, 401),
      ),
    )..onSignedOut = () => signedOut = true;
    await api.restore();
    await expectLater(
      api.consults(),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'signed_out')),
    );
    expect(signedOut, isTrue);
    expect(await store.read(), isNull);
  });

  test('network failures become a plain-words error', () async {
    final api = NavidApi(
      baseUrl: base,
      httpClient: MockClient((r) async => throw http.ClientException('down')),
    );
    await expectLater(
      api.doctors(),
      throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', true)),
    );
  });

  test('doctor list reads prices and leaves out empty filters', () async {
    final api = NavidApi(
      baseUrl: base,
      httpClient: MockClient((r) async {
        expect(r.url.queryParameters, {'specialty': 'Cardiology', 'available_now': 'true'});
        expect(r.headers.containsKey('authorization'), isFalse);
        return json({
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
      }),
    );
    final page = await api.doctors(specialty: 'Cardiology', availableNow: true);
    expect(page.doctors.single.displayName, 'Dr. Tunde Bello');
    expect(page.doctors.single.prices.single.totalKobo, 2550000);
  });

  test('book, pay and get the receipt', () async {
    final sent = <String, Object?>{};
    var polls = 0;
    final start = DateTime.utc(2026, 11, 30, 9);
    Map<String, dynamic> consult(String status) => {
      'id': 'c1',
      'status': status,
      'mode': 'video',
      'start': start.toIso8601String(),
      'end': start.add(const Duration(minutes: 30)).toIso8601String(),
      'hold_expires_at': status == 'held' ? '2026-11-27T10:05:00Z' : null,
      'reason': 'Chest tightness',
      'price_kobo': 2550000,
      'doctor': {'id': 'd1', 'full_name': 'Tunde Bello', 'title': 'Dr.', 'specialty': 'Cardiology'},
      'patient': {'id': 'p1', 'full_name': 'Ngozi Obi'},
      'rated': false,
      'can_cancel': true,
      'can_reschedule': true,
      'join_opens_at': start.subtract(const Duration(minutes: 10)).toIso8601String(),
      'can_join': false,
    };
    Map<String, dynamic> payment(String status) => {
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
      'paid_at': status == 'paid' ? '2026-11-27T10:01:00Z' : null,
      'failure_reason': null,
      'consult_status': status == 'paid' ? 'booked' : 'held',
      'pay_by': '2026-11-27T10:30:00Z',
      'created_at': '2026-11-27T10:00:00Z',
    };
    final api = NavidApi(
      baseUrl: base,
      tokens: MemoryTokenStore(Tokens.fromJson(tokens('a1'))),
      httpClient: MockClient((r) async {
        final key = '${r.method} ${r.url.path}';
        if (r.body.isNotEmpty) sent[key] = jsonDecode(r.body);
        switch (key) {
          case 'GET /v1/doctors/d1/slots':
            expect(r.url.queryParameters['mode'], 'video');
            expect(r.headers.containsKey('authorization'), isFalse);
            return json({
              'slots': [
                {
                  'start': start.toIso8601String(),
                  'end': start.add(const Duration(minutes: 30)).toIso8601String(),
                },
              ],
            });
          case 'POST /v1/consults':
            return json(consult('held'), 201);
          case 'POST /v1/consults/c1/payments':
            return json(payment('pending'), 201);
          case 'GET /v1/payments/pay1':
            polls++;
            return json(payment(polls > 1 ? 'paid' : 'pending'));
          case 'GET /v1/payments/pay1/receipt':
            return json({
              'reference': 'NVD-ABC123',
              'paid_at': '2026-11-27T10:01:00Z',
              'method': 'card',
              'paid_with': 'Visa 4081',
              'patient_name': 'Ngozi Obi',
              'navid_id': 'NV-7K2Q9',
              'doctor_name': 'Dr. Tunde Bello',
              'specialty': 'Cardiology',
              'mode': 'video',
              'starts_at': start.toIso8601String(),
              'consult_fee_kobo': 2500000,
              'service_fee_kobo': 50000,
              'vat_kobo': 3488,
              'total_kobo': 2550000,
              'refunded_kobo': 0,
              'refund_pending_kobo': 0,
              'status': 'paid',
              'processed_by': 'Paystack',
            });
        }
        return json({}, 404);
      }),
    );
    await api.restore();

    final slots = await api.slots('d1', mode: 'video');
    expect(slots.single.start, start);

    final held = await api.book(
      doctorId: 'd1',
      mode: 'video',
      start: start,
      reason: 'Chest tightness',
    );
    expect(held.status, 'held');
    expect(held.holdExpiresAt, isNotNull);
    expect(sent['POST /v1/consults'], {
      'doctor_id': 'd1',
      'mode': 'video',
      'start': '2026-11-30T09:00:00.000Z',
      'reason': 'Chest tightness',
      'triage': {'red_flags': []},
    });

    final p = await api.startPayment('c1', 'card');
    expect(p.isPending, isTrue);
    expect(sent['POST /v1/consults/c1/payments'], {'method': 'card'});
    expect((await api.payment('pay1')).isPaid, isFalse);
    expect((await api.payment('pay1')).isPaid, isTrue);

    final r = await api.receipt('pay1');
    expect(r.totalKobo, 2550000);
    expect(r.navidId, 'NV-7K2Q9');
  });
}
