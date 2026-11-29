import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';
import 'package:navid_ui/navid_ui.dart';

import 'app/admin_router.dart';
import 'app/state.dart';
import 'app/token_store.dart';

/// The admin website. Build with
/// `flutter build web -t lib/main_admin.dart --dart-define=NAVID_API=...`.
/// Left out, it runs on demo data.
const apiAddress = String.fromEnvironment('NAVID_API');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = apiAddress.isEmpty
      ? null
      : NavidApi(
          baseUrl: Uri.parse(apiAddress),
          tokens: SecureTokenStore(),
          platform: 'web',
        );
  final state = DoctorState(api: api, adminApp: true);
  await state.restoreSession();
  runApp(NavidAdminApp(state: state));
}

class NavidAdminApp extends StatefulWidget {
  NavidAdminApp({
    super.key,
    DoctorState? state,
    this.initialLocation = '/admin',
  }) : state = state ?? DoctorState(adminApp: true);

  final DoctorState state;
  final String initialLocation;

  @override
  State<NavidAdminApp> createState() => _NavidAdminAppState();
}

class _NavidAdminAppState extends State<NavidAdminApp> {
  late final GoRouter _router = buildAdminRouter(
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
        title: 'Navid Admin',
        debugShowCheckedModeBanner: false,
        theme: buildNavidTheme(doctor: true),
        routerConfig: _router,
      ),
    );
  }
}
