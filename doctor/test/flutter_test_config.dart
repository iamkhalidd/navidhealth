import 'dart:async';

import 'package:navid_ui/navid_ui.dart';

/// Runs before every test file: stops looping animations so
/// pumpAndSettle can settle.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  PulseDot.animate = false;
  await testMain();
}
