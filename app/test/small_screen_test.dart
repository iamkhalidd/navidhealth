import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_patient/app/state.dart';
import 'package:navid_patient/data/demo_data.dart';
import 'package:navid_patient/main.dart';

/// S-Small: the base phone is 360 × 740, and text must survive 200%.
void main() {
  const routes = [
    '/home',
    '/doctors',
    '/pay',
    '/health',
    '/profile',
    '/chat',
    '/triage',
    '/data',
  ];

  for (final scale in [1.0, 2.0]) {
    for (final route in routes) {
      testWidgets('$route fits 360 px at ${(scale * 100).round()}% text', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360 * 3, 740 * 3);
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final overflows = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          final text = d.exceptionAsString();
          if (text.contains('overflowed')) {
            overflows.add(text.split('\n').first);
          } else {
            old?.call(d);
          }
        };
        addTearDown(() => FlutterError.onError = old);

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
        await tester.pumpWidget(NavidApp(state: state, initialLocation: route));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        FlutterError.onError = old;
        expect(overflows, isEmpty, reason: overflows.toSet().join('\n'));
      });
    }
  }
}
