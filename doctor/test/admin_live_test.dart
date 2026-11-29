import 'dart:convert';

import 'package:flutter/services.dart';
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

const _all = ['licence', 'superintendent', 'payout', 'test_scan'];

final _ticket = {
  'id': 't1',
  'number': 4400,
  'kind': 'refund',
  'status': 'open',
  'subject': 'Call dropped after 3 minutes',
  'who': 'Amara Okafor',
  'contact': 'Patient · +234 803 ••• 4471',
  'clinical': false,
  'assigned_to': null,
  'created_at': _inUtc(const Duration(minutes: -35)),
  'updated_at': _inUtc(const Duration(minutes: -35)),
  'last_message_at': _inUtc(const Duration(minutes: -35)),
};

Map<String, dynamic> _refund(String id, String status) => {
  'id': id,
  'payment_id': 'pay9',
  'ticket_id': 't9',
  'amount_kobo': 2500000,
  'amount': '₦25,000',
  'reason': 'Specialist never joined',
  'status': status,
  'requested_by': 'Bisi Adeyemi',
  'needs_second_admin': true,
  'who': 'Chidi Nnamdi',
  'created_at': _inUtc(const Duration(hours: -2)),
  'updated_at': _inUtc(const Duration(hours: -2)),
};

Map<String, dynamic> _partner(
  String id,
  String status,
  List<String> received,
) => {
  'id': id,
  'type': 'pharmacy',
  'name': id == 'p1' ? 'MedPlus · Wuse II' : 'HealthPlus · Lekki',
  'area': id == 'p1' ? 'Abuja' : 'Lagos',
  'status': status,
  'received': received,
  'missing': [
    for (final k in _all)
      if (!received.contains(k)) k,
  ],
  'paused_reason': status == 'paused' ? 'Stock problems' : null,
  'staff': 2,
  'created_at': _inUtc(const Duration(days: -3)),
};

const _roleNames = {
  'super': 'Super admin',
  'medical': 'Medical director',
  'support': 'Support',
  'finance': 'Finance',
};

const _perms = {
  'super': [
    'overview',
    'doctors',
    'partners',
    'support',
    'refunds',
    'refunds.request',
    'refunds.decide',
    'audit',
    'staff',
    'patients',
    'consults',
    'payments',
    'settings',
    'announcements',
  ],
  'medical': [
    'overview',
    'doctors',
    'patients',
    'consults',
    'partners',
    'support',
    'audit',
    'announcements',
  ],
  'support': [
    'overview',
    'patients',
    'consults',
    'payments',
    'support',
    'refunds',
    'refunds.request',
    'announcements',
  ],
  'finance': [
    'overview',
    'payments',
    'refunds',
    'refunds.request',
    'refunds.decide',
  ],
};

Map<String, dynamic> _staff(
  String id,
  String name,
  String role,
  String status, {
  bool you = false,
}) => {
  'id': id,
  'name': name,
  'email': '${name.split(' ').first.toLowerCase()}@navid.test',
  'phone': '•••• 0142',
  'role': role,
  'role_name': _roleNames[role],
  'status': status,
  'authenticator': status == 'active',
  'you': you,
  'last_active_at': status == 'active'
      ? _inUtc(const Duration(hours: -1))
      : null,
  'invite_expires_at': status == 'invited'
      ? _inUtc(const Duration(days: 3))
      : null,
};

/// A small stand-in for the admin side of the Navid API.
class AdminServer {
  AdminServer({
    this.role = 'admin',
    this.totpOn = false,
    this.adminRole = 'super',
  });
  final String role;
  final String adminRole;
  final staff = [_staff('u2', 'Bisi Adeyemi', 'support', 'active')];
  bool totpOn;
  final calls = <String>[];
  Map<String, dynamic>? review;
  final bodies = <String, Map<String, dynamic>>{};
  final queries = <String, Map<String, String>>{};
  List<String> received = ['licence'];
  Map<String, String>? csvQuery;
  String doctorStatus = 'approved';
  String patientStatus = 'active';
  int devices = 2;

