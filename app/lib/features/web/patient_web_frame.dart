import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart' show NavidMark;

import '../../app/state.dart';
import '../../app/tokens.dart';

enum PatientWebPage { home, messages }

/// Desktop layout for patient web pages: a top header with the main links
/// at 840 px and up, a bottom NavigationBar below that.
class PatientWebFrame extends StatelessWidget {
  const PatientWebFrame({
    super.key,
    required this.page,
    required this.builder,
    this.showSearch = false,
  });

  final PatientWebPage page;
  final bool showSearch;
  final Widget Function(BuildContext context, bool wide) builder;

  static const _links = [
    ('Home', '/web/home', Symbols.home_rounded),
    ('Find a doctor', '/doctors', Symbols.stethoscope_rounded),
    ('Records', '/health', Symbols.favorite_rounded),
    ('Messages', '/web/messages', Symbols.chat_rounded),
  ];

  int get _index => page == PatientWebPage.home ? 0 : 3;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 840;
        return Scaffold(
          backgroundColor: NavidColors.bg,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _Header(
                  wide: wide,
                  index: _index,
                  unreadMessages: app.unreadMessages,
                  unreadNotifs: app.unreadCount,
                  showSearch: showSearch && box.maxWidth >= 1100,
                ),
                Expanded(child: builder(context, wide)),
              ],
            ),
          ),
          bottomNavigationBar: wide
              ? null
              : NavidNavBar(
                  child: NavigationBar(
                    selectedIndex: _index,
                    onDestinationSelected: (i) => context.go(_links[i].$2),
                    destinations: [
                      for (final (label, _, icon) in _links)
                        NavigationDestination(
                          icon: label == 'Messages' && app.unreadMessages > 0
                              ? Badge(
                                  label: Text('${app.unreadMessages}'),
                                  child: Icon(icon),
                                )
                              : Icon(icon),
                          selectedIcon: Icon(icon, fill: 1),
                          label: label == 'Find a doctor' ? 'Doctors' : label,
                        ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.wide,
    required this.index,
    required this.unreadMessages,
    required this.unreadNotifs,
    required this.showSearch,
  });

  final bool wide;
  final int index;
  final int unreadMessages;
  final int unreadNotifs;
  final bool showSearch;

  @override
  Widget build(BuildContext context) {
    final logo = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const NavidMark(size: 34),
        const SizedBox(width: 8),
        Text(
          'Navid',
          style: jakarta(20, FontWeight.w600, color: NavidColors.forest),
        ),
      ],
    );
    final bell = Tooltip(
      message: unreadNotifs > 0
          ? 'Notifications, $unreadNotifs unread'
          : 'Notifications',
      child: _SquareButton(
        onTap: () => context.push('/notifications'),
        child: Badge(
          isLabelVisible: unreadNotifs > 0,
          smallSize: 8,
          backgroundColor: NavidColors.lime,
          child: const Icon(
            Symbols.notifications_rounded,
            size: 20,
            color: NavidColors.forest,
          ),
        ),
      ),
    );
    final profile = Semantics(
      label: 'Profile',
      button: true,
      excludeSemantics: true,
      child: Material(
        color: NavidColors.lime,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => context.go('/profile'),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Text(
                'AO',
                style: jakarta(14, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
          ),
        ),
      ),
    );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 40 : 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: NavidColors.line)),
      ),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 24),
          if (wide)
            Expanded(
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final (i, (label, route, _))
                      in PatientWebFrame._links.indexed)
                    _NavLink(
                      label: label,
                      selected: i == index,
                      badge: label == 'Messages' ? unreadMessages : 0,
                      onTap: () => context.go(route),
                    ),
                ],
              ),
            )
          else
            const Spacer(),
          if (showSearch) ...[
            SizedBox(
              width: 280,
              child: TextField(
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => context.go('/doctors?focus=1'),
                onTap: () => context.go('/doctors?focus=1'),
                readOnly: true,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search doctors, symptoms',
                  prefixIcon: const Icon(Symbols.search_rounded, size: 18),
                  filled: true,
                  fillColor: NavidColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: NavidColors.lineStrong),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: NavidColors.lineStrong),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
          ],
          bell,
          const SizedBox(width: 12),
          profile,
        ],
      ),
    );
  }
}

class _NavLink extends StatelessWidget {
  const _NavLink({
    required this.label,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    label: badge > 0 ? '$label, $badge unread' : label,
    excludeSemantics: true,
    child: Material(
      color: selected ? NavidColors.mintStrong : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: jakarta(
                  14,
                  selected ? FontWeight.w600 : FontWeight.w600,
                  color: selected ? NavidColors.forest : NavidColors.muted,
                ),
              ),
              if (badge > 0) ...[
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  height: 20,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: NavidColors.lime,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$badge',
                    style: jakarta(
                      11,
                      FontWeight.w600,
                      color: NavidColors.forest,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _SquareButton extends StatelessWidget {
  const _SquareButton({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: NavidColors.line),
    ),
    child: InkWell(
      customBorder: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      onTap: onTap,
      child: SizedBox(width: 44, height: 44, child: Center(child: child)),
    ),
  );
}

/// White rounded card used on patient web pages.
class WebCard extends StatelessWidget {
  const WebCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.color = Colors.white,
    this.bordered = true,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final bool bordered;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: bordered
          ? const BorderSide(color: NavidColors.line)
          : BorderSide.none,
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// Rounded-square initials avatar.
class InitialsBox extends StatelessWidget {
  const InitialsBox(
    this.initials, {
    super.key,
    this.size = 48,
    this.color = NavidColors.mintStrong,
    this.textColor = NavidColors.forest,
    this.online = false,
  });

  final String initials;
  final double size;
  final Color color;
  final Color textColor;
  final bool online;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(size * 0.32),
          ),
          child: Text(
            initials,
            style: jakarta(size * 0.32, FontWeight.w600, color: textColor),
          ),
        ),
        if (online)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: NavidColors.lime,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
      ],
    ),
  );
}
