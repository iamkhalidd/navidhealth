import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';

/// Doctor web pages that are built. The rest show a demo note.
enum WebPage { consults, schedule, inbox, settings }

/// Patients in the console queue: in the waiting room or booked for later.
List<Consult> consoleQueue(DoctorState state) => state.consults
    .where(
      (c) =>
          c.status == ConsultStatus.waiting ||
          c.status == ConsultStatus.upcoming,
    )
    .toList();

/// Dark side menu for the doctor's wide-screen pages.
class DoctorSidebar extends StatelessWidget {
  const DoctorSidebar({super.key, required this.current});
  final WebPage current;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final waiting = consoleQueue(state)
        .where((c) => c.status == ConsultStatus.waiting)
        .length;
    final toSign = state.notesToSign;

    Widget item(
      IconData icon,
      String label, {
      WebPage? page,
      VoidCallback? onTap,
      int? count,
    }) {
      final on = page != null && page == current;
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Semantics(
          selected: on,
          button: true,
          label: count != null && count > 0 ? '$label, $count' : label,
          excludeSemantics: true,
          child: Material(
            color: on ? NavidColors.forest2 : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: on
                  ? null
                  : onTap ??
                        () => showDemoNote(context, '$label isn’t built yet.'),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      fill: on ? 1 : 0,
                      color: on ? Colors.white : NavidColors.limeSoft,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: jakarta(
                          14,
                          on ? FontWeight.w600 : FontWeight.w600,
                          color: on ? Colors.white : NavidColors.limeSoft,
                        ),
                      ),
                    ),
                    if (count != null && count > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: NavidColors.lime,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '$count',
                          style: jakarta(
                            12,
                            FontWeight.w600,
                            color: NavidColors.forest,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 232,
      color: NavidColors.forest,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: NavidColors.lime,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Symbols.health_and_safety_rounded,
                    size: 22,
                    color: NavidColors.forest,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Navid',
                  style: jakarta(20, FontWeight.w600, color: Colors.white),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'CLINIC',
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(
                      11,
                      FontWeight.w600,
                      color: NavidColors.lime,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            item(
              Symbols.stethoscope_rounded,
              'Consults',
              page: WebPage.consults,
              count: waiting,
              onTap: () => context.go('/d/console'),
            ),
            item(
              Symbols.today_rounded,
              'Today',
              onTap: () => context.go('/d/today'),
            ),
            item(
              Symbols.calendar_month_rounded,
              'Schedule',
              page: WebPage.schedule,
              onTap: () => context.go('/d/web/schedule'),
            ),
            item(Symbols.groups_rounded, 'Patients'),
            item(
              Symbols.inbox_rounded,
              'Inbox',
              page: WebPage.inbox,
              count: state.inboxCount,
              onTap: () => context.go('/d/web/inbox'),
            ),
            item(Symbols.prescriptions_rounded, 'Prescriptions'),
            item(
              Symbols.edit_note_rounded,
              'Notes to sign',
              count: toSign.length,
              onTap: toSign.isEmpty
                  ? () => showDemoNote(context, 'No notes to sign.')
                  : () => context.push('/d/consult/${toSign.first.id}/note'),
            ),
            item(
              Symbols.settings_rounded,
              'Settings',
              page: WebPage.settings,
              onTap: () => context.go('/d/web/settings'),
            ),
            const Spacer(),
            _DoctorCard(online: state.online),
          ],
        ),
      ),
    );
  }
}

class _DoctorCard extends StatelessWidget {
  const _DoctorCard({required this.online});
  final bool online;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: NavidColors.forest2,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: NavidColors.lime,
              child: Text(
                'TB',
                style: jakarta(13, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    doctorName,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(13, FontWeight.w600, color: Colors.white),
                  ),
                  Text(
                    'Cardiology',
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.limeSoft,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Semantics(
          toggled: online,
          label: online ? 'Online, taking consults' : 'Away',
          excludeSemantics: true,
          button: true,
          child: Material(
            color: online ? NavidColors.lime : NavidColors.forest,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => AppScope.read(context).setOnline(!online),
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Symbols.circle_rounded,
                      size: 10,
                      color: online ? NavidColors.forest : NavidColors.muted,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      online ? 'Online' : 'Away',
                      style: jakarta(
                        13,
                        FontWeight.w600,
                        color: online ? NavidColors.forest : Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Page frame for the doctor's wide-screen pages: sidebar from 1200 px,
/// a title row with actions, and the body. [builder] gets `wide` (>= 1024).
class WebFrame extends StatelessWidget {
  const WebFrame({
    super.key,
    required this.page,
    required this.title,
    required this.subtitle,
    required this.builder,
    this.actions = const [],
  });
  final WebPage page;
  final String title;
  final String subtitle;
  final List<Widget> actions;
  final Widget Function(BuildContext context, bool wide) builder;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: NavidColors.surfaceAlt,
    body: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1024;
        final menu = box.maxWidth >= 1200;
        final pad = wide ? 24.0 : 12.0;
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: jakarta(22, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
        );
        final back = IconButton(
          tooltip: 'Back to Today',
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/d/today'),
          icon: const Icon(Symbols.arrow_back_rounded),
          color: NavidColors.forest,
        );
        final header = wide
            ? Row(
                children: [
                  if (!menu) ...[back, const SizedBox(width: 4)],
                  Expanded(child: heading),
                  ...actions,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      back,
                      const SizedBox(width: 4),
                      Expanded(child: heading),
                    ],
                  ),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: actions,
                    ),
                  ],
                ],
              );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (menu) DoctorSidebar(current: page),
            Expanded(
              child: SafeArea(
                left: !menu,
                child: Padding(
                  padding: EdgeInsets.all(pad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      SizedBox(height: wide ? 20 : 12),
                      Expanded(child: builder(context, wide)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// White rounded card used on the web pages.
class WebPane extends StatelessWidget {
  const WebPane({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: NavidColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// Round initials avatar.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar(this.initials, {super.key, this.size = 40});
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      color: NavidColors.mint,
      shape: BoxShape.circle,
    ),
    child: Text(
      initials,
      style: jakarta(size * 0.34, FontWeight.w600, color: NavidColors.forest),
    ),
  );
}