  Map<String, dynamic> _doctor() => {
    'id': 'doc1',
    'name': 'Dr. Kemi Adeyemi',
    'specialty': 'General practice',
    'folio_number': 'MDCN/12345',
    'status': doctorStatus,
    'phone': '•••• 0199',
    'email': 'k•••@navid.test',
    'fee': '₦25,000',
    'rating': 4.5,
    'ratings': 2,
    'consults': 1,
    'upcoming': 2,
    'online': doctorStatus == 'approved',
    'approved_at': _inUtc(const Duration(days: -30)),
    'last_consult_at': _inUtc(const Duration(days: -1)),
  };

  Map<String, dynamic> _doctorDetail() => {
    ..._doctor(),
    'years': 8,
    'bio': 'Family doctor in Lagos.',
    'languages': ['English', 'Yoruba'],
    'modes': ['video', 'audio'],
    'suspended_reason': doctorStatus == 'suspended' ? 'Licence lapsed' : null,
    'suspended_at': doctorStatus == 'suspended'
        ? _inUtc(const Duration(minutes: -1))
        : null,
    'recent_consults': [
      {
        'at': _inUtc(const Duration(days: -1)),
        'mode': 'audio',
        'status': 'completed',
        'price': '₦25,000',
      },
    ],
    'reviews': [
      {
        'at': _inUtc(const Duration(days: -30)),
        'decision': 'approved',
        'by': 'Ops Lead',
        'reason': null,
      },
    ],
  };

  String consultStatus = 'booked';
  bool paused = false;
  String pauseMessage = '';

  Map<String, dynamic> _settings() => {
    'bookings_paused': paused,
    'pause_message': pauseMessage,
    'fee_min_kobo': 500000,
    'fee_max_kobo': 5000000,
    'fee_min': '₦5,000',
    'fee_max': '₦50,000',
    'updated_by': 'Ops Lead',
    'updated_at': _inUtc(const Duration(hours: -2)),
  };

  Map<String, dynamic> _consult() => {
    'id': 'cs1',
    'at': _inUtc(const Duration(hours: 30)),
    'ends': _inUtc(const Duration(hours: 30, minutes: 20)),
    'mode': 'video',
    'status': consultStatus,
    'doctor_id': 'doc1',
    'doctor': 'Dr. Kemi Adeyemi',
    'patient_id': 'pt1',
    'navid_id': 'NV-4471',
    'patient': 'Chidi Nnamdi',
    'price': '₦15,000',
    'paid': '₦15,000',
    'payment': 'paid',
    'refunded': consultStatus == 'cancelled' ? '₦15,000' : '₦0',
  };

  Map<String, dynamic> _consultDetail() => {
    ..._consult(),
    'booked_at': _inUtc(const Duration(days: -2)),
    'cancelled_at': consultStatus == 'cancelled' ? _inUtc(Duration.zero) : null,
    'payments': [
      {
        'id': 'pay1',
        'reference': 'NVT-0001',
        'method': 'card',
        'status': 'paid',
        'amount': '₦15,000',
        'fee': '₦225',
        'paid_with': 'Visa •••• 4081',
        'paid_at': _inUtc(const Duration(days: -2)),
        'refundable_kobo': consultStatus == 'cancelled' ? 0 : 1500000,
      },
    ],
    'refunds': [if (consultStatus == 'cancelled') _refund('rf3', 'approved')],
    'can_cancel': consultStatus == 'booked',
    'refundable_kobo': consultStatus == 'cancelled' ? 0 : 1500000,
  };

  Map<String, dynamic> _patient() => {
    'id': 'pt1',
    'navid_id': 'NV-4471',
    'name': 'Chidi Nnamdi',
    'age': 34,
    'sex': 'male',
    'phone': '•••• 0142',
    'email': 'c•••@example.com',
    'status': patientStatus,
    'has_login': true,
    'consults': 1,
    'created_at': _inUtc(const Duration(days: -90)),
  };

  Map<String, dynamic> _patientDetail() => {
    ..._patient(),
    'devices': devices,
    'suspended_reason': patientStatus == 'suspended'
        ? 'Abusive to doctors'
        : null,
    'suspended_at': patientStatus == 'suspended'
        ? _inUtc(const Duration(minutes: -1))
        : null,
    'deletion_requested_at': null,
    'family': [
      {
        'id': 'pt2',
        'navid_id': 'NV-4472',
        'name': 'Ada Nnamdi',
        'relation': 'Child',
        'kind': 'dependent',
      },
    ],
    'recent_consults': [
      {
        'at': _inUtc(const Duration(days: -1)),
        'mode': 'video',
        'status': 'completed',
        'price': '₦25,000',
        'with': 'Dr. Kemi Adeyemi',
        'payment': 'paid',
      },
    ],
  };

