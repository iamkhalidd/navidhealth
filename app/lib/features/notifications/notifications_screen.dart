import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/page.dart';

/// Inbox of reminders, doctor replies, results and payments.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _unreadOnly = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (!app.isDemo) Future.microtask(app.loadNotifications);
  }

  /// Demo notifications have no kind; their id says what they are.
  IconData _icon(AppNotification n) => switch (n.kind.isEmpty ? n.id : n.kind) {
    'starts' || 'consult' => Symbols.videocam_rounded,
    'message' => Symbols.chat_rounded,
    'rx' => Symbols.local_pharmacy_rounded,
    'labs' || 'lab' => Symbols.labs_rounded,
    'urgent' => Symbols.emergency_rounded,
    'account' => Symbols.person_rounded,
    _ => Symbols.receipt_long_rounded,
  };

  void _open(AppNotification n) {
    final app = AppScope.read(context);
    app.markRead(n.id);
    final route = n.route == '/waiting' ? app.joinRoute : n.route;
    if (route.startsWith('/health') || route == '/home') {
      context.go(route);
    } else {
      context.push(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final unread = app.unreadCount;
    final shown = app.notifications
        .where((n) => !_unreadOnly || n.unread)
        .toList();
    final today = shown.where((n) => n.today).toList();
    final earlier = shown.where((n) => !n.today).toList();

    return Scaffold(
      appBar: pageBar(
        context,
        title: 'Notifications',
        actions: [
          TextButton(
            onPressed: unread == 0 ? null : app.markAllRead,
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Row(
            children: [
              for (final (v, label) in [
                (false, 'All'),
                (true, 'Unread · $unread'),
              ]) ...[
                Semantics(
                  selected: _unreadOnly == v,
                  button: true,
                  child: Material(
                    color: _unreadOnly == v ? NavidColors.forest : Colors.white,
                    shape: StadiumBorder(
                      side: _unreadOnly == v
                          ? BorderSide.none
                          : const BorderSide(color: Color(0xFFDCE3D6)),
                    ),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => setState(() => _unreadOnly = v),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        child: Text(
                          label,
                          style: jakarta(
                            13,
                            FontWeight.w700,
                            color: _unreadOnly == v
                                ? Colors.white
                                : NavidColors.forest,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (app.notificationsError != null && app.notifications.isEmpty)
            NoteBox(
              tone: NoteTone.warn,
              icon: Symbols.wifi_off_rounded,
              text: app.notificationsError!,
              action: TextButton(
                onPressed: app.loadNotifications,
                child: const Text('Try again'),
              ),
            )
          else if (app.notificationsLoading && app.notifications.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Column(
                children: [
                  const Icon(
                    Symbols.notifications_off_rounded,
                    size: 48,
                    color: NavidColors.faint,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'You’re all caught up',
                    style: jakarta(
                      16,
                      FontWeight.w700,
                      color: NavidColors.forest,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'New reminders and doctor replies will appear here.',
                    textAlign: TextAlign.center,
                    style: jakarta(
                      13,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          for (final (title, items) in [('Today', today), ('Earlier', earlier)])
            if (items.isNotEmpty) ...[
              Text(
                title,
                style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
              ),
              const SizedBox(height: 8),
              for (final n in items) ...[
                _NotifCard(n: n, icon: _icon(n), onTap: () => _open(n)),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 16),
            ],
        ],
      ),
    );
  }
}

class _NotifCard extends StatelessWidget {
  const _NotifCard({required this.n, required this.icon, required this.onTap});
  final AppNotification n;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strong = icon == Symbols.videocam_rounded;
    final tile = switch (icon) {
      Symbols.videocam_rounded => NavidColors.lime,
      Symbols.chat_rounded => NavidColors.limeSoft,
      Symbols.emergency_rounded => NavidColors.dangerSoft,
      _ => NavidColors.mint,
    };
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: n.unread
            ? const BorderSide(color: Color(0xFFC9E6A6), width: 1.5)
            : const BorderSide(color: NavidColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tile,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  fill: strong ? 1 : 0,
                  color: icon == Symbols.emergency_rounded
                      ? NavidColors.danger
                      : NavidColors.forest,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.title,
                      style: jakarta(
                        14,
                        FontWeight.w700,
                        color: NavidColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      n.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      n.time,
                      style: jakarta(
                        11,
                        FontWeight.w600,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                label: n.unread ? 'Unread' : null,
                child: Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: n.unread ? NavidColors.forest : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
