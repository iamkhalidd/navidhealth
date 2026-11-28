import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_doctor/app/state.dart';
import 'package:navid_doctor/main.dart';

Future<DoctorState> openLogin(
  WidgetTester tester, {
  double width = 1440,
  double height = 900,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = DoctorState(signedIn: false);
  await tester.pumpWidget(
    NavidDoctorApp(state: state, initialLocation: '/web/login'),
  );
  await tester.pumpAndSettle();
  return state;
}

void main() {
  testWidgets('doctor signs in with email, password and code', (tester) async {
    final state = await openLogin(tester);
    expect(find.text('Your clinic, open from any screen.'), findsOneWidget);
    expect(find.text('Clinician sign in'), findsOneWidget);
    final signIn = find.widgetWithText(FilledButton, 'Sign in to clinic');
    expect(tester.widget<FilledButton>(signIn).onPressed, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Work email'),
      'ada@clinic.ng',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'secret123',
    );
    await tester.pump();
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('Enter your code'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, '6-digit code'),
      '000000',
    );
    await tester.pump();
    await tester.tap(find.text('Verify and sign in'));
    await tester.pumpAndSettle();
    expect(find.text('That code is wrong or has expired.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, '6-digit code'),
      '123456',
    );
    await tester.pump();
    await tester.tap(find.text('Verify and sign in'));
    await tester.pumpAndSettle();
    expect(state.signedIn, isTrue);
    expect(find.text('Enter your code'), findsNothing);
  });

  testWidgets('patient tab swaps the copy and needs a phone number', (
    tester,
  ) async {
    await openLogin(tester);
    await tester.tap(find.text('I’m a patient'));
    await tester.pumpAndSettle();
    expect(
      find.text('Care from licensed doctors, wherever you are.'),
      findsOneWidget,
    );
    expect(find.text('Doctors online 24/7'), findsOneWidget);
    final send = find.widgetWithText(FilledButton, 'Send me a code');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(
      find.widgetWithText(TextField, 'Phone number'),
      '803 555 0142',
    );
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.textContaining('Patient web isn’t built yet'), findsOneWidget);
  });

  testWidgets('narrow: form under a short hero', (tester) async {
    await openLogin(tester, width: 420, height: 1200);
    expect(find.text('Clinician sign in'), findsOneWidget);
    expect(find.text('Sign in with hospital SSO'), findsOneWidget);
  });

  testWidgets('signed-in doctor skips the page', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      NavidDoctorApp(
        state: DoctorState(signedIn: true),
        initialLocation: '/web/login',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Clinician sign in'), findsNothing);
  });

  testWidgets('sign out on web settings lands on web sign-in', (tester) async {
    tester.view.physicalSize = const Size(1440, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = DoctorState(signedIn: true);
    await tester.pumpWidget(
      NavidDoctorApp(state: state, initialLocation: '/d/web/settings'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(state.signedIn, isFalse);
    expect(find.text('Clinician sign in'), findsOneWidget);
  });
}
