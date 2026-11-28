import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tokens.dart';

/// Bottom navigation for the four main tabs: Home, Doctors, Health, Profile.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _tabs = [
    (Symbols.home_rounded, 'Home'),
    (Symbols.person_search_rounded, 'Doctors'),
    (Symbols.monitor_heart_rounded, 'Health'),
    (Symbols.person_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavidNavBar(
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) =>
              shell.goBranch(i, initialLocation: i == shell.currentIndex),
          destinations: [
            for (final (icon, label) in _tabs)
              NavigationDestination(
                icon: Icon(icon),
                selectedIcon: Icon(icon, fill: 1),
                label: label,
              ),
          ],
        ),
      ),
    );
  }
}
