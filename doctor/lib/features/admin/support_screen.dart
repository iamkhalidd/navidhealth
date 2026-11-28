import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/support_data.dart';
import 'admin_shell.dart';

/// Admin: support tickets and refunds.
/// Wide screens show the sidebar, list and ticket side by side.
/// Phones show the list, then the ticket on its own.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  SupportFilter _filter = SupportFilter.all;
  String? _sel;

  /// On phones: whether the ticket is showing instead of the list.
  bool _detail = false;

  void _pick(String id) => setState(() {
    _sel = id;
    _detail = true;
  });

  static const _subtitle =
      'Reply within 4 hours. Clinical complaints go to the medical director.';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final shown = demoTickets.where(_filter.keeps).toList();
    final cur = demoTickets.firstWhere(
      (t) => t.id == _sel,
      orElse: () => shown.isEmpty ? demoTickets.first : shown.first,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 1000;
          final twoPane = box.maxWidth >= 720;
          final filters = _Filters(
            value: _filter,
            onChanged: (f) => setState(() {
              _filter = f;
              if (twoPane && !f.keeps(cur)) _sel = null;
            }),
          );
          final list = _TicketList(
            tickets: shown,
            selected: twoPane ? cur.id : null,
            onPick: _pick,
          );
          final detail = _Detail(key: ValueKey(cur.id), ticket: cur);
          final count = Semantics(
            liveRegion: true,
            child: Text(
              '${state.openTickets} open · ${state.urgentTickets} urgent · '
              '${state.refundRequests} refund requests',
              style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
            ),
          );

          if (!twoPane) {
            return PopScope(
              canPop: !_detail,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) setState(() => _detail = false);
              },
              child: Scaffold(
                body: SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 16, 32),
                    children: [
                      AdminHeader(
                        title: _detail ? cur.who : 'Support & refunds',
                        subtitle: _detail
                            ? '${cur.kind.label} · ${cur.age}'
                            : _subtitle,
                        backLabel: _detail ? 'Back to tickets' : 'Back',
                        onBack: _detail
                            ? () => setState(() => _detail = false)
                            : () => context.canPop()
                                  ? context.pop()
                                  : context.go('/admin'),
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: _detail
                            ? detail
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  filters,
                                  const SizedBox(height: 10),
                                  count,
                                  const SizedBox(height: 12),
                                  list,
                                  const SizedBox(height: 14),
                                  const AdminCard(dark: false),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final main = ListView(
            padding: const EdgeInsets.all(24),
            children: [
              AdminHeader(
                title: 'Support & refunds',
                subtitle: _subtitle,
                backLabel: 'Back',
                onBack: wide
                    ? null
                    : () => context.canPop()
                          ? context.pop()
                          : context.go('/admin'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  filters,
                  const SizedBox(width: 16),
                  Expanded(child: count),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: wide ? 360 : 290, child: list),
                  const SizedBox(width: 20),
                  Expanded(
                    child: shown.isEmpty ? const SizedBox.shrink() : detail,
                  ),
                ],
              ),
            ],
          );
          return Scaffold(
            body: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AdminSidebar(current: AdminPage.support),
                      Expanded(child: SafeArea(child: main)),
                    ],
                  )
                : SafeArea(child: main),
          );
        },
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({required this.value, required this.onChanged});
  final SupportFilter value;
  final ValueChanged<SupportFilter> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final f in SupportFilter.values)
        ChoiceChip(
          label: Text(f.label),
          selected: f == value,
          onSelected: (_) => onChanged(f),
          showCheckmark: false,
          backgroundColor: Colors.white,
          selectedColor: NavidColors.forest,
          side: BorderSide(
            color: f == value ? NavidColors.forest : NavidColors.line,
          ),
          labelStyle: jakarta(
            13,
            FontWeight.w600,
            color: f == value ? Colors.white : NavidColors.ink,
          ),
        ),
    ],
  );
}

class _KindPill extends StatelessWidget {
  const _KindPill(this.kind);
  final TicketKind kind;