  late final client = MockClient((r) async {
    final route = '${r.method} ${r.url.path}';
    calls.add(route);
    queries[route] = r.url.queryParameters;
    final body = r.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(r.body) as Map<String, dynamic>;
    if (r.body.isNotEmpty) bodies[route] = body;
    if (route == 'GET /v1/admin/audit' &&
        r.url.queryParameters['format'] == 'csv') {
      csvQuery = r.url.queryParameters;
      return http.Response(
        'id,at,actor\n1,2026-11-29,Ops Lead\n2,2026-11-29,Ops Lead\n',
        200,
        headers: {'content-type': 'text/csv; charset=utf-8'},
      );
    }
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
      case 'GET /v1/admin/me':
        return _json({
          'id': 'u1',
          'name': 'Ops Lead',
          'email': 'ops@navid.test',
          'phone': '•••• 0142',
          'role': adminRole,
          'role_name': _roleNames[adminRole],
          'permissions': _perms[adminRole],
          'sessions': [
            {
              'id': 's1',
              'device': 'Chrome on Windows',
              'platform': 'web',
              'last_used_at': _inUtc(Duration.zero),
              'current': true,
            },
            {
              'id': 's2',
              'device': 'Safari on Mac',
              'platform': 'web',
              'last_used_at': _inUtc(const Duration(days: -2)),
              'current': false,
            },
          ],
        });
      case 'POST /v1/admin/me/password':
        if (body['current_password'] != 'old-password') {
          return _json({
            'error': {
              'code': 'wrong_password',
              'message': 'That isn’t your current password.',
            },
          }, 400);
        }
        return _json({'ok': true});
      case 'POST /v1/admin/me/sign-out-others':
        return _json({'ended': 1});
      case 'GET /v1/admin/staff':
        return _json({
          'staff': [
            _staff('u1', 'Ops Lead', 'super', 'active', you: true),
            ...staff,
          ],
          'roles': [
            for (final r in _roleNames.entries)
              {'id': r.key, 'name': r.value, 'about': 'Can do ${r.value} work'},
          ],
        });
      case 'POST /v1/admin/staff':
        final s = _staff(
          'u9',
          body['name'] as String,
          body['role'] as String,
          'invited',
        );
        staff.add(s);
        return _json({
          'staff': s,
          'token': 'tok123',
          'expires_at': _inUtc(const Duration(days: 3)),
        });
      case 'PATCH /v1/admin/staff/u2':
        staff[0] = _staff(
          'u2',
          'Bisi Adeyemi',
          body['role'] as String,
          'active',
        );
        return _json(staff[0]);
      case 'POST /v1/admin/staff/u2/disable':
        staff[0] = _staff('u2', 'Bisi Adeyemi', 'support', 'disabled');
        return _json({'staff': staff[0], 'removed': false});
      case 'POST /v1/admin/staff/u2/reset-authenticator':
        return _json(staff[0]);
      case 'POST /v1/admin-invite/check':
        if (body['token'] != 'tok123') {
          return _json({
            'error': {
              'code': 'invite_invalid',
              'message': 'This invite link has expired or was already used.',
            },
          }, 410);
        }
        return _json({
          'name': 'Tunde Bakare',
          'email': 'tunde@navid.test',
          'role_name': 'Finance',
          'expires_at': _inUtc(const Duration(days: 2)),
        });
      case 'POST /v1/admin-invite/accept':
        return _json({
          'name': 'Tunde Bakare',
          'email': 'tunde@navid.test',
          'role_name': 'Finance',
          'expires_at': _inUtc(const Duration(days: 2)),
        });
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
      case 'GET /v1/admin/support':
        return _json({
          'tickets': [_ticket],
        });
      case 'GET /v1/admin/support/t1':
        return _json({
          ..._ticket,
          'facts': [
            {'label': 'Paid', 'value': '₦8,000 · card'},
          ],
          'payment_id': 'pay1',
          'price_kobo': 800000,
          'refunds': const [],
          'messages': [
            {
              'id': 1,
              'from': 'Amara Okafor',
              'from_staff': false,
              'body': 'The call cut off.',
              'internal': false,
              'at': _inUtc(const Duration(minutes: -35)),
            },
          ],
          'second_admin_over_kobo': 2000000,
        });
      case 'POST /v1/admin/support/t1/reply':
        return _json({
          'id': 2,
          'from': 'Ops Lead',
          'from_staff': true,
          'body': body['body'],
          'internal': body['internal'],
          'at': _inUtc(Duration.zero),
        }, 201);
      case 'GET /v1/admin/refunds':
        return _json({
          'refunds': [_refund('rf1', 'awaiting_second_approval')],
          'second_admin_over_kobo': 2000000,
        });
      case 'POST /v1/admin/refunds':
        return _json(_refund('rf2', 'approved'), 201);
      case 'POST /v1/admin/refunds/rf1/approve':
        return _json(_refund('rf1', 'approved'));
      case 'GET /v1/admin/partners':
        return _json({
          'partners': [
            _partner('p1', 'pending', received),
            _partner('p2', 'active', _all),
          ],
          'requirements': _all,
        });
      case 'PATCH /v1/admin/partners/p1':
        received = [for (final k in body['received'] as List) '$k'];
        return _json(_partner('p1', 'pending', received));
      case 'PATCH /v1/admin/partners/p2':
        return _json(_partner('p2', body['status'] as String, _all));
      case 'GET /v1/admin/doctors/all':
        return _json({
          'doctors': [_doctor()],
        });
      case 'GET /v1/admin/doctors/doc1':
        return _json(_doctorDetail());
      case 'POST /v1/admin/doctors/doc1/suspend':
        doctorStatus = 'suspended';
        return _json({'doctor': _doctorDetail(), 'upcoming': 2});
      case 'POST /v1/admin/doctors/doc1/reinstate':
        doctorStatus = 'approved';
        return _json({'doctor': _doctorDetail(), 'upcoming': 2});
      case 'GET /v1/admin/patients':
        return _json({
          'patients': [_patient()],
        });
      case 'GET /v1/admin/patients/pt1':
        return _json(_patientDetail());
      case 'POST /v1/admin/patients/pt1/suspend':
        patientStatus = 'suspended';
        devices = 0;
        return _json(_patientDetail());
      case 'POST /v1/admin/patients/pt1/reactivate':
        patientStatus = 'active';
        return _json(_patientDetail());
      case 'POST /v1/admin/patients/pt1/sign-out':
        devices = 0;
        return _json(_patientDetail());
      case 'GET /v1/admin/consults':
        return _json({
          'consults': [_consult()],
        });
      case 'GET /v1/admin/consults/cs1':
        return _json(_consultDetail());
      case 'POST /v1/admin/consults/cs1/cancel':
        consultStatus = 'cancelled';
        return _json(_consultDetail());
      case 'GET /v1/admin/settings':
        return _json(_settings());
      case 'PATCH /v1/admin/settings':
        if (body['bookings_paused'] is bool) {
          paused = body['bookings_paused'] as bool;
        }
        pauseMessage = body['pause_message'] as String? ?? pauseMessage;
        return _json(_settings());
      case 'GET /v1/admin/announcements':
        return _json({
          'patients': 1200,
          'doctors': 40,
          'announcements': [
            {
              'id': 'an1',
              'audience': 'doctors',
              'title': 'New clinic hours',
              'body': 'Video visits now run until 10pm.',
              'sent_by': 'Ops Lead',
              'reached': 40,
              'created_at': _inUtc(const Duration(days: -1)),
            },
          ],
        });
      case 'POST /v1/admin/announcements':
        return _json({
          'id': 'an2',
          'audience': body['audience'],
          'title': body['title'],
          'body': body['body'],
          'sent_by': 'Ops Lead',
          'reached': 1240,
          'created_at': _inUtc(Duration.zero),
        });
      case 'GET /v1/admin/payments':
        if (r.url.queryParameters['format'] == 'csv') {
          return http.Response(
            'reference,amount\nNVT-0001,"₦15,000"\n',
            200,
            headers: {'content-type': 'text/csv; charset=utf-8'},
          );
        }
        return _json({
          'payments': [
            {
              'id': 'pay1',
              'reference': 'NVT-0001',
              'created_at': _inUtc(const Duration(days: -2)),
              'paid_at': _inUtc(const Duration(days: -2)),
              'method': 'card',
              'provider': 'paystack',
              'status': 'paid',
              'amount': '₦15,000',
              'amount_kobo': 1500000,
              'fee': '₦225',
              'paid_with': 'Visa •••• 4081',
              'refunded': '₦0',
              'refund_pending': '₦0',
              'payer': 'Chidi Nnamdi',
              'navid_id': 'NV-4471',
              'doctor': 'Dr. Kemi Adeyemi',
              'consult_id': 'cs1',
            },
          ],
          'totals': {
            'count': 1,
            'paid': '₦15,000',
            'fees': '₦225',
            'refunded': '₦0',
            'refund_pending': '₦0',
            'net': '₦14,775',
          },
          'more': false,
        });
      case 'GET /v1/admin/audit':
        final older = r.url.queryParameters['before'] != null;
        return _json({
          'entries': [
            {
              'id': older ? 1 : 2,
              'at': _inUtc(const Duration(hours: -1)),
              'actor_id': 'u2',
              'actor': older ? 'Dr. Ifeoma Nwosu' : 'Bisi Adeyemi',
              'actor_role': older ? 'doctor' : 'admin',
              'area': older ? 'chart' : 'support',
              'action': older ? 'emergency' : 'view',
              'record_type': older ? 'chart' : 'support_ticket',
              'navid_id': older ? 'NAV-4471' : null,
              'reason': older ? 'Chest pain on the urgent line' : null,
            },
          ],
          'next': older ? '' : 'cursor1',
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

  Future<DoctorState> signedIn(AdminServer server) async {
    final state = DoctorState(api: apiFor(server), adminApp: true);
    final c = await state.startLogin('ops@navid.test', 'pw');
    await state.finishLogin(c.id, '123456');
    return state;
  }

  testWidgets('live admin: support ticket, refund, reply and approvals', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/support'),
    );
    await step(tester, 8);
    expect(find.text('Call dropped after 3 minutes'), findsWidgets);
    expect(find.text('The call cut off.'), findsOneWidget);
    expect(find.text('Full · ₦8,000'), findsOneWidget);
    expect(find.text('Refunds waiting for a decision'), findsOneWidget);

    // A reply that asks for card details never leaves the screen.
    await tester.enterText(
      find.widgetWithText(TextField, 'Reply to Amara'),
      'Please send your card number',
    );
    await tester.pump();
    await tester.tap(find.text('Send reply'));
    await tester.pump();
    expect(server.calls, isNot(contains('POST /v1/admin/support/t1/reply')));
    expect(find.textContaining('Never ask for card'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Reply to Amara'),
      'Sorry about that. We are refunding you.',
    );
    await tester.pump();
    await tester.tap(find.text('Send reply'));
    await step(tester, 8);
    expect(server.bodies['POST /v1/admin/support/t1/reply'], {
      'body': 'Sorry about that. We are refunding you.',
      'internal': false,
    });

    await tester.tap(find.text('Half · ₦4,000'));
    await tester.pump();
    await tester.tap(find.text('Send refund'));
    await step(tester, 8);
    expect(server.bodies['POST /v1/admin/refunds']?['amount_kobo'], 400000);
    expect(server.bodies['POST /v1/admin/refunds']?['payment_id'], 'pay1');

    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await step(tester, 8);
    expect(server.calls, contains('POST /v1/admin/refunds/rf1/approve'));
  });

  testWidgets('live admin: partner requirements, make live, pause', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/partners'),
    );
    await step(tester, 8);
    expect(find.text('MedPlus · Wuse II'), findsOneWidget);
    expect(find.text('Make live (3 still missing)'), findsOneWidget);
    expect(server.queries['GET /v1/admin/partners'], {'type': 'pharmacy'});

    await tester.tap(find.text('Named superintendent'));
    await step(tester);
    expect(server.bodies['PATCH /v1/admin/partners/p1'], {
      'received': ['licence', 'superintendent'],
      'reason': '',
    });
    expect(find.text('Make live (2 still missing)'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Pause'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Stock problems');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Pause'));
    await step(tester, 8);
    expect(server.bodies['PATCH /v1/admin/partners/p2'], {
      'status': 'paused',
      'reason': 'Stock problems',
    });
  });

  testWidgets('live admin: audit log pages, filters and CSV export', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = await signedIn(server);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/audit'),
    );
    await step(tester, 8);
    expect(find.text('Bisi Adeyemi · Admin'), findsOneWidget);

    await tester.tap(find.text('Show older'));
    await step(tester);
    expect(server.queries['GET /v1/admin/audit']?['before'], 'cursor1');
    expect(find.text('Dr. Ifeoma Nwosu · Doctor'), findsOneWidget);
    expect(
      find.text('Reason: “Chest pain on the urgent line”'),
      findsOneWidget,
    );
    expect(find.text('Show older'), findsNothing);

    await tester.tap(find.text('Emergency'));
    await step(tester);
    expect(server.queries['GET /v1/admin/audit']?['action'], 'emergency');

    await tester.tap(find.text('Export CSV'));
    await step(tester);
    expect(server.csvQuery, {'format': 'csv', 'action': 'emergency'});
    expect(copied, startsWith('id,at,actor'));
    expect(find.textContaining('Copied 2 entries as CSV'), findsOneWidget);
  });

