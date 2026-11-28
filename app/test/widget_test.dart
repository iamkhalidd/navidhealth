import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_patient/app/state.dart';
import 'package:navid_patient/data/demo_data.dart';
import 'package:navid_patient/features/auth/sign_in_screen.dart';
import 'package:navid_patient/main.dart';

void main() {
  Future<void> phoneSize(WidgetTester tester, {double height = 844}) async {
    tester.view.physicalSize = Size(390 * 3, height * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  group('phone number', () {
    test('accepts common Nigerian formats', () {
      expect(normalizeNigerianMobile('0803 555 0142'), '8035550142');
      expect(normalizeNigerianMobile('+234 803 555 0142'), '8035550142');
      expect(normalizeNigerianMobile('8035550142'), '8035550142');
      expect(formatNigerianMobile('8035550142'), '+234 803 555 0142');
    });

    test('rejects short or non-mobile numbers', () {
      expect(normalizeNigerianMobile('803555'), isNull);
      expect(normalizeNigerianMobile('1035550142'), isNull);
    });
  });

  testWidgets('welcome → sign in → code → home', (tester) async {
    await phoneSize(tester);
    await tester.pumpWidget(NavidApp());
    await tester.pumpAndSettle();

    expect(find.text('See a doctor in minutes, from anywhere'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(
      find.text('Prescriptions sent straight to your pharmacy'),
      findsOneWidget,
    );

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in or create an account'), findsOneWidget);

    // Bad number shows an error and stays on the step.
    await tester.enterText(find.byType(TextField), '12345');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(
      find.textContaining('Enter a Nigerian mobile number'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '0803 555 0142');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your code'), findsOneWidget);
    expect(
      find.textContaining('+234 803 555 0142', findRichText: true),
      findsOneWidget,
    );
    expect(find.text("Didn't get it? Resend in 0:24"), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text("Didn't get it? Resend in 0:21"), findsOneWidget);

    // Typing 6 digits verifies straight away.
    await tester.enterText(find.byType(TextField), '482913');
    await tester.pumpAndSettle();
    expect(find.text('Amara Okafor'), findsOneWidget);
    expect(find.text('Join waiting room'), findsOneWidget);
  });

  testWidgets('wrong code shows an error', (tester) async {
    await phoneSize(tester);
    await tester.pumpWidget(NavidApp(initialLocation: '/sign-in'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '8035550142');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    expect(find.textContaining("That code didn't match"), findsOneWidget);
    expect(find.text('Enter your code'), findsOneWidget);
  });

  testWidgets('find a doctor filters and symptom search', (tester) async {
    await phoneSize(tester);
    await tester.pumpWidget(
      NavidApp(state: AppState(signedIn: true), initialLocation: '/doctors'),
    );
    await tester.pumpAndSettle();
    expect(find.text('5 doctors'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Available now'));
    await tester.pumpAndSettle();
    expect(find.text('3 doctors'), findsOneWidget);
    expect(find.text('Dr. Sarah Lin'), findsNothing);

    await tester.enterText(find.byType(TextField), 'chest pain');
    await tester.pumpAndSettle();
    expect(find.text('1 doctor'), findsOneWidget);
    expect(find.text('Dr. Tunde Bello'), findsOneWidget);
    expect(find.textContaining('call emergency services'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No doctors match'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('5 doctors'), findsOneWidget);
  });

  testWidgets('booking: taken slots cannot be picked, confirm stores booking', (
    tester,
  ) async {
    // Tall screen so the whole booking form is laid out at once.
    await phoneSize(tester, height: 1500);
    final state = AppState(signedIn: true);
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/book/bello'),
    );
    await tester.pumpAndSettle();

    final confirm = find.widgetWithText(FilledButton, 'Confirm booking');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    // 10:00 AM is taken today.
    await tester.ensureVisible(find.text('10:00 AM'));
    await tester.tap(find.text('10:00 AM'));
    await tester.pump();
    expect(find.text('Pick a time'), findsNWidgets(2));

    await tester.ensureVisible(find.text('2:30 PM'));
    await tester.tap(find.text('2:30 PM'));
    await tester.pump();
    expect(find.text('Video · Today, 2:30 PM'), findsOneWidget);

    // Switching to a day where 2:30 PM is taken clears the time.
    await tester.ensureVisible(find.text('26'));
    await tester.tap(find.text('26'));
    await tester.pump();
    expect(find.text('Pick a time'), findsNWidgets(2));

    await tester.tap(find.text('9:30 AM'));
    await tester.tap(find.text('Audio'));
    await tester.pump();
    expect(find.text('Audio · Thu 26 Nov, 9:30 AM'), findsOneWidget);

    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(state.booking?.doctor.id, 'bello');
    expect(state.booking?.slot, '9:30 AM');
    // Specialist audio consult: ₦13,500 + ₦500 service fee.
    expect(find.text('Pay ₦14,000'), findsOneWidget);
  });

  test('naira formatting and fees', () {
    expect(naira(500), '₦500');
    expect(naira(14000), '₦14,000');
    expect(naira(1250000), '₦1,250,000');
    final gp = doctorById('adeyemi')!;
    expect(consultFee(gp, ConsultMode.video), 8000);
    expect(consultFee(gp, ConsultMode.chat), 4800);
  });

  testWidgets('pay: methods change the total, paying confirms the booking', (
    tester,
  ) async {
    await phoneSize(tester, height: 1400);
    final state = AppState(signedIn: true)
      ..book(
        Booking(
          doctor: doctorById('bello')!,
          mode: ConsultMode.video,
          day: bookDays.first,
          slot: '2:30 PM',
          reason: '',
        ),
      );
    await tester.pumpWidget(NavidApp(state: state, initialLocation: '/pay'));
    await tester.pumpAndSettle();

    expect(find.text('Pay ₦15,500'), findsOneWidget);

    await tester.tap(find.text('HMO'));
    await tester.pump();
    expect(find.text('Check my HMO cover'), findsOneWidget);
    expect(find.text('Covered by your HMO'), findsOneWidget);

    await tester.tap(find.text('Bank transfer'));
    await tester.pump();
    expect(find.text(demoTransferAccount), findsOneWidget);
    expect(find.text('I’ve sent it'), findsOneWidget);

    await tester.tap(find.text('Card'));
    await tester.pump();
    await tester.tap(find.text('Pay ₦15,500'));
    await tester.pump();
    expect(find.text('Processing…'), findsOneWidget);
    expect(state.booking?.payment, isNull);

    await tester.pumpAndSettle();
    expect(find.text('You’re booked'), findsOneWidget);
    expect(state.booking?.payment?.amount, 15500);
    expect(state.booking?.payment?.method, PayMethod.card);
    // Booked for today, so the waiting room is the next step.
    expect(find.text('Go to waiting room'), findsOneWidget);
  });

  testWidgets('pay with nothing booked points to find a doctor', (
    tester,
  ) async {
    await phoneSize(tester);
    await tester.pumpWidget(
      NavidApp(state: AppState(signedIn: true), initialLocation: '/pay'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nothing to pay yet'), findsOneWidget);
    await tester.tap(find.text('Find a doctor'));
    await tester.pumpAndSettle();
    expect(find.text('5 doctors'), findsOneWidget);
  });

  Booking demoBooking({
    Payment? payment,
    ConsultMode mode = ConsultMode.video,
  }) => Booking(
    doctor: doctorById('bello')!,
    mode: mode,
    day: bookDays.first,
    slot: '2:30 PM',
    reason: '',
    payment: payment,
  );

  testWidgets('waiting room: checks run, join opens once the doctor is ready', (
    tester,
  ) async {
    await phoneSize(tester);
    final state = AppState(signedIn: true)
      ..book(
        demoBooking(
          payment: const Payment(
            method: PayMethod.card,
            amount: 15500,
            reference: 'NVD-1',
          ),
        ),
      );
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/waiting'),
    );
    await tester.pump();
    // The mic meter animates forever, so step time instead of settling.
    expect(find.text('Checking your device…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Connection good'), findsOneWidget);
    expect(find.text('Waiting for Dr. Bello…'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Camera').first);
    await tester.pump();
    expect(find.text('Camera is off'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Ready for you'), findsOneWidget);
    await tester.tap(find.text('Join video call'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Video consult ·'), findsOneWidget);
  });

  testWidgets('waiting room asks to pay an unpaid booking first', (
    tester,
  ) async {
    await phoneSize(tester);
    final state = AppState(signedIn: true)..book(demoBooking());
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/waiting'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Finish paying to join'), findsOneWidget);
  });

  testWidgets('call: timer, chat, weak connection and ending', (tester) async {
    await phoneSize(tester);
    await tester.pumpWidget(
      NavidApp(state: AppState(signedIn: true), initialLocation: '/call'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Video consult · 00:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Video consult · 00:05'), findsOneWidget);
    // The doctor's greeting arrived while chat was closed.
    expect(find.bySemanticsLabel('Chat, 1 new'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Chat, 1 new'));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.textContaining('Tell me how you’ve been feeling'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Chest feels tight');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text('Chest feels tight'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Thanks, noted'), findsOneWidget);
    Navigator.of(tester.element(find.byType(TextField))).pop();
    await tester.pump(const Duration(seconds: 1));

    await tester.pump(const Duration(seconds: 20));
    expect(find.text('Switch to audio'), findsOneWidget);
    await tester.tap(find.text('Switch to audio'));
    await tester.pump();
    expect(find.text('Audio only'), findsOneWidget);
    expect(find.bySemanticsLabel('Flip camera'), findsNothing);

    await tester.tap(find.bySemanticsLabel('End call'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('End consult'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Your visit summary'), findsOneWidget);
    expect(find.text('Omeprazole 20 mg'), findsOneWidget);
  });

  testWidgets('summary: notes, rating, done shows last consult on home', (
    tester,
  ) async {
    await phoneSize(tester, height: 2000);
    final state = AppState(signedIn: true)
      ..endConsult(
        doctor: demoDoctors.first,
        mode: ConsultMode.video,
        when: 'Today, 2:30 PM',
        duration: const Duration(minutes: 11, seconds: 20),
      );
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/summary'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Today, 2:30 PM · 12 min'), findsOneWidget);
    expect(find.text('How was your consult?'), findsOneWidget);
    expect(find.text('ECG'), findsOneWidget);
    expect(find.text('Review your results in 1 week'), findsOneWidget);
    expect(find.textContaining('Call 112'), findsOneWidget);

    // Tapping a star opens the rating page with it picked.
    await tester.tap(find.byTooltip('4 stars'));
    await tester.pumpAndSettle();
    expect(find.text('Good'), findsOneWidget);
    expect(find.text('What went well?'), findsOneWidget);
    await tester.tap(find.text('Send rating'));
    await tester.pumpAndSettle();
    expect(state.lastConsult!.rating, 4);
    expect(find.text('Thanks, Amara'), findsOneWidget);

    await tester.tap(find.text('Back to home'));
    await tester.pumpAndSettle();
    expect(find.text('Last consult'), findsOneWidget);
    expect(find.text('View summary'), findsOneWidget);
    expect(find.text('Join waiting room'), findsNothing);
  });

  testWidgets('summary with no consult shows an empty state', (tester) async {
    await tester.pumpWidget(
      NavidApp(state: AppState(signedIn: true), initialLocation: '/summary'),
    );
    await tester.pumpAndSettle();
    expect(find.text('No summary yet'), findsOneWidget);
  });

  testWidgets('book from a link has a back arrow to the doctor list', (
    tester,
  ) async {
    await tester.pumpWidget(
      NavidApp(state: AppState(signedIn: true), initialLocation: '/book/bello'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Find a doctor'), findsOneWidget);
  });

  testWidgets('rescheduling a paid booking keeps the payment', (tester) async {
    await phoneSize(tester, height: 1500);
    const paid = Payment(
      method: PayMethod.card,
      amount: 15500,
      reference: 'NVD-123456',
    );
    final state = AppState(signedIn: true)..book(demoBooking(payment: paid));
    await tester.pumpWidget(NavidApp(state: state, initialLocation: '/home'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reschedule'));
    await tester.pumpAndSettle();

    expect(find.text('Change consult'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    final move = find.widgetWithText(FilledButton, 'Pick a time');
    expect(tester.widget<FilledButton>(move).onPressed, isNull);

    await tester.tap(find.text('26'));
    await tester.pump();
    await tester.tap(find.text('9:30 AM'));
    await tester.pump();
    await tester.tap(find.text('Move to Thu 26 Nov, 9:30 AM'));
    await tester.pumpAndSettle();
    expect(find.text('Moved to Thu 26 Nov, 9:30 AM'), findsOneWidget);

    expect(state.booking?.slot, '9:30 AM');
    expect(state.booking?.day.date, bookDays[1].date);
    expect(state.booking?.payment?.reference, 'NVD-123456');
    await tester.tap(find.text('Back to home'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pay ₦'), findsNothing);
    // Back on Home, showing the new time.
    expect(find.text('Cardiologist · Thu 26 Nov, 9:30 AM'), findsOneWidget);
    // Not today: no way into the waiting room yet.
    expect(find.text('Join waiting room'), findsNothing);
    expect(find.text('Add to calendar'), findsOneWidget);
  });

  testWidgets('waiting room for a later day says when it opens', (
    tester,
  ) async {
    const paid = Payment(
      method: PayMethod.card,
      amount: 15500,
      reference: 'NVD-123456',
    );
    final b = demoBooking(payment: paid);
    final state = AppState(signedIn: true)
      ..book(
        Booking(
          doctor: b.doctor,
          mode: b.mode,
          day: bookDays[2],
          slot: b.slot,
          reason: '',
          payment: paid,
        ),
      );
    await tester.pumpWidget(
      NavidApp(state: state, initialLocation: '/waiting'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your consult is on Fri 27 Nov'), findsOneWidget);
    await tester.tap(find.text('Back to home'));
    await tester.pumpAndSettle();
    expect(find.text('Add to calendar'), findsOneWidget);
  });

  testWidgets('home asks to finish paying an unpaid booking', (tester) async {
    await phoneSize(tester);
    final state = AppState(signedIn: true)..book(demoBooking());
    await tester.pumpWidget(NavidApp(state: state, initialLocation: '/home'));
    await tester.pumpAndSettle();
    expect(find.text('Finish paying'), findsOneWidget);
    expect(find.text('Join waiting room'), findsNothing);
  });
}
