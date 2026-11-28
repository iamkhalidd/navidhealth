import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';

/// Bottom navigation for the doctor's three tabs: Today, Inbox, Profile.
class DoctorShell extends StatelessWidget {
  const DoctorShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final count = AppScope.of(context).inboxCount;
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavidNavBar(
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) =>
              shell.goBranch(i, initialLocation: i == shell.currentIndex),
          destinations: [
            const NavigationDestination(
              icon: Icon(Symbols.today_rounded),
              selectedIcon: Icon(Symbols.today_rounded, fill: 1),
              label: 'Today',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: count > 0,
                label: Text('$count'),
                child: Icon(Symbols.inbox_rounded),
              ),
              selectedIcon: Badge(
                isLabelVisible: count > 0,
                label: Text('$count'),
                child: Icon(Symbols.inbox_rounded, fill: 1),
              ),
              label: 'Inbox',
            ),
            const NavigationDestination(
              icon: Icon(Symbols.person_rounded),
              selectedIcon: Icon(Symbols.person_rounded, fill: 1),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}
