import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';
import 'package:navid_ui/navid_ui.dart';

import 'app/router.dart';
import 'app/state.dart';
import 'app/token_store.dart';

/// The API address, e.g. --dart-define=NAVID_API=http://10.0.2.2:18080 on the
/// Android emulator. Left out, the app runs on demo data.
const apiAddress = String.fromEnvironment('NAVID_API');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = apiAddress.isEmpty
      ? null
      : NavidApi(
          baseUrl: Uri.parse(apiAddress),
          tokens: SecureTokenStore(),
          platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
        );
  final state = DoctorState(api: api);
  await state.restoreSession();
  runApp(
    NavidDoctorApp(
      state: state,
      initialLocation: state.signedIn ? '/d/today' : '/d/login',
    ),
  );
}

class NavidDoctorApp extends StatefulWidget {
  NavidDoctorApp({
    super.key,
    DoctorState? state,
    this.initialLocation = '/d/login',
  }) : state = state ?? DoctorState();

  final DoctorState state;
  final String initialLocation;

  @override
  State<NavidDoctorApp> createState() => _NavidDoctorAppState();
}

class _NavidDoctorAppState extends State<NavidDoctorApp> {
  late final GoRouter _router = buildRouter(
    widget.state,
    initialLocation: widget.initialLocation,
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: MaterialApp.router(
        title: 'Navid Doctor',
        debugShowCheckedModeBanner: false,
        theme: buildNavidTheme(doctor: true),
        routerConfig: _router,
      ),
    );
  }
}
