import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_doctor/app/state.dart';
import 'package:navid_doctor/data/admin_data.dart';
import 'package:navid_doctor/data/audit_data.dart';
import 'package:navid_doctor/data/demo_data.dart';
import 'package:navid_doctor/data/overview_data.dart';
import 'package:navid_doctor/data/partners_data.dart';
import 'package:navid_doctor/data/rx_data.dart';
import 'package:navid_doctor/data/support_data.dart';
import 'package:navid_doctor/main.dart';
import 'package:navid_doctor/main_admin.dart' show NavidAdminApp;

void phoneSize(WidgetTester tester, {double height = 844}) {
  tester.view.physicalSize = Size(390 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> openToday(WidgetTester tester, {DoctorState? state}) async {
  phoneSize(tester, height: 1600);
  await tester.pumpWidget(
    NavidDoctorApp(
      state: state ?? DoctorState(signedIn: true),
      initialLocation: '/d/today',
    ),
  );
  await tester.pumpAndSettle();
}

/// For screens with a running clock, where pumpAndSettle never finishes.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<DoctorState> openNote(WidgetTester tester, String consultId) async {
  phoneSize(tester, height: 1200);
  final state = DoctorState(signedIn: true);
  await tester.pumpWidget(
    NavidDoctorApp(state: state, initialLocation: '/d/consult/$consultId/note'),
  );
  await tester.pumpAndSettle();
  return state;
}

Finder signButton() => find.widgetWithText(FilledButton, 'Sign note');

Future<DoctorState> openCall(WidgetTester tester, String consultId) async {
  phoneSize(tester);
  final state = DoctorState(signedIn: true);
  await tester.pumpWidget(
    NavidDoctorApp(state: state, initialLocation: '/d/consult/$consultId/call'),
  );
  await settle(tester);
  return state;
}

void main() {
  escalateTests();
  auditTests();
  labsTests();
  signupTests();
  pharmacyTests();
  adminTests();
  adminAuditTests();
  adminOverviewTests();
  supportTests();
  partnersTests();
  testWidgets('signs in with password then a 6-digit code', (tester) async {
    phoneSize(tester);
    final state = DoctorState();
    await tester.pumpWidget(NavidDoctorApp(state: state));
    await tester.pumpAndSettle();

    expect(find.text('Navid for doctors'), findsOneWidget);
    final cont = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.widget<FilledButton>(cont).onPressed, isNull);

    await tester.enterText(find.byType(TextField).at(0), 'MDCN/R/48213');
    await tester.enterText(find.byType(TextField).at(1), 'secret1');
    await tester.pump();
    await tester.tap(cont);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.text('Enter your code'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    await tester.tap(find.text('Verify and sign in'));
    await tester.pump();
    expect(find.text('That code is wrong or has expired.'), findsOneWidget);
    expect(state.signedIn, isFalse);

    await tester.enterText(find.byType(TextField), '482913');
    await tester.pump();
    await tester.tap(find.text('Verify and sign in'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(state.signedIn, isTrue);
    expect(find.text('Next up'), findsOneWidget);
  });

  testWidgets('back on the code step returns to the password step', (
    tester,
  ) async {
    phoneSize(tester);
    await tester.pumpWidget(NavidDoctorApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'MDCN/R/48213');
    await tester.enterText(find.byType(TextField).at(1), 'secret1');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('Today shows the patient waiting with allergy and flag', (
    tester,
  ) async {
    await openToday(tester);

    expect(find.text('Amara Okafor'), findsNWidgets(2));
    expect(find.text('In waiting room'), findsOneWidget);
    expect(find.text('Allergy: Penicillin'), findsOneWidget);
    expect(
      find.text('Safety check: Chest tightness on effort. No pain at rest.'),
      findsOneWidget,
    );
    expect(find.text('Sign the note for Halima'), findsOneWidget);
    expect(find.text('2 lab results to review'), findsOneWidget);
  });

  testWidgets('Start consult and Open chart open their screens', (
    tester,
  ) async {
    await openToday(tester);

    await tester.tap(find.text('Start consult'));
    await settle(tester);
    expect(find.text('Amara Okafor · 34 F'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await openToday(tester);

    await tester.tap(find.text('Open chart'));
    await tester.pumpAndSettle();
    expect(find.text('Patient chart'), findsOneWidget);
  });

  testWidgets('note alert opens the note, lab alert opens the inbox', (
    tester,
  ) async {
    await openToday(tester);

    await tester.tap(find.text('Sign the note for Halima'));
    await tester.pumpAndSettle();
    expect(find.text('Consult note'), findsOneWidget);
    expect(find.text('AI draft · check before signing'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('2 lab results to review'));
    await tester.pumpAndSettle();
    expect(find.text('Kidney function · eGFR 48 (low)'), findsOneWidget);
    expect(find.text('Requests · 4'), findsOneWidget);
  });

  testWidgets('switching off consults shows the offline banner', (
    tester,
  ) async {
    final state = DoctorState(signedIn: true);
    await openToday(tester, state: state);

    expect(find.text('Taking consults'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(state.online, isFalse);
    expect(find.text('Not taking consults'), findsOneWidget);
    expect(
      find.text("You're hidden from new same-day bookings."),
      findsOneWidget,
    );
  });

  testWidgets('signing out from Profile returns to sign-in', (tester) async {
    final state = DoctorState(signedIn: true);
    await openToday(tester, state: state);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(state.signedIn, isFalse);
    expect(find.text('Navid for doctors'), findsOneWidget);
  });

  testWidgets('signed-out users are sent to sign-in', (tester) async {
    phoneSize(tester);
    await tester.pumpWidget(NavidDoctorApp(initialLocation: '/d/today'));
    await tester.pumpAndSettle();
    expect(find.text('Navid for doctors'), findsOneWidget);
  });

  Future<DoctorState> openChart(WidgetTester tester, String id) async {
    phoneSize(tester, height: 2000);
    final state = DoctorState(signedIn: true);
    await tester.pumpWidget(
      NavidDoctorApp(state: state, initialLocation: '/d/patient/$id'),
    );
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('chart shows allergy, reason, vitals and admit button', (
    tester,
  ) async {
    final state = await openChart(tester, 'amara');

    expect(find.text('Amara Okafor'), findsOneWidget);
    expect(find.text('34 · Female · O+ · ID NV-20481'), findsOneWidget);
    expect(find.text('Allergy: Penicillin'), findsOneWidget);
    expect(
      find.text('“Chest feels tight when climbing stairs, 3 days”'),
      findsOneWidget,
    );
    expect(find.text('No shortness of breath'), findsOneWidget);
    expect(find.text('128/84'), findsOneWidget);
    expect(find.text('mmHg · high'), findsOneWidget);
    expect(find.text('Admit to consult'), findsOneWidget);
    expect(
      state.accessFor('amara').first.what,
      'Opened chart for booked consult',
    );

    await tester.tap(find.text('Admit to consult'));
    await settle(tester);
    expect(find.text('Amara Okafor · 34 F'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chart with no data shows empty states', (tester) async {
    await openChart(tester, 'musa');

    expect(find.text('No known allergies'), findsOneWidget);
    expect(find.text('No readings shared yet.'), findsOneWidget);
    expect(find.text('None reported.'), findsOneWidget);
    expect(find.text('This is their first consult.'), findsOneWidget);
    expect(find.text('Start consult'), findsOneWidget);
  });

  testWidgets('chart for a seen patient offers the note', (tester) async {
    await openChart(tester, 'halima');
    expect(find.text('Sign note'), findsOneWidget);
    await tester.tap(find.text('Sign note'));
    await tester.pumpAndSettle();
    expect(find.text('Consult note'), findsOneWidget);
  });

  testWidgets('access log and back buttons work', (tester) async {
    await openChart(tester, 'bola');
    await tester.tap(find.byTooltip('Who opened this chart'));
    await tester.pumpAndSettle();
    expect(find.text('Who opened this chart'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to chart'));
    await tester.pumpAndSettle();
    expect(find.text('Bola Adebayo'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Next up'), findsOneWidget);
  });

  testWidgets('tapping a row on Today opens that chart', (tester) async {
    await openToday(tester);
    await tester.tap(find.text('Bola Adebayo'));
    await tester.pumpAndSettle();
    expect(find.text('“Swollen ankles for a week”'), findsOneWidget);
    expect(find.text('Allergy: Sulfa drugs'), findsOneWidget);
  });

  testWidgets('unknown patient shows a not-found message', (tester) async {
    await openChart(tester, 'nobody');
    expect(find.text("We couldn't find that patient."), findsOneWidget);
  });

  testWidgets('call shows patient, clock and notes tab', (tester) async {
    await openCall(tester, 'c3');

    expect(find.text('Amara Okafor · 34 F'), findsOneWidget);
    expect(find.text('00:00 · good connection'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('00:03 · good connection'), findsOneWidget);
    expect(find.bySemanticsLabel('Your camera preview'), findsOneWidget);
    // The notes sheet starts small during the call.
    expect(find.text('What the patient says'), findsNothing);
    await openNotes(tester);
    expect(find.text('What the patient says'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Hide notes'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('What the patient says'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('recording starts only after the patient allows it', (
    tester,
  ) async {
    await openCall(tester, 'c3');

    await tester.tap(find.text('Ask to record'));
    await tester.pump();
    expect(find.text('Waiting for Amara · Cancel'), findsOneWidget);
    expect(find.text('Recording · Stop'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Recording · Stop'), findsOneWidget);

    await tester.tap(find.text('Recording · Stop'));
    await tester.pump();
    expect(find.text('Not recording · Ask again'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mic and camera buttons toggle', (tester) async {
    await openCall(tester, 'c3');

    await tester.tap(find.byTooltip('Mute microphone'));
    await tester.pump();
    expect(find.byTooltip('Unmute microphone'), findsOneWidget);

    await tester.tap(find.byTooltip('Turn camera off'));
    await tester.pump();
    expect(find.bySemanticsLabel('Your camera is off'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('audio consult has no camera', (tester) async {
    await openCall(tester, 'c4');
    expect(find.text('Audio call'), findsOneWidget);
    expect(find.byTooltip('Turn camera off'), findsNothing);
    expect(find.byTooltip('Mute microphone'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('history and files tabs show the patient record', (tester) async {
    await openCall(tester, 'c3');
    await openNotes(tester);

    await tester.tap(find.text('History'));
    await tester.pump();
    expect(find.text('Allergy: Penicillin'), findsOneWidget);

    await tester.tap(find.text('Files'));
    await tester.pump();
    expect(find.text('Full blood count.pdf'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ending the call keeps notes and moves to the note', (
    tester,
  ) async {
    final state = await openCall(tester, 'c3');
    await openNotes(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'What the patient says'),
      'Tight chest on stairs',
    );
    await tester.tap(find.byTooltip('End consult'));
    await settle(tester);
    expect(find.text('End consult with Amara?'), findsOneWidget);

    await tester.tap(find.text('Keep talking'));
    await settle(tester);
    expect(find.text('End consult with Amara?'), findsNothing);

    await tester.tap(find.byTooltip('End consult'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'End consult'));
    await tester.pumpAndSettle();

    expect(find.text('Consult note'), findsOneWidget);
    expect(state.consultById('c3').status, ConsultStatus.noteToSign);
    expect(state.notesFor('c3').subjective, 'Tight chest on stairs');
    expect(state.next?.patient.firstName, 'Bola');
    // The note starts from the AI draft plus what was typed in the call.
    expect(state.noteFor('c3').subjective, contains('settles with rest'));
    expect(state.noteFor('c3').subjective, endsWith('Tight chest on stairs'));
  });

  testWidgets('back button asks before leaving the call', (tester) async {
    await openCall(tester, 'c3');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('End consult with Amara?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('note signs only after AI check, a code and safety advice', (
    tester,
  ) async {
    final state = await openNote(tester, 'c2');
    expect(find.text('AI draft · check before signing'), findsOneWidget);
    expect(find.text('Needs: check the AI draft (S and O)'), findsOneWidget);
    expect(tester.widget<FilledButton>(signButton()).onPressed, isNull);

    await tester.tap(find.text('I’ve checked it'));
    await tester.pumpAndSettle();
    expect(find.text('AI draft checked by you. Edit freely.'), findsOneWidget);
    expect(find.text('Needs: a diagnosis code (Assessment)'), findsOneWidget);

    await tester.tap(find.text('Assessment'));
    await tester.pumpAndSettle();
    expect(
      find.text('Add at least one diagnosis code to sign the note.'),
      findsOneWidget,
    );
    await tester.tap(find.text('R00.2 Palpitations'));
    await tester.pumpAndSettle();
    expect(find.text('Main diagnosis'), findsOneWidget);
    expect(find.text('Needs: safety advice ticked (Plan)'), findsOneWidget);

    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Safety advice given'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(signButton()).onPressed, isNotNull);

    await tester.tap(signButton());
    await tester.pumpAndSettle();
    expect(find.text('Note signed and locked'), findsOneWidget);
    expect(state.consultById('c2').status, ConsultStatus.done);
    expect(state.notesToSign, isEmpty);
    expect(find.textContaining('R00.2 Palpitations'), findsOneWidget);
  });

  testWidgets('editing the AI draft is recorded', (tester) async {
    final state = await openNote(tester, 'c3');
    await tester.tap(find.text('I’ve checked it'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Subjective'),
      'Tight chest on stairs only.',
    );
    await tester.pumpAndSettle();
    expect(find.text('AI draft checked and edited by you.'), findsOneWidget);
    expect(state.noteFor('c3').aiEdited, isTrue);
    expect(state.noteFor('c3').subjective, 'Tight chest on stairs only.');

    await tester.tap(find.text('Objective'));
    await tester.pumpAndSettle();
    expect(
      find.text('Video exam only. Note what you could not check.'),
      findsOneWidget,
    );
    expect(find.text('128/84 mmHg'), findsOneWidget);
  });

  testWidgets('ICD-10 search adds a code, and it can be removed', (
    tester,
  ) async {
    final state = await openNote(tester, 'c3');
    await tester.tap(find.text('Assessment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hyperten');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Essential (primary) hypertension'));
    await tester.pumpAndSettle();
    expect(state.noteFor('c3').codes, ['I10']);
    expect(find.text('Main diagnosis'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No match. Try another word or code.'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove I10'));
    await tester.pumpAndSettle();
    expect(state.noteFor('c3').codes, isEmpty);
    expect(
      find.text('Add at least one diagnosis code to sign the note.'),
      findsOneWidget,
    );
  });

  testWidgets('a signed note opens locked and read-only', (tester) async {
    await openNote(tester, 'c1');
    expect(find.text('Note signed and locked'), findsOneWidget);
    expect(find.textContaining('at 9:20 AM'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Add addendum'), findsOneWidget);
  });

  group('Prescribe', () {
    Future<DoctorState> openRx(WidgetTester tester, String id) async {
      phoneSize(tester, height: 1800);
      final state = DoctorState(signedIn: true);
      await tester.pumpWidget(
        NavidDoctorApp(state: state, initialLocation: '/d/consult/$id/rx'),
      );
      await tester.pumpAndSettle();
      return state;
    }

    Future<void> pick(WidgetTester tester, String text) async {
      final f = find.text(text).first;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    FilledButton sendButton(WidgetTester tester) => tester.widget<FilledButton>(
      find
          .ancestor(
            of: find.byType(Icon).last,
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          )
          .first,
    );

    testWidgets('allergy match is a hard stop', (tester) async {
      await openRx(tester, 'c3');
      expect(find.text('Allergy: Penicillin'), findsOneWidget);
      await pick(tester, 'Amoxicillin');
      expect(find.text('Allergy: penicillin'), findsOneWidget);
      expect(find.text('Can’t send this'), findsOneWidget);
      expect(
        find.text('Blocked for safety. Change the medicine or dose.'),
        findsOneWidget,
      );
      expect(sendButton(tester).onPressed, isNull);
    });

    testWidgets('controlled medicine and high dose are blocked', (
      tester,
    ) async {
      await openRx(tester, 'c3');
      await pick(tester, 'Tramadol');
      expect(find.text('Controlled medicine'), findsOneWidget);
      expect(sendButton(tester).onPressed, isNull);

      await pick(tester, 'Amlodipine');
      expect(find.text('Can’t send this'), findsNothing);
      await pick(tester, '20 mg');
      expect(find.text('Above maximum dose'), findsOneWidget);
      expect(sendButton(tester).onPressed, isNull);
    });

    testWidgets('an interaction needs a reason, saved with the script', (
      tester,
    ) async {
      final state = await openRx(tester, 'c4');
      await pick(tester, 'Ibuprofen');
      expect(find.text('Interaction: Amlodipine 10 mg'), findsOneWidget);
      expect(find.text('Pick a reason first'), findsOneWidget);
      expect(sendButton(tester).onPressed, isNull);

      await pick(tester, 'No safer option');
      expect(find.text('Sign with override'), findsOneWidget);
      await tester.tap(find.text('Sign with override'));
      await tester.pumpAndSettle();
      expect(find.text('Prescription sent'), findsOneWidget);
      expect(
        state.prescriptionsFor('c4').single.overrideReason,
        'No safer option',
      );
    });

    testWidgets('same medicine shows it replaces the old one', (tester) async {
      await openRx(tester, 'c1');
      await pick(tester, 'Amlodipine');
      expect(find.text('Replaces Amlodipine 5 mg'), findsOneWidget);
      expect(find.text('Sign & send'), findsOneWidget);
    });

    testWidgets('a safe script sends a one-time code and shows on the note', (
      tester,
    ) async {
      phoneSize(tester, height: 1800);
      final state = DoctorState(signedIn: true);
      await tester.pumpWidget(
        NavidDoctorApp(state: state, initialLocation: '/d/consult/c3/note'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('None yet · tap to prescribe'));
      await tester.pumpAndSettle();
      expect(find.text('Prescribe'), findsOneWidget);

      await pick(tester, 'Atorvastatin');
      await tester.tap(find.text('Sign & send'));
      await tester.pumpAndSettle();
      expect(find.text('Prescription sent'), findsOneWidget);
      final rx = state.prescriptionsFor('c3').single;
      expect(rx.code, startsWith('RX-'));
      expect(find.text(rx.code), findsOneWidget);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Atorvastatin 10 mg · safety checked'), findsOneWidget);
    });
  });

  group('Inbox', () {
    Future<DoctorState> openInbox(WidgetTester tester) async {
      final state = DoctorState(signedIn: true);
      phoneSize(tester, height: 1600);
      await tester.pumpWidget(
        NavidDoctorApp(state: state, initialLocation: '/d/inbox'),
      );
      await tester.pumpAndSettle();
      return state;
    }

    testWidgets('urgent message comes first, with the AI note', (tester) async {
      final state = await openInbox(tester);
      expect(state.threads.first.from, 'Musa Ibrahim');
      expect(find.text('BP high · reply today'), findsOneWidget);
      expect(find.textContaining('Sorted by urgency with AI.'), findsOneWidget);
      expect(find.text('Messages · 2'), findsOneWidget);
      final musa = tester.getTopLeft(find.text('Musa Ibrahim')).dy;
      final amara = tester.getTopLeft(find.text('Amara Okafor')).dy;
      expect(musa, lessThan(amara));
    });

    testWidgets('opening a patient message marks it read and opens the chart', (
      tester,
    ) async {
      final state = await openInbox(tester);
      await tester.tap(find.text('Amara Okafor'));
      await tester.pumpAndSettle();
      expect(find.text('Patient chart'), findsOneWidget);
      expect(state.unreadThreads, 1);
    });

    testWidgets('swipe archives a message and undo brings it back', (
      tester,
    ) async {
      final state = await openInbox(tester);
      await tester.drag(find.text('Chinedu Eze'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('Chinedu Eze'), findsNothing);
      expect(find.text('Archived Chinedu Eze'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Chinedu Eze'), findsOneWidget);
      expect(state.threads.length, 5);
    });

    testWidgets('requests can be approved, declined and undone', (
      tester,
    ) async {
      final state = await openInbox(tester);
      await tester.tap(find.text('Requests · 4'));
      await tester.pumpAndSettle();
      expect(find.text('Priority'), findsOneWidget);

      await tester.tap(find.text('Approve refill'));
      await tester.pumpAndSettle();
      expect(
        find.text('Refill sent to pharmacy · patient told'),
        findsOneWidget,
      );
      expect(find.text('Requests · 3'), findsOneWidget);

      await tester.tap(find.text('Decline').last);
      await tester.pumpAndSettle();
      expect(find.text('Declined · patient notified'), findsOneWidget);
      expect(state.openRequests, 2);

      await tester.tap(find.text('Undo').last);
      await tester.pumpAndSettle();
      expect(state.openRequests, 3);
      expect(state.inboxCount, 5);
    });

    testWidgets('signing both lab results clears the alert on Today', (
      tester,
    ) async {
      final state = await openInbox(tester);
      state.decide('r2', true);
      state.decide('r3', true);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.textContaining('lab result'), findsNothing);
    });
  });

  group('Profile', () {
    Future<DoctorState> openProfile(WidgetTester tester) async {
      final state = DoctorState(signedIn: true);
      phoneSize(tester, height: 1600);
      await tester.pumpWidget(
        NavidDoctorApp(state: state, initialLocation: '/d/profile'),
      );
      await tester.pumpAndSettle();
      return state;
    }

    testWidgets('shows the doctor, fees and weekly hours', (tester) async {
      await openProfile(tester);
      expect(find.text('Dr. Tunde Bello'), findsOneWidget);
      expect(find.text('₦8,000'), findsOneWidget);
      expect(find.text('5 days · 40 h/week'), findsOneWidget);
      expect(find.text('30 min · ₦15,000'), findsOneWidget);
    });

    testWidgets('toggling days updates the hours', (tester) async {
      final state = await openProfile(tester);
      await tester.tap(find.bySemanticsLabel('Saturday'));
      await tester.pumpAndSettle();
      expect(find.text('6 days · 48 h/week'), findsOneWidget);
      expect(state.profile.days[5], isTrue);
    });

    testWidgets('turning off every consult type warns no one can book', (
      tester,
    ) async {
      final state = await openProfile(tester);
      expect(find.textContaining('can’t book you'), findsNothing);
      await tester.tap(find.byType(Switch).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();
      expect(state.profile.bookable, isFalse);
      expect(find.textContaining('can’t book you'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
    });

    testWidgets('fee can be changed, and bad amounts are refused', (
      tester,
    ) async {
      final state = await openProfile(tester);
      await tester.tap(find.byTooltip('Change chat consults fee'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '500');
      await tester.tap(find.text('Save fee'));
      await tester.pumpAndSettle();
      expect(find.text('Enter between ₦2,000 and ₦100,000'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '6500');
      await tester.tap(find.text('Save fee'));
      await tester.pumpAndSettle();
      expect(state.profile.chatFee, 6500);
      expect(find.text('Reply within 2 hours · ₦6,500'), findsOneWidget);
      expect(find.text('₦6,500'), findsOneWidget);
    });
  });
}

void escalateTests() {
  group('Escalate', () {
    Future<DoctorState> openEsc(WidgetTester tester, String id) async {
      phoneSize(tester, height: 2000);
      final state = DoctorState(signedIn: true);
      await tester.pumpWidget(
        NavidDoctorApp(
          state: state,
          initialLocation: '/d/consult/$id/escalate',
        ),
      );
      await tester.pumpAndSettle();
      return state;
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      final f = find.text(text).first;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('defaults to same-day with a prefilled note', (tester) async {
      await openEsc(tester, 'c1');
      expect(find.text('Chinedu Eze · 54 M'), findsOneWidget);
      expect(find.text('No known allergies · BP 142/90 today'), findsOneWidget);
      expect(find.text('Send referral & tell patient'), findsOneWidget);
      expect(
        find.text(
          'Blood pressure follow-up. BP 142/90 today. Please assess in person.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('emergency switches the button and turns on stay + contact', (
      tester,
    ) async {
      await openEsc(tester, 'c1');
      await tapText(tester, 'Emergency now');
      expect(find.text('Tell patient to call 112 now'), findsOneWidget);
      final switches = tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .toList();
      expect(switches.every((s) => s.value), isTrue);
    });

    testWidgets('needs at least one reason', (tester) async {
      await openEsc(tester, 'c1');
      await tapText(tester, 'Abnormal vitals');
      await tapText(tester, 'Needs physical exam');
      expect(find.text('Pick a reason first'), findsOneWidget);
      final btn = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Pick a reason first'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(btn.onPressed, isNull);
    });

    testWidgets('sending saves it and shows the SMS', (tester) async {
      final state = await openEsc(tester, 'c1');
      await tapText(tester, 'Greenfield Heart Clinic');
      await tapText(tester, 'Send referral & tell patient');
      expect(find.text('Referral sent · patient notified'), findsOneWidget);
      expect(
        find.text(
          'Chinedu, please go to Greenfield Heart Clinic today. '
          'They have your consult summary.',
        ),
        findsOneWidget,
      );
      expect(find.text('Back to call'), findsOneWidget);
      final e = state.escalationFor('c1')!;
      expect(e.facility.name, 'Greenfield Heart Clinic');
      expect(e.reasons, ['Abnormal vitals', 'Needs physical exam']);
    });

    testWidgets('emergency send shows the stay-with-them status', (
      tester,
    ) async {
      await openEsc(tester, 'c3');
      await tapText(tester, 'Emergency now');
      await tapText(tester, 'Tell patient to call 112 now');
      expect(find.text('Patient alerted · stay with them'), findsOneWidget);
      expect(find.text('Chidi Okafor (husband) alerted'), findsOneWidget);
    });
  });
}

void auditTests() {
  group('Access log', () {
    Future<DoctorState> openLog(
      WidgetTester tester,
      String id, {
      DoctorState? state,
    }) async {
      phoneSize(tester, height: 1600);
      final s = state ?? DoctorState(signedIn: true);
      await tester.pumpWidget(
        NavidDoctorApp(state: s, initialLocation: '/d/patient/$id/audit'),
      );
      await tester.pumpAndSettle();
      return s;
    }

    testWidgets('shows past entries, newest first', (tester) async {
      await openLog(tester, 'amara');
      expect(find.text('Amara Okafor · NV-20481'), findsOneWidget);
      expect(find.text('Opened chart without a booking'), findsOneWidget);
      expect(find.text('Viewed payments only'), findsOneWidget);
      final y1 = tester.getTopLeft(find.text('Opened chart without a booking'));
      final y2 = tester.getTopLeft(find.text('Added blood pressure 168/104'));
      expect(y1.dy < y2.dy, isTrue);
    });

    testWidgets('filters by kind', (tester) async {
      await openLog(tester, 'amara');
      await tester.ensureVisible(find.text('Emergency'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Emergency'));
      await tester.pumpAndSettle();
      expect(find.text('Opened chart without a booking'), findsOneWidget);
      expect(find.text('Viewed payments only'), findsNothing);
      await tester.ensureVisible(find.text('Changed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Changed'));
      await tester.pumpAndSettle();
      expect(find.text('Added blood pressure 168/104'), findsOneWidget);
      expect(find.text('Opened chart without a booking'), findsNothing);
    });

    testWidgets('opening the chart and prescribing are logged', (tester) async {
      final state = DoctorState(signedIn: true);
      state.logChartOpen('chinedu');
      state.sendPrescription(
        'c1',
        formulary.first,
        formulary.first.doses.first,
      );
      await openLog(tester, 'chinedu', state: state);
      expect(find.text('Opened chart for booked consult'), findsNWidgets(2));
      expect(
        find.text(
          'Prescribed ${formulary.first.name} '
          '${formulary.first.doses.first.label}',
        ),
        findsOneWidget,
      );
      expect(find.text('$doctorName · $doctorRole'), findsNWidgets(4));
    });

    testWidgets('export is for admins only', (tester) async {
      await openLog(tester, 'halima');
      expect(find.text('No one has opened this chart yet.'), findsOneWidget);
      await tester.tap(find.byTooltip('Export log'));
      await tester.pump();
      expect(
        find.text('Only admins can export the log as CSV.'),
        findsOneWidget,
      );
    });
  });
}

void labsTests() {
  group('Order labs', () {
    Future<DoctorState> openLabs(WidgetTester tester, String id) async {
      phoneSize(tester, height: 2400);
      final state = DoctorState(signedIn: true);
      await tester.pumpWidget(
        NavidDoctorApp(state: state, initialLocation: '/d/consult/$id/labs'),
      );
      await tester.pumpAndSettle();
      return state;
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      final f = find.text(text).first;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('nothing picked means nothing to send', (tester) async {
      await openLabs(tester, 'c3');
      expect(find.text('Pick at least one test'), findsOneWidget);
      final btn = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Send lab order'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(btn.onPressed, isNull);
    });

    testWidgets('add all picks the AI suggestions and totals them', (
      tester,
    ) async {
      await openLabs(tester, 'c3');
      expect(find.text('Suggested'), findsNWidgets(3));
      await tapText(tester, 'Add all');
      expect(find.text('Add all'), findsNothing);
      // ECG 15,000 + lipid 12,000 + FBC 6,500.
      expect(find.text('3 tests · ₦33,500 · fasting needed'), findsOneWidget);
    });

    testWidgets('home collection is off for heart tests', (tester) async {
      await openLabs(tester, 'c1');
      await tapText(tester, 'Full blood count');
      await tapText(tester, 'Home sample collection · +₦3,000');
      expect(find.text('1 test · ₦9,500'), findsOneWidget);
      await tapText(tester, 'ECG (12-lead)');
      expect(find.text('Heart tests need a lab visit'), findsOneWidget);
      expect(find.text('2 tests · ₦21,500'), findsOneWidget);
    });

    testWidgets('sending gives a code and shows on the note', (tester) async {
      final state = await openLabs(tester, 'c2');
      await tapText(tester, 'Thyroid (TSH)');
      await tapText(tester, 'Urgent');
      await tapText(tester, 'Send lab order');
      expect(find.text('Lab order sent'), findsOneWidget);
      final o = state.labOrdersFor('c2').single;
      expect(o.code, matches(RegExp(r'^LAB-[A-Z2-9]{3}-[A-Z2-9]{3}$')));
      expect(o.urgent, isTrue);
      expect(find.text(o.code), findsOneWidget);
      expect(state.accessFor('halima').first.what, 'Ordered Thyroid (TSH)');
      await tapText(tester, 'Done');
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Thyroid (TSH) · ${o.code}'), findsOneWidget);
    });
  });
}

void signupTests() {
  group('Signup', () {
    Future<DoctorState> openSignup(WidgetTester tester) async {
      phoneSize(tester, height: 2000);
      final state = DoctorState();
      await tester.pumpWidget(
        NavidDoctorApp(state: state, initialLocation: '/d/login'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply to join'));
      await tester.pumpAndSettle();
      return state;
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      final f = find.text(text).last;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> tapUpload(WidgetTester tester) async {
      final f = find.text('Upload').first;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> fillDetails(WidgetTester tester) async {
      await tester.enterText(
        find.widgetWithText(TextField, 'Full name (as on your licence)'),
        'Adaeze Nwosu',
      );
      await tester.tap(find.text('Specialty'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cardiology').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'MDCN folio number'),
        'mdcn/r/48213',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Phone'),
        '8031234567',
      );
      await tester.pumpAndSettle();
    }

    Future<void> toResult(WidgetTester tester) async {
      await fillDetails(tester);
      await tapText(tester, 'Continue');
      await tapUpload(tester);
      await tapUpload(tester);
      await tapText(tester, 'Continue');
      await tester.tap(find.byIcon(Symbols.face_rounded));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'NIN (National Identity Number)'),
        '12345678901',
      );
      await tapText(tester, 'Send application');
    }

    testWidgets('login opens step 1 and blocks empty details', (tester) async {
      await openSignup(tester);
      expect(find.text('Apply to join · step 1 of 4'), findsOneWidget);
      expect(find.text('Your details'), findsOneWidget);
      await tapText(tester, 'Continue');
      expect(find.text('Enter your first and last name'), findsOneWidget);
      expect(find.text('Pick a specialty'), findsOneWidget);
      expect(find.text('Use the format MDCN/R/12345'), findsOneWidget);
      expect(find.text('Apply to join · step 1 of 4'), findsOneWidget);
    });

    testWidgets('documents need both required uploads', (tester) async {
      await openSignup(tester);
      await fillDetails(tester);
      await tapText(tester, 'Continue');
      expect(find.text('Licence documents'), findsOneWidget);
      await tapText(tester, 'Continue');
      expect(
        find.text('Upload your registration certificate and 2026 licence.'),
        findsOneWidget,
      );
      await tapUpload(tester);
      await tapUpload(tester);
      expect(find.text('Uploaded · certificate.pdf'), findsOneWidget);
      await tapText(tester, 'Continue');
      expect(find.text('Confirm it’s you'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous step'));
      await tester.pumpAndSettle();
      expect(find.text('Licence documents'), findsOneWidget);
    });

    testWidgets('sending shows review, then approved signs in', (tester) async {
      final state = await openSignup(tester);
      await toResult(tester);
      expect(find.text('We’re checking your documents'), findsOneWidget);
      expect(find.text('Checking'), findsNWidgets(3));
      expect(state.signedIn, isFalse);
      await tapText(tester, 'Approved');
      expect(find.text('You’re approved'), findsOneWidget);
      expect(find.textContaining('Dr. Nwosu'), findsOneWidget);
      await tapText(tester, 'Set up my profile');
      expect(state.signedIn, isTrue);
    });

    testWidgets('needs changes sends you back to re-upload the licence', (
      tester,
    ) async {
      await openSignup(tester);
      await toResult(tester);
      await tapText(tester, 'Needs changes');
      expect(find.text('One thing to fix'), findsOneWidget);
      expect(find.text('Re-upload'), findsOneWidget);
      await tapText(tester, 'Upload a clearer photo');
      expect(find.text('Licence documents'), findsOneWidget);
      expect(find.text('Uploaded · certificate.pdf'), findsOneWidget);
      expect(find.text('Must not expire before 31 Dec 2026'), findsOneWidget);
    });
  });
}

void pharmacyTests() {
  group('Pharmacy', () {
    Future<DoctorState> openCheck(
      WidgetTester tester, {
      DoctorState? state,
    }) async {
      phoneSize(tester, height: 1400);
      final s = state ?? DoctorState();
      await tester.pumpWidget(
        NavidDoctorApp(state: s, initialLocation: '/d/login'),
      );
      await tester.pumpAndSettle();
      final link = find.text('Check a prescription code');
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      return s;
    }

    Future<void> check(WidgetTester tester, String code) async {
      await tester.enterText(find.byType(TextField), code);
      await tester.pump();
      await tester.tap(find.text('Check code'));
      await tester.pumpAndSettle();
    }

    testWidgets('a valid code shows the script, then closes once dispensed', (
      tester,
    ) async {
      await openCheck(tester);
      expect(find.text('Check a prescription'), findsOneWidget);
      // Lower case, no dashes still works.
      await check(tester, 'rx7k294q');
      expect(find.text('Real prescription'), findsOneWidget);
      expect(find.text('Amlodipine 10 mg tablets'), findsOneWidget);
      expect(find.text('Amara O. · 34 F'), findsOneWidget);
      expect(find.textContaining('Check the patient’s ID'), findsOneWidget);
      await tester.tap(find.text('Mark as dispensed'));
      await tester.pumpAndSettle();
      expect(
        find.text('Dispensed · the patient’s app is updated'),
        findsOneWidget,
      );
      expect(find.text('Dispensed just now · code closed'), findsOneWidget);
      // The same code now reads as used.
      await tester.tap(find.text('Check another code'));
      await tester.pumpAndSettle();
      await check(tester, 'RX-7K2-94Q');
      expect(find.text('Already dispensed. Don’t dispense.'), findsOneWidget);
      expect(find.textContaining('at this pharmacy'), findsOneWidget);
    });

    testWidgets('used, expired and unknown codes say do not dispense', (
      tester,
    ) async {
      await openCheck(tester);
      await tester.tap(find.text('See a used code'));
      await tester.pumpAndSettle();
      expect(find.text('Already dispensed. Don’t dispense.'), findsOneWidget);
      expect(find.text('Report a problem'), findsOneWidget);
      expect(find.text('Mark as dispensed'), findsNothing);
      await tester.tap(find.text('Check another code'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('See an expired code'));
      await tester.pumpAndSettle();
      expect(find.text('Expired. Don’t dispense.'), findsOneWidget);
      await tester.tap(find.text('Check another code'));
      await tester.pumpAndSettle();
      await check(tester, 'RX-AAA-AAA');
      expect(find.text('We can’t find this code'), findsOneWidget);
    });

    testWidgets('a code the doctor just sent can be checked', (tester) async {
      final state = DoctorState();
      final rx = state.sendPrescription(
        'c1',
        formulary.first,
        formulary.first.doses.first,
      );
      await openCheck(tester, state: state);
      await check(tester, rx.code);
      expect(find.text('Real prescription'), findsOneWidget);
      expect(find.text('${rx.label} tablets'), findsOneWidget);
      expect(find.textContaining('Dr. Tunde Bello'), findsOneWidget);
    });

    testWidgets('check is disabled until a code is typed', (tester) async {
      await openCheck(tester);
      final btn = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Check code'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(btn.onPressed, isNull);
    });
  });
}

void adminTests() {
  group('Admin approvals', () {
    Future<DoctorState> openAdmin(
      WidgetTester tester, {
      DoctorState? state,
      double width = 1440,
      double height = 1100,
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = state ?? DoctorState();
      await tester.pumpWidget(
        NavidAdminApp(state: s, initialLocation: '/admin/doctors'),
      );
      await tester.pumpAndSettle();
      return s;
    }

    Finder approve() => find.ancestor(
      of: find.text('Approve'),
      matching: find.byWidgetPredicate((w) => w is FilledButton),
    );

    testWidgets('desktop shows sidebar, list and detail; approve logs it', (
      tester,
    ) async {
      final state = await openAdmin(tester);
      expect(find.text('ADMIN'), findsOneWidget);
      expect(find.textContaining('5 waiting'), findsOneWidget);
      expect(find.text('Ready'), findsNWidgets(3));
      expect(find.text('Check failed'), findsNWidgets(2));
      // First applicant is open on the right.
      expect(find.text('Passed'), findsNWidgets(5));
      await tester.tap(approve());
      await tester.pumpAndSettle();
      expect(find.textContaining('Approved. The doctor gets an SMS'), findsOne);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.textContaining('4 waiting'), findsOneWidget);
      expect(state.adminLog.single.what, 'Approved: Dr. Chiamaka Eze');
    });

    testWidgets('a failed check turns approve off', (tester) async {
      await openAdmin(tester);
      await tester.tap(find.text('Dr. Ngozi Ibe'));
      await tester.pumpAndSettle();
      expect(find.text('Expired Mar 2026'), findsOneWidget);
      expect(tester.widget<FilledButton>(approve()).onPressed, isNull);
      expect(find.textContaining('Approve is off'), findsOneWidget);
    });

    testWidgets('ask for a document suggests the failed one', (tester) async {
      final state = await openAdmin(tester);
      await tester.tap(find.text('Dr. Yusuf Abdullahi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ask for a new document'));
      await tester.pumpAndSettle();
      expect(find.text('Which document do you need?'), findsOneWidget);
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Asked for: Medical indemnity cover'),
        findsOneWidget,
      );
      expect(find.text('Asked for more'), findsOneWidget);
      expect(state.decisionFor('a2')!.decision, Decision.askedMore);
    });

    testWidgets('reject needs a reason, and cancel changes nothing', (
      tester,
    ) async {
      final state = await openAdmin(tester);
      await tester.tap(find.text('Reject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(state.decisionFor('a1'), isNull);
      await tester.tap(find.text('Reject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sanction on the MDCN list'));
      await tester.tap(find.widgetWithText(FilledButton, 'Reject').last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Rejected: Sanction on the MDCN list'),
        findsOneWidget,
      );
      expect(state.adminLog.single.note, 'Sanction on the MDCN list');
    });

    testWidgets('phone shows the list, then the detail on its own', (
      tester,
    ) async {
      await openAdmin(tester, width: 390, height: 1400);
      expect(find.text('ADMIN'), findsNothing);
      expect(find.text('Checks'), findsNothing);
      await tester.tap(find.text('Dr. Sani Musa'));
      await tester.pumpAndSettle();
      expect(find.text('Checks'), findsOneWidget);
      await tester.tap(find.byTooltip('Back to applications'));
      await tester.pumpAndSettle();
      expect(find.text('Checks'), findsNothing);
    });

    testWidgets('a signup lands at the top of the queue', (tester) async {
      final state = DoctorState();
      state.submitApplication(
        name: 'Adaeze Nwosu',
        specialty: 'Cardiology',
        folio: 'MDCN/R/40001',
      );
      await openAdmin(tester, state: state);
      expect(find.textContaining('6 waiting'), findsOneWidget);
      expect(find.text('Dr. Adaeze Nwosu'), findsNWidgets(2));
      expect(find.text('Cardiology · Just now'), findsOneWidget);
    });
  });
}

void adminAuditTests() {
  group('Admin audit log', () {
    Future<DoctorState> openLog(
      WidgetTester tester, {
      DoctorState? state,
      double width = 1440,
      double height = 1400,
      String at = '/admin/audit',
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = state ?? DoctorState();
      await tester.pumpWidget(NavidAdminApp(state: s, initialLocation: at));
      await tester.pumpAndSettle();
      return s;
    }

    testWidgets('desktop shows the whole log with filters and search', (
      tester,
    ) async {
      await openLog(tester);
      expect(find.text('ADMIN'), findsOneWidget);
      expect(find.text('8 entries'), findsOneWidget);
      expect(find.text('Record'), findsOneWidget);
      await tester.tap(find.text('Admin actions'));
      await tester.pumpAndSettle();
      expect(find.text('Showing 2 of 8'), findsOneWidget);
      expect(find.text('Rejected: Dr. Paul Okon'), findsOneWidget);
      await tester.tap(find.text('All'));
      await tester.enterText(find.byType(TextField), 'amara');
      await tester.pumpAndSettle();
      expect(find.text('Showing 3 of 8'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'nobody here');
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing matches'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('8 entries'), findsOneWidget);
    });

    testWidgets('a decision and a chart open both land in the log', (
      tester,
    ) async {
      final state = DoctorState();
      state.logChartOpen('halima');
      await openLog(tester, state: state, at: '/admin/doctors');
      await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Audit log'));
      await tester.pumpAndSettle();
      expect(find.text('10 entries'), findsOneWidget);
      expect(find.text('Approved: Dr. Chiamaka Eze'), findsOneWidget);
      expect(find.text('Halima Sule'), findsOneWidget);
      expect(state.auditTrail.first.area, AuditArea.application);
    });

    testWidgets('export copies CSV and is logged itself', (tester) async {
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
      final state = await openLog(tester);
      await tester.tap(find.text('Emergency'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();
      expect(copied, startsWith('When,Who,Action,Note,Record,Area,Kind\n'));
      expect(copied!.split('\n'), hasLength(2));
      expect(find.textContaining('Copied 1 entry as CSV'), findsOneWidget);
      expect(
        state.auditTrail.first.entry.what,
        'Exported the audit log as CSV',
      );
    });

    testWidgets('phone shows a list and opens from approvals', (tester) async {
      await openLog(tester, width: 390, at: '/admin/doctors');
      await tester.tap(find.byTooltip('Audit log'));
      await tester.pumpAndSettle();
      expect(find.text('ADMIN'), findsNothing);
      expect(find.text('Record'), findsNothing);
      expect(find.text('Amara Okafor · Chart'), findsNWidgets(3));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Doctor approvals'), findsOneWidget);
    });

    test('CSV escapes commas, quotes and line breaks', () {
      const item = AuditItem(
        record: 'Ade, Bisi',
        area: AuditArea.chart,
        entry: AccessEntry(
          kind: AccessKind.view,
          icon: Symbols.visibility_rounded,
          who: 'Dr. "Tee"',
          what: 'Opened chart',
          when: 'Today\n2:24 PM',
        ),
      );
      final row = auditCsv([item]).split('\n').last;
      expect(row, startsWith('Today 2:24 PM,"Dr. ""Tee""'));
      expect(row, endsWith(',Opened chart,,"Ade, Bisi",Chart,Viewed'));
    });
  });
}

void adminOverviewTests() {
  group('Admin overview', () {
    Future<DoctorState> openOverview(
      WidgetTester tester, {
      DoctorState? state,
      double width = 1440,
      double height = 1100,
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = state ?? DoctorState();
      await tester.pumpWidget(
        NavidAdminApp(state: s, initialLocation: '/admin'),
      );
      await tester.pumpAndSettle();
      return s;
    }

    testWidgets('shows numbers, funnel and queues; period switches them', (
      tester,
    ) async {
      await openOverview(tester);
      expect(find.text('ADMIN'), findsOneWidget);
      expect(find.text('412'), findsOneWidget);
      expect(find.text('Off target'), findsNWidgets(2));
      expect(find.text('520 · 100%'), findsOneWidget);
      expect(find.textContaining('Biggest drop is at payment'), findsOne);
      expect(find.text('5 doctors to review'), findsOneWidget);
      expect(find.text('Oldest waiting 2 days · target 48 h'), findsOneWidget);
      await tester.tap(find.text('30 days'));
      await tester.pumpAndSettle();
      expect(find.text('11,930'), findsOneWidget);
      expect(find.text('15,400 · 100%'), findsOneWidget);
    });

    testWidgets('doctor queue opens approvals and counts decisions', (
      tester,
    ) async {
      await openOverview(tester);
      await tester.tap(find.text('5 doctors to review'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('4 doctors to review'), findsOneWidget);
      expect(find.text('Oldest waiting 1 day · target 48 h'), findsOneWidget);
    });

    testWidgets('partner queue is live and opens partners', (tester) async {
      await openOverview(tester);
      expect(find.text('1 paused · 1 running late'), findsOneWidget);
      await tester.tap(find.text('2 partner issues'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha Pharmacy · Ring Road'), findsOneWidget);
    });

    testWidgets('phone stacks everything; doctor app has no admin link', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(NavidDoctorApp(state: DoctorState()));
      await tester.pumpAndSettle();
      expect(find.text('Admin console'), findsNothing);
      await tester.pumpWidget(NavidAdminApp(state: DoctorState()));
      await tester.pumpAndSettle();
      expect(find.text('ADMIN'), findsNothing);
      expect(find.text('Needs a person'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Audit log'));
      await tester.pumpAndSettle();
      expect(find.text('8 entries'), findsOneWidget);
    });

    test('helpers', () {
      expect(withCommas(15400), '15,400');
      expect(withCommas(381), '381');
      expect(biggestDrop(funnelCounts[Period.today]!), 2);
    });
  });
}

void supportTests() {
  group('Support & refunds', () {
    Future<DoctorState> openSupport(
      WidgetTester tester, {
      double width = 1440,
      double height = 1400,
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = DoctorState();
      await tester.pumpWidget(
        NavidAdminApp(state: s, initialLocation: '/admin/support'),
      );
      await tester.pumpAndSettle();
      return s;
    }

    Finder primary(String label) => find.widgetWithText(FilledButton, label);

    testWidgets('full refund under the limit is sent and logged', (
      tester,
    ) async {
      final s = await openSupport(tester);
      expect(find.text('23 open · 4 urgent · 6 refund requests'), findsOne);
      expect(find.text('REFUND · #4400'), findsOneWidget);
      expect(find.text('Full · ₦8,000'), findsOneWidget);
      expect(find.text('Half · ₦4,000'), findsOneWidget);
      await tester.tap(primary('Send refund'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Refund sent to the original payment'),
        findsOne,
      );
      expect(find.text('22 open · 4 urgent · 5 refund requests'), findsOne);
      expect(s.statusFor('t1'), TicketStatus.done);
      final log = s.auditTrail.first;
      expect(log.area, AuditArea.support);
      expect(log.entry.what, 'Sent a refund');
      expect(log.entry.note, '₦8,000');
      expect(log.isAdmin, isTrue);
    });

    testWidgets('free consult changes the button and outcome', (tester) async {
      await openSupport(tester);
      await tester.tap(find.text('Free new consult instead'));
      await tester.pumpAndSettle();
      await tester.tap(primary('Give free consult'));
      await tester.pumpAndSettle();
      expect(
        find.text('Free consult credit added. Patient told by SMS.'),
        findsOne,
      );
    });

    testWidgets('refund over ₦20,000 waits for a second admin', (tester) async {
      final s = await openSupport(tester);
      await tester.tap(find.text('Specialist never joined the call'));
      await tester.pumpAndSettle();
      expect(find.textContaining('second admin must approve'), findsOne);
      await tester.tap(primary('Ask a second admin'));
      await tester.pumpAndSettle();
      expect(s.statusFor('t4'), TicketStatus.waiting);
      expect(find.textContaining('waiting for a second admin'), findsOne);
      expect(s.auditTrail.first.entry.note, '₦25,000');
      // Half is under the limit, but the ticket is already waiting.
      s.resolveTicket('t4', choice: RefundChoice.half);
      expect(s.statusFor('t4'), TicketStatus.waiting);
    });

    testWidgets('clinical complaint goes to the medical director', (
      tester,
    ) async {
      await openSupport(tester);
      await tester.tap(find.text('Complaints'));
      await tester.pumpAndSettle();
      expect(find.text('Amara Okafor'), findsNothing);
      expect(find.textContaining('Support can’t judge it'), findsOne);
      expect(find.text('Full · ₦8,000'), findsNothing);
      await tester.tap(primary('Send to medical director'));
      await tester.pumpAndSettle();
      expect(find.textContaining('call within 24 hours'), findsOne);
      expect(find.text('22 open · 3 urgent · 6 refund requests'), findsOne);
    });

    testWidgets('reply keeps the ticket open and blocks payment details', (
      tester,
    ) async {
      final s = await openSupport(tester);
      await tester.tap(find.text('Reply and keep open'));
      await tester.pumpAndSettle();
      expect(find.text('Write a reply first.'), findsOne);
      await tester.enterText(
        find.byType(TextField),
        'Please send your card number so we can refund',
      );
      await tester.tap(find.text('Reply and keep open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Never ask for card, bank'), findsOne);
      expect(s.repliesFor('t1'), isEmpty);
      await tester.enterText(
        find.byType(TextField),
        'Sorry about that. We can book you a new time.',
      );
      await tester.tap(find.text('Reply and keep open'));
      await tester.pumpAndSettle();
      expect(
        find.text('Reply sent by SMS and in the app. Ticket stays open.'),
        findsOne,
      );
      expect(s.statusFor('t1'), TicketStatus.replied);
      expect(find.text('23 open · 4 urgent · 6 refund requests'), findsOne);
      expect(primary('Send refund'), findsOne);
    });

    testWidgets('phone shows list then ticket; overview links here', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        NavidAdminApp(state: DoctorState(), initialLocation: '/admin'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('23 open tickets'));
      await tester.pumpAndSettle();
      expect(find.text('Support & refunds'), findsOne);
      expect(find.text('REFUND · #4400'), findsNothing);
      await tester.tap(find.text('Halima Bako'));
      await tester.pumpAndSettle();
      expect(find.text('REFUND · #4402'), findsOne);
      expect(find.text('Full · ₦12,000'), findsOne);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Back to tickets'));
      await tester.pumpAndSettle();
      expect(find.text('Halima Bako'), findsOne);
    });

    test('payment-detail check', () {
      expect(asksForPaymentDetails('What is your CVV?'), isTrue);
      expect(asksForPaymentDetails('Send me your OTP'), isTrue);
      expect(asksForPaymentDetails('Your refund is on the way'), isFalse);
      expect(asksForPaymentDetails('We pinned your ticket'), isFalse);
    });
  });
}

void partnersTests() {
  group('Pharmacies & labs', () {
    Future<DoctorState> openPartners(
      WidgetTester tester, {
      double width = 1440,
      double height = 1100,
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = DoctorState();
      await tester.pumpWidget(
        NavidAdminApp(state: s, initialLocation: '/admin/partners'),
      );
      await tester.pumpAndSettle();
      return s;
    }

    testWidgets('table shows statuses; labs tab switches columns', (
      tester,
    ) async {
      final s = await openPartners(tester);
      expect(find.text('Codes scanned (7 days)'), findsOneWidget);
      expect(find.text('Active'), findsNWidgets(3));
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(s.visibleToPatients('p3'), isFalse);
      expect(s.visibleToPatients('p1'), isTrue);
      await tester.tap(find.text('Labs'));
      await tester.pumpAndSettle();
      expect(find.text('Avg. result time'), findsOneWidget);
      expect(find.text('Late: target is 48 h'), findsOneWidget);
      expect(find.text('HealthPlus · Lekki'), findsNothing);
    });

    testWidgets('pause needs a reason, hides the partner and is logged', (
      tester,
    ) async {
      final s = await openPartners(tester);
      await tester.tap(find.bySemanticsLabel('Pause HealthPlus · Lekki'));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Pause partner');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.text(pauseReasons.first));
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(s.partnerStatus('p1'), PartnerStatus.paused);
      expect(s.visibleToPatients('p1'), isFalse);
      expect(find.textContaining('hidden from patients now'), findsOne);
      expect(find.text('Paused'), findsNWidgets(2));
      final log = s.auditTrail.first;
      expect(log.area, AuditArea.partner);
      expect(log.entry.what, 'Paused HealthPlus · Lekki');
      expect(log.entry.note, pauseReasons.first);
      await tester.tap(find.bySemanticsLabel('Resume HealthPlus · Lekki'));
      await tester.pumpAndSettle();
      expect(s.partnerStatus('p1'), PartnerStatus.active);
      expect(s.auditTrail.first.entry.what, 'Resumed HealthPlus · Lekki');
    });

    testWidgets('pending partner goes live only with all four in', (
      tester,
    ) async {
      final s = await openPartners(tester);
      await tester.tap(find.bySemanticsLabel('Review Bayo Chemists'));
      await tester.pumpAndSettle();
      final live = find.widgetWithText(FilledButton, 'Make live');
      expect(tester.widget<FilledButton>(live).onPressed, isNull);
      expect(s.activatePartner('p5'), isFalse);
      await tester.tap(find.bySemanticsLabel('Mark Premises licence received'));
      await tester.pumpAndSettle();
      await tester.tap(live);
      await tester.pumpAndSettle();
      expect(find.textContaining('is live'), findsOne);
      expect(s.partnerStatus('p5'), PartnerStatus.active);
      expect(s.auditTrail.first.entry.what, 'Made Bayo Chemists live');
    });

    testWidgets('add partner shows what is needed', (tester) async {
      await openPartners(tester);
      await tester.tap(find.text('Add partner'));
      await tester.pumpAndSettle();
      expect(find.textContaining('They stay Pending until all four'), findsOne);
    });

    testWidgets('phone shows cards; sidebar count is live', (tester) async {
      final s = await openPartners(tester, width: 390, height: 2400);
      expect(find.text('Codes scanned (7 days)'), findsNWidgets(5));
      expect(tester.takeException(), isNull);
      s.resumePartner('p3');
      expect(s.partnerIssues, 1);
    });
  });
}

/// Swipes the in-call notes sheet open (it starts small).
Future<void> openNotes(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Show notes'));
  await tester.pump(const Duration(milliseconds: 400));
}
