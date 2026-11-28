import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter/foundation.dart';
import 'package:navid_api/navid_api.dart';

import 'app/router.dart';
import 'app/state.dart';
import 'app/theme.dart';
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
  final state = AppState(api: api);
  await state.restoreSession();
  runApp(
    NavidApp(
      state: state,
      initialLocation: state.signedIn
          ? '/splash?next=/home'
          : '/splash?next=/welcome',
    ),
  );
}

class NavidApp extends StatefulWidget {
  NavidApp({
    super.key,
    AppState? state,
    this.initialLocation = '/welcome',
    this.livePoll,
  }) : state = state ?? AppState();

  final AppState state;
  final String initialLocation;

  /// Tests: how often live screens check the server.
  final Duration? livePoll;

  @override
  State<NavidApp> createState() => _NavidAppState();
}

class _NavidAppState extends State<NavidApp> {
  late final GoRouter _router = buildRouter(
    widget.state,
    initialLocation: widget.initialLocation,
    livePoll: widget.livePoll,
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
      child: ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) => MaterialApp.router(
          title: 'Navid',
          debugShowCheckedModeBanner: false,
          theme: buildNavidTheme(),
          routerConfig: _router,
          // Text size from Display settings, on top of the phone's own, capped.
          builder: (context, child) {
            final scale = widget.state.textScale;
            if (scale == null || child == null) {
              return child ?? const SizedBox();
            }
            final media = MediaQuery.of(context);
            final base = media.textScaler.scale(1);
            final total = (base * scale).clamp(1.0, 2.0);
            return MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(total)),
              child: child,
            );
          },
        ),
      ),
    );
  }
}