  testWidgets('live admin: invite staff, change role, remove access', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/staff'),
    );
    await step(tester, 8);
    expect(find.text('Bisi Adeyemi'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Staff'), findsWidgets);

    await tester.tap(find.widgetWithText(FilledButton, 'Invite'));
    await step(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Tunde Bakare');
    await tester.enterText(fields.at(1), 'tunde@navid.test');
    await tester.enterText(fields.at(2), '08031234567');
    await tester.tap(find.text('Finance').first);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Create invite'));
    await step(tester, 8);
    expect(server.bodies['POST /v1/admin/staff'], {
      'name': 'Tunde Bakare',
      'email': 'tunde@navid.test',
      'phone': '08031234567',
      'role': 'finance',
    });
    expect(find.textContaining('/#/admin/invite?token=tok123'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await step(tester);
    expect(find.text('Tunde Bakare'), findsOneWidget);
    expect(find.text('Invited'), findsOneWidget);

    await tester.tap(find.text('Change role').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Medical director').last);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await step(tester, 8);
    expect(server.bodies['PATCH /v1/admin/staff/u2'], {'role': 'medical'});

    await tester.tap(find.text('Remove access').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Left the company');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove access'));
    await step(tester, 8);
    expect(server.bodies['POST /v1/admin/staff/u2/disable'], {
      'reason': 'Left the company',
    });
    expect(find.text('Access removed'), findsOneWidget);
    expect(find.text('Give access back'), findsOneWidget);
  });

  testWidgets('live admin: my account, password and devices', (tester) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/account'),
    );
    await step(tester, 8);
    expect(find.text('Super admin'), findsWidgets);
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Safari on Mac'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'not-it');
    await tester.enterText(fields.at(1), 'brand-new-pass');
    await tester.enterText(fields.at(2), 'brand-new-pass');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Change password'));
    await step(tester);
    expect(find.text('That isn’t your current password.'), findsOneWidget);

    await tester.enterText(fields.at(0), 'old-password');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Change password'));
    await step(tester);
    expect(server.bodies['POST /v1/admin/me/password'], {
      'current_password': 'old-password',
      'new_password': 'brand-new-pass',
    });
    expect(find.textContaining('Password changed'), findsOneWidget);

    await tester.tap(find.text('Sign out all other devices'));
    await step(tester);
    expect(server.calls, contains('POST /v1/admin/me/sign-out-others'));
    expect(find.text('Signed out 1 other device.'), findsOneWidget);
  });

  testWidgets('live admin: doctors directory, suspend and reinstate', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/doctors/all'),
    );
    await step(tester, 8);
    expect(find.text('Dr. Kemi Adeyemi'), findsOneWidget);

    await tester.tap(find.text('Suspended').first);
    await step(tester);
    expect(server.queries['GET /v1/admin/doctors/all'], {
      'status': 'suspended',
    });

    await tester.tap(find.text('Dr. Kemi Adeyemi'));
    await step(tester, 8);
    expect(find.text('MDCN/12345'), findsOneWidget);
    expect(find.textContaining('approved by Ops Lead'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Suspend'));
    await step(tester);
    await tester.enterText(find.byType(TextField).last, 'Licence lapsed');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Suspend'));
    await step(tester);
    expect(server.bodies['POST /v1/admin/doctors/doc1/suspend'], {
      'reason': 'Licence lapsed',
    });
    expect(find.textContaining('2 booked consults need'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Reinstate'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Reinstate'));
    await step(tester);
    await tester.enterText(find.byType(TextField).last, 'Licence renewed');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Reinstate').last);
    await step(tester);
    expect(server.calls, contains('POST /v1/admin/doctors/doc1/reinstate'));
    expect(find.widgetWithText(OutlinedButton, 'Suspend'), findsOneWidget);
  });

  testWidgets('live admin: find a patient, sign out, suspend, reactivate', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true, adminRole: 'support');
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/patients'),
    );
    await step(tester, 8);
    expect(find.text('Doctors'), findsNothing);
    expect(server.calls, isNot(contains('GET /v1/admin/patients')));

