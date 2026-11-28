import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_doctor/app/state.dart';
import 'package:navid_doctor/data/demo_data.dart';
import 'package:navid_doctor/main.dart';

Future<DoctorState> openConsole(
  WidgetTester tester, {
  double width = 1440,
  double height = 900,
  String location = '/d/console',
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

/// The call clock keeps ticking, so pumpAndSettle never finishes.
Future<void> tick(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  group('Consult console', () {
    testWidgets('wide screen shows sidebar and all three panes', (
      tester,
    ) async {
      await openConsole(tester);
      expect(find.text('CLINIC'), findsOneWidget);
      expect(find.text('Waiting room'), findsOneWidget);
      expect(find.text('Start consult with Amara'), findsOneWidget);
      expect(find.text('Reason for visit'), findsOneWidget);
      expect(find.text('Allergy: Penicillin'), findsOneWidget);
      // Queue holds the waiting patient and the two booked later.
      expect(find.text('Bola Adebayo'), findsOneWidget);
      expect(find.text('Musa Ibrahim'), findsOneWidget);
      expect(find.text('Chinedu Eze'), findsNothing);
    });

    testWidgets('picking a booked patient shows their chart', (tester) async {
      await openConsole(tester);
      await tester.tap(find.text('Bola Adebayo'));
      await tester.pumpAndSettle();
      expect(find.text('Allergy: Sulfa drugs'), findsOneWidget);
      expect(find.text('Bola hasn’t joined yet.'), findsOneWidget);
      expect(find.text('Swollen ankles for a week'), findsOneWidget);
    });

    testWidgets('search filters the waiting room', (tester) async {
      await openConsole(tester);
      await tester.enterText(find.byType(TextField).first, 'musa');
      await tester.pumpAndSettle();
      // Only the chart still shows the selected patient.
      expect(find.text('Amara Okafor'), findsOneWidget);
      expect(find.text('Musa Ibrahim'), findsWidgets);
      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No one matches “zzz”.'), findsOneWidget);
    });

    testWidgets('start, mute, end moves to the note', (tester) async {
      final state = await openConsole(tester);
      await tester.tap(find.text('Start consult with Amara'));
      await tick(tester);
      expect(find.textContaining('In consult ·'), findsOneWidget);
      expect(find.bySemanticsLabel('Mute microphone'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Mute microphone'));
      await tick(tester);
      expect(find.bySemanticsLabel('Unmute microphone'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'End'));
      await tick(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'End consult'));
      await tester.pumpAndSettle();
      expect(state.consultById('c3').status, ConsultStatus.noteToSign);
      expect(find.text('Sign note'), findsWidgets);
    });

    testWidgets('notes typed in the chart are saved', (tester) async {
      final state = await openConsole(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'What the patient says'),
        'Tight chest on stairs',
      );
      await tester.pump();
      expect(state.notesFor('c3').subjective, 'Tight chest on stairs');
    });

    testWidgets('vitals and history tabs', (tester) async {
      await openConsole(tester);
      await tester.tap(find.text('Vitals'));
      await tester.pumpAndSettle();
      expect(find.text('128/84'), findsOneWidget);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Malaria. Treated with artemether.'), findsOneWidget);
    });

    testWidgets('online toggle in the sidebar', (tester) async {
      final state = await openConsole(tester);
      await tester.tap(find.bySemanticsLabel('Online, taking consults'));
      await tester.pumpAndSettle();
      expect(state.online, isFalse);
      expect(find.text('Away'), findsOneWidget);
    });

    testWidgets('below 1024 px the panes become tabs', (tester) async {
      await openConsole(tester, width: 800, height: 1100);
      expect(find.text('CLINIC'), findsNothing);
      expect(find.text('Amara Okafor'), findsOneWidget);
      expect(find.text('Reason for visit'), findsNothing);
      await tester.tap(find.text('Amara Okafor'));
      await tester.pumpAndSettle();
      expect(find.text('Start consult with Amara'), findsOneWidget);
      await tester.tap(find.text('Chart'));
      await tester.pumpAndSettle();
      expect(find.text('Reason for visit'), findsOneWidget);
    });

    testWidgets('deep link selects that consult', (tester) async {
      await openConsole(tester, location: '/d/consult/c5');
      expect(find.text('Review ECG results'), findsOneWidget);
    });
  });
}
