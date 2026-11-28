import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';
import '../../data/inbox_data.dart';

/// Messages and requests (refills, lab results, sick notes) that need the
/// doctor. Urgent items come first. Swipe a message to archive it, with undo.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key, this.showRequests = false});

  /// Open on the Requests tab, e.g. from the lab alert on Today.
  final bool showRequests;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  late int _tab = widget.showRequests ? 1 : 0;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (!app.isDemo) app.loadInbox();
  }

  @override
  void didUpdateWidget(InboxScreen old) {
    super.didUpdateWidget(old);
    if (widget.showRequests != old.showRequests && widget.showRequests) {
      _tab = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Inbox',
                        style: display(
                          24,
                          FontWeight.w800,
                          color: NavidColors.forest,
                        ).copyWith(letterSpacing: -0.7),
                      ),
                    ),
                  ),
                  _ProfileButton(online: app.online),
                ],
              ),
              const SizedBox(height: 14),
              _Tabs(
                selected: _tab,
                labels: [
                  'Messages · ${app.unreadThreads}',
                  'Requests · ${app.openRequests}',
                ],
                onPick: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 14),
              if (app.inboxError case final error?) ...[
                _LoadError(message: error, onRetry: app.loadInbox),
                const SizedBox(height: 14),
              ],
              if (!app.inboxLoaded && app.inboxError == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_tab == 0)
                const _Messages()
              else
                const _Requests(),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: NavidColors.dangerSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({required this.online});
  final bool online;

  @override
  Widget build(BuildContext context) {
    final initials = doctorName
        .replaceFirst('Dr. ', '')
        .split(' ')
        .map((w) => w[0])
        .join();
    return Semantics(
      button: true,
      label: 'Your profile and availability',
      excludeSemantics: true,
      child: Material(
        color: NavidColors.forest,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => context.go('/d/profile'),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Center(
                  child: Text(
                    initials,
                    style: jakarta(14, FontWeight.w800, color: Colors.white),
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: online ? NavidColors.lime : NavidColors.faint,
                      shape: BoxShape.circle,
                      border: Border.all(color: NavidColors.bg, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({
    required this.selected,
    required this.labels,
    required this.onPick,
  });

  final int selected;
  final List<String> labels;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: NavidColors.line,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          for (final (i, label) in labels.indexed)
            Expanded(
              child: Semantics(
                selected: i == selected,
                button: true,
                child: Material(
                  color: i == selected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => onPick(i),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Text(
                          label,
                          style: jakarta(
                            13,
                            FontWeight.w700,
                            color: i == selected
                                ? NavidColors.forest
                                : NavidColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Messages extends StatelessWidget {
  const _Messages();

  void _open(BuildContext context, InboxThread t) {
    AppScope.read(context).markRead(t.id);
    switch (t.kind) {
      case ThreadKind.patient:
        if (t.patientId?.isNotEmpty == true) {
          context.push('/d/patient/${t.patientId}');
        }
      case ThreadKind.colleague:
        showDemoNote(context, 'Messages with colleagues are not in the demo.');
      case ThreadKind.team:
        context.go('/d/profile');
    }
  }

  void _archive(BuildContext context, InboxThread t) {
    final app = AppScope.read(context);
    app.archiveThread(t.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Archived ${t.from}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => app.unarchiveThread(t.id),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final threads = app.threads;
    final top = threads.where((t) => t.urgent).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (top != null) ...[
          _AiSortBanner(firstName: top.from.split(' ').first),
          const SizedBox(height: 14),
        ],
        if (threads.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Text(
              'No messages. You’re all caught up.',
              textAlign: TextAlign.center,
              style: jakarta(14, FontWeight.w600, color: NavidColors.muted),
            ),
          )
        else
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Column(
              children: [
                for (final (i, t) in threads.indexed) ...[
                  if (i > 0) const Divider(height: 1, color: NavidColors.line),
                  Dismissible(
                    key: ValueKey(t.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: NavidColors.forest,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Symbols.archive_rounded,
                            color: NavidColors.lime,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Archive',
                            style: jakarta(
                              13,
                              FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    onDismissed: (_) => _archive(context, t),
                    child: _ThreadRow(
                      thread: t,
                      unread: app.unreadIn(t),
                      onTap: () => _open(context, t),
                      onArchive: () => _archive(context, t),
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 10),
        Text(
          'Swipe left to archive.',
          textAlign: TextAlign.center,
          style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
        ),
      ],
    );
  }
}

class _AiSortBanner extends StatelessWidget {
  const _AiSortBanner({required this.firstName});
  final String firstName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: NavidColors.forest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Symbols.auto_awesome_rounded,
            size: 20,
            color: NavidColors.lime,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Sorted by urgency with AI. ',
                    style: jakarta(12, FontWeight.w700, color: Colors.white),
                  ),
                  TextSpan(
                    text:
                        '$firstName’s reading is high, so it’s first. '
                        'You decide what to do.',
                  ),
                ],
              ),
              style: jakarta(
                12,
                FontWeight.w500,
                color: NavidColors.limeSoft,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThreadRow extends StatelessWidget {
  const _ThreadRow({
    required this.thread,
    required this.unread,
    required this.onTap,
    required this.onArchive,
  });

  final InboxThread thread;
  final int unread;
  final VoidCallback onTap;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    final t = thread;
    final isNew = unread > 0;
    return Semantics(
      button: true,
      label: [
        t.from,
        if (isNew) '$unread new',
        t.preview,
        ?t.flag,
        t.time,
      ].join(', '),
      excludeSemantics: true,
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Archive'): onArchive,
      },
      child: Material(
        color: Colors.white,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isNew ? NavidColors.forest : NavidColors.mint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    t.initials,
                    style: jakarta(
                      14,
                      FontWeight.w800,
                      color: isNew ? Colors.white : NavidColors.forest,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              t.from,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: jakarta(
                                14,
                                FontWeight.w700,
                                color: NavidColors.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            t.time,
                            style: jakarta(
                              11,
                              FontWeight.w600,
                              color: NavidColors.muted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        t.preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          13,
                          FontWeight.w500,
                          color: isNew ? NavidColors.ink : NavidColors.muted,
                        ),
                      ),
                      if (t.flag case final flag?) ...[
                        const SizedBox(height: 4),
                        Tag(flag, tone: TagTone.warn),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Visibility.maintain(
                  visible: isNew,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 22),
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: NavidColors.lime,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$unread',
                      style: jakarta(
                        12,
                        FontWeight.w800,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Requests extends StatelessWidget {
  const _Requests();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.requests.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Text(
          'No requests waiting.',
          textAlign: TextAlign.center,
          style: jakarta(14, FontWeight.w600, color: NavidColors.muted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in app.requests) ...[
          _RequestCard(request: r, decision: app.decisionOn(r.id)),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({required this.request, required this.decision});
  final InboxRequest request;
  final bool? decision;

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  bool _busy = false;
  String? _error;

  /// Live: signing sends the result to the patient and can't be undone.
  Future<void> _sign() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.read(context).signResult(widget.request.id);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final decision = widget.decision;
    final app = AppScope.read(context);
    final live = !app.isDemo;
    final patientId = r.patientId;
    final name = r.patientName ?? patientById(patientId).nameAge;
    final who = [name, ?r.detail].join(' · ');

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Tag(r.kind.tag),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    r.when,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                ),
                if (r.urgent && decision == null)
                  Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: NavidColors.dangerSoft,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Text(
                      'Priority',
                      style: jakarta(
                        11,
                        FontWeight.w800,
                        color: NavidColors.danger,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              r.title,
              style: jakarta(15, FontWeight.w700, color: NavidColors.ink),
            ),
            const SizedBox(height: 2),
            InkWell(
              onTap: patientId.isEmpty
                  ? null
                  : () => context.push('/d/patient/$patientId'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  who,
                  style: jakarta(
                    13,
                    FontWeight.w500,
                    color: NavidColors.green,
                  ).copyWith(decoration: TextDecoration.underline),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: decision == null && live
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error case final error?) ...[
                          Text(
                            error,
                            style: jakarta(
                              13,
                              FontWeight.w600,
                              color: NavidColors.danger,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        FilledButton(
                          onPressed: _busy ? null : _sign,
                          child: Text(
                            _busy ? 'Signing…' : 'Sign & send to patient',
                          ),
                        ),
                      ],
                    )
                  : decision == null
                  ? Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () => app.decide(r.id, true),
                            child: Text(r.kind.yes),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: NavidColors.mint,
                            foregroundColor: NavidColors.forest,
                          ),
                          onPressed: () => app.decide(r.id, false),
                          child: const Text('Decline'),
                        ),
                      ],
                    )
                  : Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.only(left: 14),
                      decoration: BoxDecoration(
                        color: NavidColors.mint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            decision
                                ? Symbols.check_circle_rounded
                                : Symbols.block_rounded,
                            size: 18,
                            color: decision
                                ? NavidColors.greenDark
                                : NavidColors.muted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              decision
                                  ? r.kind.doneText
                                  : 'Declined · patient notified',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: jakarta(
                                13,
                                FontWeight.w600,
                                color: decision
                                    ? NavidColors.greenDark
                                    : NavidColors.muted,
                              ),
                            ),
                          ),
                          if (!live)
                            TextButton(
                              onPressed: () => app.undoDecision(r.id),
                              child: const Text('Undo'),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
