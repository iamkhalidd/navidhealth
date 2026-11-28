import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_doctor/app/state.dart';
import 'package:navid_doctor/main.dart';

Future<DoctorState> openPage(
  WidgetTester tester,
  String location, {
  double width = 1440,
  double height = 900,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = DoctorState(signedIn: true);
  await tester.pumpWidget(
    NavidDoctorApp(state: state, initialLocation: location),
  );
  await tester.pumpAndSettle();
  return state;
}

void main() {
  group('Web inbox', () {
    testWidgets('shows list and the first open item', (tester) async {
      final state = await openPage(tester, '/d/web/inbox');
      expect(find.text('CLINIC'), findsOneWidget);
      expect(find.textContaining('need your action'), findsOneWidget);
      // Urgent lab result opens first.
      expect(find.text('Sign & share result'), findsOneWidget);
      expect(find.text('eGFR 48 (low)'), findsOneWidget);
      await tester.tap(find.text('Sign & share result'));
      await tester.pumpAndSettle();
      expect(state.decisionOn('r2'), isTrue);
      expect(
        find.text('Done · sent to the patient and logged in their chart'),
        findsOneWidget,
      );
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(state.decisionOn('r2'), isNull);
    });

    testWidgets('filters and replying to a message', (tester) async {
      final state = await openPage(tester, '/d/web/inbox');
      await tester.tap(find.textContaining('Refills'));
      await tester.pumpAndSettle();
      expect(find.text('Amlodipine 5 mg · 30 days'), findsWidgets);
      expect(find.text('Musa Ibrahim'), findsNothing);

      await tester.tap(find.textContaining('Messages'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Musa Ibrahim').first);
      await tester.pumpAndSettle();
      expect(state.unreadIn(state.threads.firstWhere((t) => t.id == 't2')), 0);
      await tester.tap(find.text('Please book a video consult'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      await tester.pumpAndSettle();
      expect(find.text('Please book a video consult'), findsNWidgets(2));
    });

    testWidgets('narrow: list then detail', (tester) async {
      await openPage(tester, '/d/web/inbox', width: 800, height: 1100);
      expect(find.text('CLINIC'), findsNothing);
      await tester.tap(find.text('Halima Sule'));
      await tester.pumpAndSettle();
      expect(find.text('Issue note'), findsOneWidget);
      await tester.tap(find.byTooltip('Back to inbox'));
      await tester.pumpAndSettle();
      expect(find.text('Issue note'), findsNothing);
    });
  });

  group('Web schedule', () {
    testWidgets('week grid with today’s consults', (tester) async {
      await openPage(tester, '/d/web/schedule');
      expect(find.textContaining('23 – 29 November 2026'), findsOneWidget);
      expect(find.text('Wed 25'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('Amara Okafor, Wed')));
      await tester.pumpAndSettle();
      expect(find.text('Priority · review before consult'), findsOneWidget);
      await tester.tap(find.text('Open consult'));
      await tester.pumpAndSettle();
      expect(find.text('Start consult with Amara'), findsOneWidget);
    });

    testWidgets('next week is empty, This week comes back', (tester) async {
      await openPage(tester, '/d/web/schedule');
      await tester.tap(find.byTooltip('Next week'));
      await tester.pumpAndSettle();
      expect(find.textContaining('30 November – 6 December'), findsOneWidget);
      expect(find.text('No consults booked this week yet.'), findsOneWidget);
      await tester.tap(find.text('This week'));
      await tester.pumpAndSettle();
      expect(find.textContaining('23 – 29 November'), findsOneWidget);
    });

    testWidgets('narrow: day chips and list', (tester) async {
      await openPage(tester, '/d/web/schedule', width: 800, height: 1100);
      expect(
        find.bySemanticsLabel(RegExp('Bola Adebayo, Wed')),
        findsOneWidget,
      );
      await tester.tap(find.text('Sat 28'));
      await tester.pumpAndSettle();
      expect(find.text('Day off.'), findsOneWidget);
    });
  });

  group('Web settings', () {
    testWidgets('changes are a draft until saved', (tester) async {
      final state = await openPage(tester, '/d/web/settings', height: 1800);
      expect(find.text('Up to date'), findsOneWidget);
      expect(find.text('40 hours a week · WAT'), findsOneWidget);
      await tester.tap(find.text('Saturday'));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(find.text('48 hours a week · WAT'), findsOneWidget);
      expect(state.profile.days[5], isFalse);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(state.profile.days[5], isTrue);
      expect(find.text('All changes saved'), findsOneWidget);
    });

    testWidgets('fee editor and consult switch', (tester) async {
      final state = await openPage(tester, '/d/web/settings', height: 1800);
      await tester.tap(find.text('₦15,000'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '20000');
      await tester.tap(find.text('Save fee'));
      await tester.pumpAndSettle();
      expect(find.text('₦20,000'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Offer Chat consult'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(state.profile.videoFee, 20000);
      expect(state.profile.chat, isFalse);
    });

    testWidgets('sidebar moves between web pages', (tester) async {
      await openPage(tester, '/d/web/settings', height: 1800);
      await tester.tap(find.bySemanticsLabel('Schedule'));
      await tester.pumpAndSettle();
      expect(find.text('Edit hours'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Inbox')));
      await tester.pumpAndSettle();
      expect(find.textContaining('need your action'), findsOneWidget);
    });
  });
}