    await tester.enterText(find.byType(TextField), 'NV-4471');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await step(tester);
    expect(server.queries['GET /v1/admin/patients'], {'q': 'NV-4471'});

    await tester.tap(find.text('Chidi Nnamdi'));
    await step(tester, 8);
    expect(find.textContaining('Ada Nnamdi (Child)'), findsOneWidget);
    expect(find.textContaining('payment paid'), findsOneWidget);
    expect(find.text('2 devices'), findsOneWidget);

    await tester.tap(find.text('Sign out everywhere'));
    await step(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await step(tester);
    expect(server.calls, contains('POST /v1/admin/patients/pt1/sign-out'));
    expect(find.text('Sign out everywhere'), findsNothing);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Suspend'));
    await step(tester);
    await tester.enterText(find.byType(TextField).last, 'Abusive to doctors');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Suspend'));
    await step(tester);
    expect(server.bodies['POST /v1/admin/patients/pt1/suspend'], {
      'reason': 'Abusive to doctors',
    });
    expect(find.textContaining('Abusive to doctors'), findsWidgets);

    await tester.tap(find.widgetWithText(FilledButton, 'Reactivate'));
    await step(tester);
    await tester.enterText(find.byType(TextField).last, 'Apologised');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Reactivate').last);
    await step(tester);
    expect(server.calls, contains('POST /v1/admin/patients/pt1/reactivate'));
  });

  testWidgets('live admin: finance only sees what it needs', (tester) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true, adminRole: 'finance');
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/staff'),
    );
    await step(tester, 8);
    expect(server.calls, isNot(contains('GET /v1/admin/staff')));
    expect(find.text('Refunds'), findsWidgets);
    expect(find.text('Doctor approvals'), findsNothing);
    expect(find.text('Audit log'), findsNothing);
    expect(find.text('Staff'), findsNothing);
    expect(find.text('Patients'), findsNothing);
    expect(find.text('Consults'), findsNothing);
    expect(find.text('Payments'), findsOneWidget);
    expect(find.text('My account'), findsOneWidget);
  });

  testWidgets('live admin: cancel a consult with a refund', (tester) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true, adminRole: 'support');
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/consults'),
    );
    await step(tester, 8);
    expect(server.queries['GET /v1/admin/consults'], {'view': 'upcoming'});
    expect(find.textContaining('Chidi Nnamdi (NV-4471)'), findsOneWidget);

    await tester.tap(find.textContaining('Chidi Nnamdi (NV-4471)'));
    await step(tester, 8);
    expect(find.textContaining('NVT-0001'), findsOneWidget);
    expect(find.textContaining('Visa •••• 4081'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel consult'));
    await step(tester);
    expect(find.text('Refund ₦15,000'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Doctor unwell');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel consult'));
    await step(tester);
    expect(server.bodies['POST /v1/admin/consults/cs1/cancel'], {
      'reason': 'Doctor unwell',
      'refund': true,
    });
    expect(find.widgetWithText(OutlinedButton, 'Cancel consult'), findsNothing);
    expect(find.textContaining('Approved, sending'), findsOneWidget);
  });

  testWidgets('live admin: payments with totals and CSV copy', (tester) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true, adminRole: 'finance');
    final state = await signedIn(server);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/payments'),
    );
    await step(tester, 8);
    expect(server.queries['GET /v1/admin/payments']?['from'], isNotNull);
    expect(find.text('₦14,775'), findsOneWidget);
    expect(find.textContaining('NVT-0001'), findsOneWidget);

    await tester.tap(find.text('Failed'));
    await step(tester);
    expect(server.queries['GET /v1/admin/payments']?['status'], 'failed');

    await tester.tap(find.text('Copy CSV'));
    await step(tester);
    expect(copied, contains('NVT-0001'));
    expect(find.textContaining('Copied 1 payment as CSV'), findsOneWidget);
  });

  testWidgets('live admin: pause bookings in settings', (tester) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true);
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/settings'),
    );
    await step(tester, 8);
    expect(find.text('Open'), findsOneWidget);
    expect(find.textContaining('₦5,000 to ₦50,000'), findsOneWidget);
    expect(find.textContaining('Last changed by Ops Lead'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Back at 6pm.');
    await tester.tap(find.widgetWithText(FilledButton, 'Pause bookings'));
    await step(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Pause bookings').last);
    await step(tester);
    expect(server.bodies['PATCH /v1/admin/settings'], {
      'bookings_paused': true,
      'pause_message': 'Back at 6pm.',
    });
    expect(find.text('Paused'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Open bookings'), findsOneWidget);
  });

  testWidgets('live admin: send an announcement', (tester) async {
    await desktop(tester);
    final server = AdminServer(totpOn: true, adminRole: 'support');
    final state = await signedIn(server);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/announcements'),
    );
    await step(tester, 8);
    expect(find.text('Settings'), findsNothing);
    expect(find.text('New clinic hours'), findsOneWidget);
    expect(find.text('Reaches about 1200 people.'), findsOneWidget);

    await tester.tap(find.text('Everyone'));
    await tester.pump();
    expect(find.text('Reaches about 1240 people.'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Holiday hours');
    await tester.enterText(fields.at(1), 'Support is closed on Monday.');
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await step(tester);
    expect(find.textContaining('about 1240 people'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Send').last);
    await step(tester);
    expect(server.bodies['POST /v1/admin/announcements'], {
      'audience': 'everyone',
      'title': 'Holiday hours',
      'body': 'Support is closed on Monday.',
    });
    expect(find.text('Holiday hours'), findsOneWidget);
    expect(find.text('Sent to 1240 people.'), findsOneWidget);
  });

  testWidgets('live admin: accept an invite and choose a password', (
    tester,
  ) async {
    await desktop(tester);
    final server = AdminServer();
    final state = DoctorState(api: apiFor(server), adminApp: true);
    await tester.pumpWidget(
      NavidAdminApp(
        state: state,
        initialLocation: '/admin/invite?token=tok123',
      ),
    );
    await step(tester, 8);
    expect(find.text('Welcome, Tunde'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'a-long-password');
    await tester.enterText(fields.at(1), 'a-long-password');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Set password'));
    await step(tester);
    expect(server.bodies['POST /v1/admin-invite/accept'], {
      'token': 'tok123',
      'password': 'a-long-password',
    });
    expect(find.text('You’re all set'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await step(tester);
    expect(find.text("You’re all set"), findsNothing);
  });

  testWidgets('live admin: a used invite link says so', (tester) async {
    await desktop(tester);
    final server = AdminServer();
    final state = DoctorState(api: apiFor(server), adminApp: true);
    await tester.pumpWidget(
      NavidAdminApp(state: state, initialLocation: '/admin/invite?token=old'),
    );
    await step(tester, 8);
    expect(find.text('This link doesn’t work'), findsOneWidget);
    expect(
      find.text('This invite link has expired or was already used.'),
      findsOneWidget,
    );
  });
}
