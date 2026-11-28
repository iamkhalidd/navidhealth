import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_doctor/app/state.dart';
import 'package:navid_doctor/data/demo_data.dart';
import 'package:navid_doctor/main.dart';

import 'widget_test.dart' show phoneSize, openToday, settle;

void main() {
  Future<DoctorState> open(
    WidgetTester tester,
    String location, {
    double height = 1800,
  }) async {
    phoneSize(tester, height: height);
    final state = DoctorState(signedIn: true);
    await tester.pumpWidget(
      NavidDoctorApp(state: state, initialLocation: location),
    );
    await settle(tester);
    return state;
  }

  testWidgets('Today shows an empty day with a way online', (tester) async {
    await openToday(tester);
    await tester.ensureVisible(find.text('Demo: show an empty day'));
    await tester.tap(find.text('Demo: show an empty day'));
    await tester.pumpAndSettle();
    expect(find.text('No consults booked today'), findsOneWidget);
    expect(find.text('Edit availability'), findsOneWidget);
  });

  testWidgets('allergy stop offers alternatives and a reasoned override', (
    tester,
  ) async {
    await open(tester, '/d/consult/c3/rx');
    await tester.tap(find.text('Amoxicillin').first);
    await tester.pumpAndSettle();
    expect(find.text('Choose an alternative'), findsOneWidget);
    expect(
      find.text('Macrolide antibiotic · no allergy match'),
      findsOneWidget,
    );
    expect(find.text('Can’t send this'), findsOneWidget);

    await tester.ensureVisible(find.text('Override with a reason'));
    await tester.tap(find.text('Override with a reason'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Allergy record is wrong'));
    await tester.tap(find.text('Allergy record is wrong'));
    await tester.pumpAndSettle();
    expect(find.text('Can’t send this'), findsNothing);
  });

  testWidgets('picking the alternative clears the allergy stop', (
    tester,
  ) async {
    await open(tester, '/d/consult/c3/rx');
    await tester.tap(find.text('Amoxicillin').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.text('Macrolide antibiotic · no allergy match'),
    );
    await tester.tap(find.text('Macrolide antibiotic · no allergy match'));
    await tester.pumpAndSettle();
    expect(find.text('Choose an alternative'), findsNothing);
    expect(find.text('Can’t send this'), findsNothing);
  });

  testWidgets('patient not joined: no-show unlocks after 10 minutes', (
    tester,
  ) async {
    final state = await open(
      tester,
      '/d/consult/c1/call?demo=nojoin',
      height: 844,
    );
    final first = state.consults
        .firstWhere((c) => c.id == 'c1')
        .patient
        .firstName;
    expect(find.text('Waiting for $first to join'), findsOneWidget);
    expect(find.text('$first hasn’t joined yet'), findsOneWidget);
    expect(find.textContaining('Mark as no-show in'), findsOneWidget);

    await tester.pump(const Duration(seconds: 16));
    expect(find.text('Mark as no-show'), findsOneWidget);
    await tester.tap(find.text('Mark as no-show'));
    await settle(tester);
    expect(
      state.consults.firstWhere((c) => c.id == 'c1').status,
      ConsultStatus.noShow,
    );
  });

  testWidgets('offline during a consult keeps notes and offers a phone call', (
    tester,
  ) async {
    await open(tester, '/d/consult/c1/call?demo=offline', height: 844);
    expect(
      find.text('Connection lost · notes are saved on this phone'),
      findsOneWidget,
    );
    expect(find.textContaining('Reconnecting call… attempt'), findsOneWidget);
    expect(find.text('Call patient by phone'), findsOneWidget);
    expect(find.text('Escalate care'), findsOneWidget);

    await tester.tap(find.text('Demo: back online'));
    await settle(tester);
    expect(find.text('Escalate care'), findsNothing);
    expect(find.byType(Scaffold), findsWidgets);
  });
}
