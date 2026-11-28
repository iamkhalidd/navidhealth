import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_patient/app/state.dart';
import 'package:navid_patient/data/demo_data.dart';
import 'package:navid_patient/main.dart';

void main() {
  Future<void> phoneSize(WidgetTester tester, {double height = 1600}) async {
    tester.view.physicalSize = Size(390 * 3, height * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Booking demoBooking({Payment? payment}) => Booking(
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
    reference: 'NVD-123456',
  );

  Future<AppState> open(
    WidgetTester tester,
    String location, {
    AppState? state,
    double height = 1600,
  }) async {
    await phoneSize(tester, height: height);
    final s = state ?? AppState(signedIn: true);
    await tester.pumpWidget(NavidApp(state: s, initialLocation: location));
    await tester.pumpAndSettle();
    return s;
  }

  FilledButton button(WidgetTester tester, String label) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

  group('booking and consult', () {
    testWidgets('triage: a red flag sends you to emergency', (tester) async {
      await open(tester, '/triage?doctor=bello');
      expect(find.text('Before we book'), findsOneWidget);
      expect(button(tester, 'Choose a reason to continue').onPressed, isNull);

      await tester.tap(find.text('Chest pain, pressure or tightness'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get emergency help now'));
      await tester.pumpAndSettle();
      expect(find.text('Call 112'), findsWidgets);
    });

    testWidgets('triage: no flags and a reason opens booking', (tester) async {
      await open(tester, '/triage?doctor=bello');
      await tester.tap(find.text('Fever'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('None of these · continue'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm booking'), findsOneWidget);
    });

    testWidgets('emergency always offers 112', (tester) async {
      await open(tester, '/emergency');
      expect(find.textContaining('112'), findsWidgets);
      await tester.tap(find.text('Call 112').first);
      await tester.pump();
      expect(find.textContaining('Dial 112 on your phone'), findsOneWidget);
    });

    testWidgets('consent: tick the box, then join the waiting room', (
      tester,
    ) async {
      final state = await open(
        tester,
        '/consent',
        state: AppState(signedIn: true)..book(demoBooking(payment: paid)),
      );
      expect(button(tester, 'Tick the box to continue').onPressed, isNull);
      expect(state.joinRoute, '/consent');

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Agree & join waiting room'));
      await tester.pump();
      expect(state.consented, isTrue);
      expect(state.joinRoute, '/waiting');
    });

    testWidgets('HMO: check cover, then pay the share', (tester) async {
      final state = await open(
        tester,
        '/hmo',
        state: AppState(signedIn: true)..book(demoBooking()),
      );
      await tester.tap(find.text('Check my cover'));
      await tester.pump();
      expect(find.text('Checking…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.text('You’re covered'), findsOneWidget);
      await tester.tap(find.text('Pay ₦3,000 and continue'));
      await tester.pumpAndSettle();
      expect(state.booking?.payment?.method, PayMethod.hmo);
      expect(state.booking?.payment?.amount, 3000);
    });

    testWidgets('USSD: pick a bank, check, see the receipt', (tester) async {
      final state = await open(
        tester,
        '/ussd',
        state: AppState(signedIn: true)..book(demoBooking()),
      );
      await tester.tap(find.text('Access'));
      await tester.pump();
      expect(find.textContaining('*901*'), findsOneWidget);

      await tester.tap(find.text('I’ve paid, check now'));
      await tester.pump();
      expect(find.text('Waiting for your bank'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.text('Payment received'), findsOneWidget);
      await tester.tap(find.text('See receipt and continue'));
      await tester.pumpAndSettle();
      expect(state.booking?.payment?.method, PayMethod.ussd);
      expect(find.text('Payments & receipts'), findsOneWidget);
    });

    testWidgets('USSD with nothing booked', (tester) async {
      await open(tester, '/ussd');
      expect(find.text('Nothing to pay yet'), findsOneWidget);
    });

    testWidgets('manage: cancel needs a reason and refunds', (tester) async {
      final state = await open(
        tester,
        '/manage',
        state: AppState(signedIn: true)..book(demoBooking(payment: paid)),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(button(tester, 'Choose a reason').onPressed, isNull);
      await tester.tap(find.text('I feel better'));
      await tester.pump();
      await tester.tap(find.textContaining('Cancel and refund'));
      await tester.pumpAndSettle();
      expect(find.text('Consult cancelled'), findsOneWidget);
      expect(state.booking, isNull);
    });

    testWidgets('rate: a low rating offers to report a problem', (
      tester,
    ) async {
      final state = AppState(signedIn: true)
        ..endConsult(
          doctor: demoDoctors.first,
          mode: ConsultMode.video,
          when: 'Today, 2:30 PM',
          duration: const Duration(minutes: 10),
        );
      await open(tester, '/rate', state: state);
      expect(button(tester, 'Tap a star to rate').onPressed, isNull);
      await tester.tap(find.byTooltip('2 stars'));
      await tester.pump();
      expect(find.text('Not great'), findsOneWidget);
      expect(find.text('What could be better?'), findsOneWidget);
      expect(find.text('Report a problem now'), findsOneWidget);
      await tester.tap(find.text('Send rating'));
      await tester.pumpAndSettle();
      expect(state.lastConsult!.rating, 2);
    });

    testWidgets('chat: sending adds the message', (tester) async {
      await open(tester, '/chat');
      expect(find.text('Lipid panel request'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'See you Thursday');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(find.text('See you Thursday'), findsOneWidget);
    });
  });

  group('health and profile', () {
    testWidgets('health: tabs show records, deep link opens labs', (
      tester,
    ) async {
      await open(tester, '/health');
      expect(find.text('Amlodipine 5 mg'), findsOneWidget);
      await tester.tap(find.text('Visits'));
      await tester.pumpAndSettle();
      expect(find.text('Dr. Kemi Adeyemi · General practice'), findsOneWidget);
    });

    testWidgets('health: a deep link opens the labs tab', (tester) async {
      await open(tester, '/health?tab=labs');
      expect(find.text('ECG + lipid panel'), findsOneWidget);
    });

    testWidgets('profile links to settings pages', (tester) async {
      await open(tester, '/profile');
      await tester.tap(find.text('Reminders'));
      await tester.pumpAndSettle();
      expect(find.text('How should we remind you?'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Privacy & your data').first);
      await tester.pumpAndSettle();
      expect(find.text('Who opened your records'), findsOneWidget);
    });

    testWidgets('reminders warn when no channel is picked', (tester) async {
      await open(tester, '/reminders');
      for (final c in ['SMS', 'WhatsApp', 'App alerts']) {
        await tester.tap(find.text(c));
        await tester.pump();
      }
      expect(find.textContaining('Pick at least one'), findsOneWidget);
    });

    testWidgets('family: add a child', (tester) async {
      final state = await open(tester, '/family?add=1');
      expect(find.text('Choose how you’re related'), findsOneWidget);
      await tester.tap(find.text('My child'));
      await tester.pump();
      expect(button(tester, 'Tick the box to continue').onPressed, isNull);
      await tester.tap(find.textContaining('legal guardian'));
      await tester.pump();
      await tester.tap(find.text('Add Tobi'));
      await tester.pumpAndSettle();
      expect(state.family.any((m) => m.name == 'Tobi Okafor'), isTrue);
      expect(find.textContaining('Tobi is added'), findsOneWidget);
    });

    testWidgets('notifications: mark all read empties Unread', (tester) async {
      final state = await open(tester, '/notifications');
      expect(state.unreadCount, 2);
      await tester.tap(find.text('Unread · 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();
      expect(state.unreadCount, 0);
      expect(find.text('You’re all caught up'), findsOneWidget);
    });

    testWidgets('privacy: a switch saves and can be undone', (tester) async {
      final state = await open(tester, '/privacy');
      expect(state.helpResearch, isFalse);
      await tester.tap(find.text('Help medical research'));
      await tester.pumpAndSettle();
      expect(state.helpResearch, isTrue);
      expect(find.text('Research on. Saved.'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(state.helpResearch, isFalse);
    });

    testWidgets('export: pick parts, prepare, then download', (tester) async {
      await open(tester, '/export');
      for (final p in ['Health records', 'Prescriptions', 'Messages']) {
        await tester.tap(find.text(p));
        await tester.pump();
      }
      expect(button(tester, 'Pick at least one').onPressed, isNull);
      await tester.tap(find.text('Prescriptions'));
      await tester.tap(find.text('For another health app (FHIR)'));
      await tester.pump();
      await tester.tap(find.text('Prepare my file'));
      await tester.pumpAndSettle();
      expect(find.text('We’re putting it together'), findsOneWidget);
      await tester.tap(find.text('Show when ready (demo)'));
      await tester.pumpAndSettle();
      expect(find.text('Amara-Okafor-records.json'), findsOneWidget);
      expect(find.text('Download'), findsOneWidget);
    });

    testWidgets('delete: code step, 30-day notice, undo', (tester) async {
      final state = await open(tester, '/delete');
      expect(find.text('Download your data first'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(button(tester, 'Enter the code').onPressed, isNull);

      await tester.enterText(find.byType(TextField), '111111');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete my account'));
      await tester.pump();
      expect(find.textContaining('didn’t match'), findsOneWidget);
      expect(state.deletionPending, isFalse);

      await tester.tap(find.text('Fill code (demo)'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete my account'));
      await tester.pumpAndSettle();
      expect(state.deletionPending, isTrue);
      expect(find.text('Your account closes on 25 Dec'), findsOneWidget);

      await tester.tap(find.text('Undo, keep my account'));
      await tester.pumpAndSettle();
      expect(state.deletionPending, isFalse);
    });

    testWidgets('profile shows undo while deletion is pending', (tester) async {
      final state = AppState(signedIn: true)..requestDeletion();
      await open(tester, '/profile', state: state);
      expect(find.text('Your account closes on 25 Dec'), findsOneWidget);
      await tester.tap(find.text('Undo, keep my account'));
      await tester.pumpAndSettle();
      expect(state.deletionPending, isFalse);
    });

    testWidgets('display: text size applies across the app', (tester) async {
      final state = await open(tester, '/display');
      await tester.tap(find.text('160%'));
      await tester.pumpAndSettle();
      expect(state.textScale, 1.6);
      final scaler = MediaQuery.textScalerOf(
        tester.element(find.text('Text size')),
      );
      expect(scaler.scale(10), closeTo(16, 0.01));

      await tester.tap(find.text('Dark'));
      await tester.pump();
      expect(state.themeMode, ThemeMode.dark);
      expect(find.textContaining('not built in the demo'), findsOneWidget);
    });

    testWidgets('language: pick and save', (tester) async {
      final state = await open(tester, '/language');
      expect(button(tester, 'English is on').onPressed, isNull);
      await tester.tap(find.text('Hausa'));
      await tester.pump();
      expect(find.text('Nemi likita'), findsOneWidget);
      await tester.tap(find.text('Yi amfani da Hausa'));
      await tester.pump();
      expect(state.language, 'Hausa');
      expect(find.text('Hausa is on'), findsOneWidget);
    });

    testWidgets('data saver: low-data mode switches video to audio', (
      tester,
    ) async {
      final state = await open(tester, '/data');
      expect(find.text('412 MB'), findsOneWidget);
      await tester.tap(find.text('Low-data mode'));
      await tester.pump();
      expect(state.lowData, isTrue);
      final radio = tester.widget<RadioGroup<Object?>>(
        find.byWidgetPredicate((w) => w is RadioGroup),
      );
      expect(radio.groupValue.toString(), contains('audioOnMobile'));
    });
  });
}
