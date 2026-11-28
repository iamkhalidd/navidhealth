import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_patient/app/state.dart';
import 'package:navid_patient/data/demo_data.dart';
import 'package:navid_patient/main.dart';

void main() {
  void phoneSize(WidgetTester tester, {double height = 1600}) {
    tester.view.physicalSize = Size(390 * 3, height * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Booking booking({Payment? payment}) => Booking(
    doctor: doctorById('bello')!,
    mode: ConsultMode.video,
    day: bookDays.first,
    slot: '2:30 PM',
    reason: '',
    payment: payment,
  );

  const paid = Payment(
    method: PayMethod.card,
    amount: 15500,
    reference: 'NVD-1',
  );

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.text(text).first;
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await tester.pump();
  }

  testWidgets('no search results suggest other specialties', (tester) async {
    phoneSize(tester);
    await tester.pumpWidget(
      NavidApp(state: AppState(signedIn: true), initialLocation: '/doctors'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('No doctors match'), findsOneWidget);
    expect(find.text('See next available GP'), findsOneWidget);
    expect(find.text('Clear filters'), findsOneWidget);
  });

  testWidgets('all doctors busy offers the queue and a later time', (
    tester,
  ) async {
    phoneSize(tester);
    await tester.pumpWidget(
      NavidApp(
        state: AppState(signedIn: true),
        initialLocation: '/doctors?specialty=Pediatrics&now=1',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('are busy right now'), findsOneWidget);
    expect(find.text('Join the queue · about 35 min'), findsOneWidget);
    expect(find.text('Book a time later today'), findsOneWidget);
  });

  testWidgets('declined card holds the slot and offers a bank transfer', (
    tester,
  ) async {
    phoneSize(tester, height: 1400);
    final state = AppState(signedIn: true)..book(booking());
    await tester.pumpWidget(NavidApp(state: state, initialLocation: '/pay'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Demo: show a declined card');
    expect(find.text('Your card was declined'), findsOneWidget);
    expect(find.textContaining('Slot held for'), findsOneWidget);

    await tapText(tester, 'Pay ₦15,500 by bank transfer');
    expect(find.text('Transfer exactly'), findsOneWidget);
    expect(find.text('Waiting for your transfer'), findsOneWidget);
  });

  testWidgets('waiting room: doctor runs late, then camera blocked', (
    tester,
  ) async {
    phoneSize(tester);
    final state = AppState(signedIn: true)..book(booking(payment: paid));
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/waiting'),
    );
    await tester.pump(const Duration(seconds: 1));
    await tapText(tester, 'Demo: doctor runs late');
    expect(find.textContaining('Running late · new start'), findsOneWidget);
    expect(find.text('Reschedule for free'), findsOneWidget);
    await tapText(tester, 'Keep waiting');
    expect(find.text('Reschedule for free'), findsNothing);

    await tapText(tester, 'Demo: camera blocked');
    expect(
      find.text('Navid can’t use your camera or microphone'),
      findsOneWidget,
    );
    await tapText(tester, 'Open phone Settings');
    expect(find.text('Open phone Settings'), findsNothing);
  });

  testWidgets('call: signal lost, reconnecting, dropped, rejoin', (
    tester,
  ) async {
    phoneSize(tester);
    await tester.pumpWidget(
      NavidApp(state: AppState(signedIn: true), initialLocation: '/call'),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tapText(tester, 'Demo: lose signal');
    expect(find.text('Reconnecting…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(find.text('The call ended unexpectedly'), findsOneWidget);
    await tapText(tester, 'Rejoin the call');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Video consult ·'), findsOneWidget);
  });
}