  @override
  Widget build(BuildContext context) =>
      _Pill(kind.label, kind.colors.$1, kind.colors.$2);
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.bg, this.fg);
  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(text, style: jakarta(11, FontWeight.w600, color: fg)),
  );
}

(Color, Color) _statusColors(TicketStatus s) => switch (s) {
  TicketStatus.open => (NavidColors.surfaceAlt, NavidColors.muted),
  TicketStatus.replied => (const Color(0xFFE6EEF7), const Color(0xFF1F4A7A)),
  TicketStatus.waiting => (NavidColors.warnSoft, NavidColors.warn),
  TicketStatus.done => (NavidColors.mint, NavidColors.greenDark),
};

class _TicketList extends StatelessWidget {
  const _TicketList({
    required this.tickets,
    required this.selected,
    required this.onPick,
  });

  final List<Ticket> tickets;
  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NavidColors.line),
      ),
      child: tickets.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No tickets here.',
                style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
              ),
            )
          : Column(
              children: [
                for (final (i, t) in tickets.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  _TicketRow(
                    ticket: t,
                    on: t.id == selected,
                    status: state.statusFor(t.id),
                    onTap: () => onPick(t.id),
                  ),
                ],
              ],
            ),
    );
  }
}

class _TicketRow extends StatelessWidget {
  const _TicketRow({
    required this.ticket,
    required this.on,
    required this.status,
    required this.onTap,
  });

