import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_patient/app/state.dart';
import 'package:navid_patient/main.dart';

Future<AppState> openWeb(
  WidgetTester tester,
  String location, {
  double width = 1440,
  double height = 1000,
  AppState? state,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = state ?? AppState(signedIn: true);
  await tester.pumpWidget(NavidApp(state: s, initialLocation: location));
  await tester.pumpAndSettle();
  return s;
}

void main() {
  group('Web home', () {
    testWidgets('shows next consult, actions, doctors and side cards', (
      tester,
    ) async {
      await openWeb(tester, '/web/home');
      expect(find.text('Amara Okafor'), findsOneWidget);
      expect(find.text('NEXT CONSULT · STARTS IN 25 MIN'), findsOneWidget);
      expect(find.text('Join waiting room'), findsOneWidget);
      expect(find.text('2 unread messages'), findsOneWidget);
      expect(find.text('Doctors online now'), findsOneWidget);
      expect(find.text('128/84'), findsOneWidget);
      expect(find.text('Lipid panel due by Thursday'), findsOneWidget);
      expect(find.text('Search doctors, symptoms'), findsOneWidget);
    });

    testWidgets('ticking a medicine is kept in app state', (tester) async {
      final state = await openWeb(tester, '/web/home');
      expect(state.medsTaken, {'asp'});
      await tester.tap(find.text('Amlodipine 5 mg'));
      await tester.pumpAndSettle();
      expect(state.medsTaken, containsAll(['asp', 'aml']));
      await tester.tap(find.text('Aspirin 75 mg'));
      await tester.pumpAndSettle();
      expect(state.medsTaken, {'aml'});
    });

    testWidgets('Join waiting room asks for consent first', (tester) async {
      await openWeb(tester, '/web/home');
      await tester.tap(find.text('Join waiting room'));
      await tester.pumpAndSettle();
      expect(find.text('Before your consult'), findsOneWidget);
    });

    testWidgets('narrow: bottom tabs instead of header links', (tester) async {
      await openWeb(tester, '/web/home', width: 600, height: 1600);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Search doctors, symptoms'), findsNothing);
      await tester.tap(find.text('Messages'));
      await tester.pumpAndSettle();
      expect(find.text('Dr. Sarah Lin'), findsOneWidget);
    });
  });

  group('Web messages', () {
    testWidgets('opens first thread, marks it read, sends a reply', (
      tester,
    ) async {
      final state = await openWeb(tester, '/web/messages');
      expect(state.unreadMessages, 0);
      expect(find.text('Online · replies in ~5 min'), findsOneWidget);
      expect(find.text('YOUR DOCTOR'), findsOneWidget);
      expect(find.text('Lipid panel request'), findsOneWidget);
      final send = find.widgetWithText(FilledButton, 'Send');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.enterText(
        find.byType(TextField).last,
        'Thank you, doctor. I will book the test today.',
      );
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(state.chatSent['adeyemi'], [
        'Thank you, doctor. I will book the test today.',
      ]);
      // In the thread and as the list preview.
      expect(
        find.textContaining('I will book the test today.'),
        findsNWidgets(2),
      );
    });

    testWidgets('switching threads', (tester) async {
      await openWeb(tester, '/web/messages');
      await tester.tap(find.text('Dr. Tunde Bello'));
      await tester.pumpAndSettle();
      expect(find.text('In consults until 1 PM'), findsOneWidget);
      expect(find.text('No files yet.'), findsOneWidget);
    });

    testWidgets('home badge clears after reading', (tester) async {
      final state = await openWeb(tester, '/web/home');
      expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Messages, 2 unread'));
      await tester.pumpAndSettle();
      expect(state.unreadMessages, 0);
      expect(find.bySemanticsLabel('Messages, 2 unread'), findsNothing);
    });

    testWidgets('narrow: list, then thread with back', (tester) async {
      final state = await openWeb(
        tester,
        '/web/messages',
        width: 600,
        height: 1400,
      );
      // List only; nothing read yet.
      expect(state.unreadMessages, 2);
      expect(find.text('Online · replies in ~5 min'), findsNothing);
      await tester.tap(find.text('Dr. Kemi Adeyemi'));
      await tester.pumpAndSettle();
      expect(find.text('Online · replies in ~5 min'), findsOneWidget);
      expect(state.unreadMessages, 0);
      await tester.tap(find.byTooltip('Back to messages'));
      await tester.pumpAndSettle();
      expect(find.text('Online · replies in ~5 min'), findsNothing);
    });
  });
}