  final Ticket ticket;
  final bool on;
  final TicketStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final (sbg, sfg) = _statusColors(status);
    return Semantics(
      selected: on,
      child: Material(
        color: on ? NavidColors.mint : Colors.white,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        t.who,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      t.age,
                      style: jakarta(
                        12,
                        FontWeight.w600,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  t.subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _KindPill(t.kind),
                    if (t.urgent && status != TicketStatus.done)
                      const _Pill(
                        'Urgent',
                        NavidColors.dangerSoft,
                        NavidColors.danger,
                      ),
                    if (status != TicketStatus.open)
                      _Pill(status.label, sbg, sfg),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Detail extends StatefulWidget {
  const _Detail({super.key, required this.ticket});
  final Ticket ticket;

  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  RefundChoice _choice = RefundChoice.full;
  final _reply = TextEditingController();
  String? _replyError;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  void _sendReply() {
    final text = _reply.text.trim();
    if (text.isEmpty) {
      setState(() => _replyError = 'Write a reply first.');
      return;
    }
    if (asksForPaymentDetails(text)) {
      setState(
        () => _replyError =
            'Never ask for card, bank or PIN details in chat. '
            'Refunds go back the way the patient paid.',
      );
      return;
    }
    AppScope.read(context).replyTicket(widget.ticket.id, text);
    _reply.clear();
    setState(() => _replyError = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticket;
    final state = AppScope.of(context);
    final status = state.statusFor(t.id);
    final outcome = state.outcomeFor(t.id);
    final replies = state.repliesFor(t.id);
    final closed =
        status == TicketStatus.done || status == TicketStatus.waiting;
    final isRefund = t.kind == TicketKind.refund && t.price != null;
    final primary = isRefund
        ? (_choice == RefundChoice.credit ? 'Give free consult' : 'Send refund')
        : t.clinical
        ? 'Send to medical director'
        : 'Send to tech team';
    final amount = isRefund ? _choice.amount(t.price!) : 0;
    final needsSecond = amount > secondAdminOver;

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: NavidColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    t.ref,
                    style: jakarta(
                      11,
                      FontWeight.w600,
                      color: t.kind.colors.$2,
                    ),
                  ),
                ),
                if (status != TicketStatus.open)
                  _Pill(
                    status.label,
                    _statusColors(status).$1,
                    _statusColors(status).$2,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Semantics(
              header: true,
              child: Text(
                t.subject,
                style: jakarta(19, FontWeight.w600, color: NavidColors.ink),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${t.who} · ${t.contact}',
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 560 ? 4 : 2;
                final w = (box.maxWidth - 10 * (cols - 1)) / cols;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final (k, v) in t.facts)
                      SizedBox(
                        width: w,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F5EF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                k,
                                style: jakarta(
                                  11,
                                  FontWeight.w600,
                                  color: NavidColors.muted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                v,
                                style: jakarta(
                                  13,
                                  FontWeight.w600,
                                  color: NavidColors.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: NavidColors.mint,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Message from ${t.who.split(' ').first}',
                    style: jakarta(
                      11,
                      FontWeight.w600,
                      color: NavidColors.greenDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '“${t.message}”',
                    style: jakarta(
                      14,
                      FontWeight.w500,
                      color: NavidColors.ink,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            for (final r in replies) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(left: 32),
                decoration: BoxDecoration(
                  color: NavidColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your reply · SMS and in the app',
                      style: jakarta(
                        11,
                        FontWeight.w600,
                        color: NavidColors.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      r,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (t.clinical) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: NavidColors.warnSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Symbols.medical_services_rounded,
                      size: 20,
                      color: NavidColors.warn,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'This is about medical care. Support can’t judge it. '
                        'Send it to the medical director, who can open the '
                        'consult record.',
                        style: jakarta(
                          13,
                          FontWeight.w600,
                          color: NavidColors.warn,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isRefund && !closed) ...[
              const SizedBox(height: 16),
              Text(
                'Refund',
                style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
              ),
              const SizedBox(height: 4),
              RadioGroup<RefundChoice>(
                groupValue: _choice,
                onChanged: (c) => setState(() => _choice = c ?? _choice),
                child: Column(
                  children: [
                    for (final c in RefundChoice.values)
                      RadioListTile<RefundChoice>(
                        value: c,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        activeColor: NavidColors.green,
                        title: Text(
                          c.label(t.price!),
                          style: jakarta(
                            14,
                            FontWeight.w600,
                            color: NavidColors.ink,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                needsSecond
                    ? 'This is over ₦20,000, so a second admin must approve it '
                          'before anything is sent.'
                    : 'Refunds over ₦20,000 need a second admin. Refunds go '
                          'back the way the patient paid. Never ask for card '
                          'or bank details in chat.',
                style: jakarta(
                  12,
                  FontWeight.w500,
                  color: needsSecond ? NavidColors.warn : NavidColors.muted,
                  height: 1.45,
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (outcome != null)
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: outcome.status == TicketStatus.waiting
                        ? NavidColors.warnSoft
                        : NavidColors.mint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        outcome.status == TicketStatus.waiting
                            ? Symbols.pending_actions_rounded
                            : Symbols.check_circle_rounded,
                        size: 20,
                        color: outcome.status == TicketStatus.waiting
                            ? NavidColors.warn
                            : NavidColors.greenDark,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          outcome.text,
                          style: jakarta(
                            13,
                            FontWeight.w600,
                            color: outcome.status == TicketStatus.waiting
                                ? NavidColors.warn
                                : NavidColors.greenDark,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              const Divider(height: 1),
              const SizedBox(height: 14),
              TextField(
                controller: _reply,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_replyError != null) setState(() => _replyError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Reply to ${t.who.split(' ').first}',
                  hintText: 'Sent by SMS and in the app',
                  errorText: _replyError,
                  errorMaxLines: 3,
                ),
              ),
              if (replies.isNotEmpty) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Reply sent by SMS and in the app. Ticket stays open.',
                    style: jakarta(
                      12,
                      FontWeight.w600,
                      color: NavidColors.greenDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton(
                    onPressed: () => AppScope.read(context)
                        .resolveTicket(t.id, choice: isRefund ? _choice : null),
                    style: FilledButton.styleFrom(
                      backgroundColor: NavidColors.lime,
                      foregroundColor: NavidColors.forest,
                      minimumSize: const Size(0, 48),
                      textStyle: jakarta(14, FontWeight.w600),
                    ),
                    child: Text(
                      isRefund && needsSecond ? 'Ask a second admin' : primary,
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _sendReply,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NavidColors.forest,
                      minimumSize: const Size(0, 48),
                      side: const BorderSide(color: NavidColors.lineStrong),
                      textStyle: jakarta(14, FontWeight.w600),
                    ),
                    child: const Text('Reply and keep open'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
