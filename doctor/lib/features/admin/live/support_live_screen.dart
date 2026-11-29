import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/live.dart' as live;
import '../../../app/state.dart';
import '../../../data/overview_data.dart';
import '../../../data/support_data.dart' show asksForPaymentDetails;
import '../admin_shell.dart';
import 'live_common.dart';

enum _Filter {
  all('All'),
  refunds('Refunds'),
  complaints('Complaints'),
  tech('Tech');

  const _Filter(this.label);
  final String label;
}

String naira(int kobo) => '₦${withCommas(kobo ~/ 100)}';

String _kindLabel(String k) => switch (k) {
  'refund' => 'Refund',
  'complaint' => 'Complaint',
  'clinical_complaint' => 'Clinical',
  _ => 'Tech',
};

(Color, Color) _kindColors(String k) => switch (k) {
  'refund' => (NavidColors.warnSoft, NavidColors.warn),
  'complaint' ||
  'clinical_complaint' => (NavidColors.dangerSoft, NavidColors.danger),
  _ => (NavidColors.line, NavidColors.muted),
};

String _statusLabel(String s) => switch (s) {
  'waiting' => 'Waiting on them',
  'escalated' => 'Escalated',
  'resolved' => 'Resolved',
  _ => 'Open',
};

(Color, Color) _statusColors(String s) => switch (s) {
  'waiting' => (const Color(0xFFE6EEF7), const Color(0xFF1F4A7A)),
  'escalated' => (NavidColors.warnSoft, NavidColors.warn),
  'resolved' => (NavidColors.mint, NavidColors.greenDark),
  _ => (NavidColors.surfaceAlt, NavidColors.muted),
};

String _refundStatus(String s) => switch (s) {
  'requested' => 'Requested',
  'awaiting_second_approval' => 'Needs a second admin',
  'approved' => 'Approved',
  'paid' => 'Paid back',
  'rejected' => 'Rejected',
  _ => s,
};

/// Live admin: support tickets and refunds from the API.
class SupportLiveScreen extends StatefulWidget {
  const SupportLiveScreen({super.key});

  @override
  State<SupportLiveScreen> createState() => _SupportLiveScreenState();
}

class _SupportLiveScreenState extends State<SupportLiveScreen> {
  _Filter _filter = _Filter.all;
  bool _resolved = false;
  List<n.AdminTicket>? _tickets;
  List<n.AdminRefund> _waiting = const [];
  String? _error;
  String? _sel;

  /// On phones: whether the ticket is showing instead of the list.
  bool _detail = false;

  /// Bumped after a change so the open ticket reloads.
  int _rev = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  n.NavidApi get _api => AppScope.read(context).api!;

  Future<void> _load() async {
    final state = AppScope.read(context);
    try {
      final results = await Future.wait<Object>([
        state.adminCan(n.AdminPerm.support)
            ? _api.adminTickets(
                filter: _filter.name,
                status: _resolved ? 'resolved' : null,
              )
            : Future.value(<n.AdminTicket>[]),
        state.adminCan(n.AdminPerm.refunds)
            ? _api.adminRefunds()
            : Future.value(<n.AdminRefund>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _tickets = results[0] as List<n.AdminTicket>;
        _waiting = results[1] as List<n.AdminRefund>;
        _error = null;
      });
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    state.loadOverview(Period.today);
  }

  /// After a change on a ticket or refund.
  Future<void> _changed() async {
    setState(() => _rev++);
    await _load();
  }

  void _setFilter(_Filter f) {
    setState(() {
      _filter = f;
      _tickets = null;
      _sel = null;
    });
    _load();
  }

  void _setResolved(bool v) {
    setState(() {
      _resolved = v;
      _tickets = null;
      _sel = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final tickets = _tickets;
    final cur = tickets == null || tickets.isEmpty
        ? null
        : tickets.firstWhere((t) => t.id == _sel, orElse: () => tickets.first);
    return LayoutBuilder(
      builder: (context, box) {
        final twoPane = box.maxWidth >= 720;
        final filters = Wrap(
          spacing: 16,
          runSpacing: 10,
          children: [
            LiveChips<_Filter>(
              values: _Filter.values,
              value: _filter,
              label: (f) => f.label,
              onChanged: _setFilter,
            ),
            LiveChips<bool>(
              values: const [false, true],
              value: _resolved,
              label: (v) => v ? 'Resolved' : 'Not resolved',
              onChanged: _setResolved,
            ),
          ],
        );
        final list = tickets == null || tickets.isEmpty
            ? LiveStatus(
                loading: tickets == null && _error == null,
                error: _error,
                empty: 'No tickets here.',
                onRetry: _load,
              )
            : _TicketList(
                tickets: tickets,
                selected: twoPane ? cur?.id : null,
                onPick: (id) => setState(() {
                  _sel = id;
                  _detail = true;
                }),
              );
        final detail = cur == null
            ? null
            : _Detail(
                key: ValueKey('${cur.id}/$_rev'),
                ticketId: cur.id,
                onChanged: _changed,
              );

        if (!twoPane && _detail && detail != null) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) setState(() => _detail = false);
            },
            child: LivePage(
              page: AdminPage.support,
              title: cur!.who,
              subtitle: '${_kindLabel(cur.kind)} · #${cur.number}',
              actions: [
                TextButton(
                  onPressed: () => setState(() => _detail = false),
                  child: const Text('All tickets'),
                ),
              ],
              children: [detail],
            ),
          );
        }
        // Finance: refunds only, no tickets.
        if (!AppScope.of(context).adminCan(n.AdminPerm.support)) {
          return LivePage(
            page: AdminPage.support,
            title: 'Refunds',
            subtitle: 'Over ₦20,000, a second admin must approve.',
            children: [
              if (_waiting.isNotEmpty)
                _WaitingRefunds(refunds: _waiting, onChanged: _changed)
              else
                LiveStatus(
                  loading: tickets == null && _error == null,
                  error: _error,
                  empty: 'No refunds waiting for a decision.',
                  onRetry: _load,
                ),
            ],
          );
        }
        return LivePage(
          page: AdminPage.support,
          title: 'Support & refunds',
          subtitle:
              'Reply within 4 hours. Clinical complaints go to the medical '
              'director.',
          children: [
            if (_waiting.isNotEmpty) ...[
              _WaitingRefunds(refunds: _waiting, onChanged: _changed),
              const SizedBox(height: 16),
            ],
            filters,
            const SizedBox(height: 16),
            if (!twoPane)
              list
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: box.maxWidth >= 1200 ? 360 : 290,
                    child: list,
                  ),
                  const SizedBox(width: 20),
                  Expanded(child: detail ?? const SizedBox.shrink()),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// Refunds that wait on an admin's decision, with Approve and Reject.
class _WaitingRefunds extends StatelessWidget {
  const _WaitingRefunds({required this.refunds, required this.onChanged});
  final List<n.AdminRefund> refunds;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) => LiveCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Refunds waiting for a decision',
          style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
        ),
        const SizedBox(height: 2),
        Text(
          'Over ₦20,000, a second admin must approve. You can’t approve your '
          'own request.',
          style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
        ),
        for (final r in refunds) ...[
          const SizedBox(height: 10),
          _RefundRow(refund: r, onChanged: onChanged),
        ],
      ],
    ),
  );
}

class _RefundRow extends StatefulWidget {
  const _RefundRow({required this.refund, required this.onChanged});
  final n.AdminRefund refund;
  final Future<void> Function() onChanged;

  @override
  State<_RefundRow> createState() => _RefundRowState();
}

class _RefundRowState extends State<_RefundRow> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() job, String done) async {
    setState(() => _busy = true);
    final ok = await liveTry(context, job);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      liveSnack(context, done);
      await widget.onChanged();
    }
  }

  Future<void> _reject() async {
    final api = AppScope.read(context).api!;
    final reason = await askReason(
      context,
      title: 'Reject this refund?',
      label: 'Reason',
      action: 'Reject',
    );
    if (reason == null || !mounted) return;
    await _run(
      () => api.rejectRefund(widget.refund.id, reason),
      'Refund rejected.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.refund;
    final api = AppScope.read(context).api!;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: NavidColors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 200, maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.amount} · ${r.who}',
                  style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
                ),
                Text(
                  '${_refundStatus(r.status)} · asked by ${r.requestedBy}'
                  '${r.reason.isEmpty ? '' : ' · ${r.reason}'}',
                  style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
                ),
              ],
            ),
          ),
          if (AppScope.of(context).adminCan(n.AdminPerm.refundDecide)) ...[
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(
                      () => api.approveRefund(r.id),
                      'Refund approved. It goes back the way they paid.',
                    ),
              child: const Text('Approve'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : _reject,
              child: const Text('Reject'),
            ),
          ] else
            Text(
              'Finance approves this.',
              style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
            ),
        ],
      ),
    );
  }
}

class _TicketList extends StatelessWidget {
  const _TicketList({
    required this.tickets,
    required this.selected,
    required this.onPick,
  });

  final List<n.AdminTicket> tickets;
  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => LiveCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, t) in tickets.indexed) ...[
          if (i > 0) const Divider(height: 1),
          _TicketRow(
            ticket: t,
            on: t.id == selected,
            onTap: () => onPick(t.id),
          ),
        ],
      ],
    ),
  );
}

class _TicketRow extends StatelessWidget {
  const _TicketRow({
    required this.ticket,
    required this.on,
    required this.onTap,
  });

  final n.AdminTicket ticket;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final (kbg, kfg) = _kindColors(t.kind);
    final (sbg, sfg) = _statusColors(t.status);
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
                      live.shortWhen(t.lastMessageAt ?? t.createdAt),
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
                    LivePill(_kindLabel(t.kind), kbg, kfg),
                    if (t.status != 'open')
                      LivePill(_statusLabel(t.status), sbg, sfg),
                    if (t.assignedTo != null)
                      LivePill(
                        t.assignedTo!,
                        NavidColors.surfaceAlt,
                        NavidColors.muted,
                      ),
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

enum _Refund { full, half }

class _Detail extends StatefulWidget {
  const _Detail({super.key, required this.ticketId, required this.onChanged});
  final String ticketId;
  final Future<void> Function() onChanged;

  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  n.AdminTicketDetail? _t;
  String? _error;
  bool _busy = false;
  bool _internal = false;
  _Refund _choice = _Refund.full;
  final _reply = TextEditingController();
  String? _replyError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  n.NavidApi get _api => AppScope.read(context).api!;

  Future<void> _load() async {
    try {
      final t = await _api.adminTicket(widget.ticketId);
      if (mounted) {
        setState(() {
          _t = t;
          _error = null;
        });
      }
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(Future<void> Function() job, String done) async {
    setState(() => _busy = true);
    final ok = await liveTry(context, job);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      liveSnack(context, done);
      await widget.onChanged();
    }
  }

  Future<void> _send() async {
    final text = _reply.text.trim();
    if (text.isEmpty) {
      setState(() => _replyError = 'Write something first.');
      return;
    }
    if (!_internal && asksForPaymentDetails(text)) {
      setState(
        () => _replyError =
            'Never ask for card, bank or PIN details. Refunds go back the '
            'way the person paid.',
      );
      return;
    }
    setState(() => _replyError = null);
    final internal = _internal;
    await _run(
      () => _api.replyTicket(widget.ticketId, text, internal: internal),
      internal
          ? 'Note added. Only admins see it.'
          : 'Reply sent by SMS and in the app.',
    );
  }

  Future<void> _status(String status, String done) =>
      _run(() => _api.updateTicket(widget.ticketId, status: status), done);

  Future<void> _refund(n.AdminTicketDetail t) {
    final price = t.priceKobo!;
    final amount = _choice == _Refund.full ? price : price ~/ 2;
    return _run(
      () => _api.requestRefund(
        paymentId: t.paymentId!,
        ticketId: t.ticket.id,
        amountKobo: amount,
        reason: 'Ticket #${t.ticket.number}: ${t.ticket.subject}',
      ),
      amount > t.secondAdminOverKobo
          ? 'Refund asked for. A second admin must approve it.'
          : 'Refund approved. It goes back the way they paid.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    if (t == null) {
      return LiveStatus(loading: _error == null, error: _error, onRetry: _load);
    }
    final row = t.ticket;
    final resolved = row.status == 'resolved';
    final openRefund = t.refunds.any((r) => r.waiting);
    final canRefund =
        AppScope.of(context).adminCan(n.AdminPerm.refundRequest) &&
        t.paymentId != null &&
        t.priceKobo != null &&
        t.priceKobo! > 0 &&
        !resolved &&
        !openRefund &&
        !t.refunds.any((r) => r.status == 'approved' || r.status == 'paid');
    final amount = canRefund
        ? (_choice == _Refund.full ? t.priceKobo! : t.priceKobo! ~/ 2)
        : 0;
    final needsSecond = amount > t.secondAdminOverKobo;
    final first = row.who.split(' ').first;

    return LiveCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_kindLabel(row.kind).toUpperCase()} · #${row.number}',
                  style: jakarta(
                    11,
                    FontWeight.w600,
                    color: _kindColors(row.kind).$2,
                  ),
                ),
              ),
              LivePill(
                _statusLabel(row.status),
                _statusColors(row.status).$1,
                _statusColors(row.status).$2,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            header: true,
            child: Text(
              row.subject,
              style: jakarta(19, FontWeight.w600, color: NavidColors.ink),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${row.who} · ${row.contact}'
            '${row.assignedTo == null ? '' : ' · with ${row.assignedTo}'}',
            style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
          ),
          if (t.facts.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final f in t.facts)
                  Container(
                    constraints: const BoxConstraints(minWidth: 120),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F5EF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          f.label,
                          style: jakarta(
                            11,
                            FontWeight.w600,
                            color: NavidColors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          f.value,
                          style: jakarta(
                            13,
                            FontWeight.w600,
                            color: NavidColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          for (final m in t.messages) ...[
            _Message(message: m),
            const SizedBox(height: 8),
          ],
          if (row.clinical) ...[
            const SizedBox(height: 6),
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
                      'This is about medical care. Support can’t judge it. It '
                      'stays with the medical director until they close it.',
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
          if (t.refunds.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final r in t.refunds)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Refund ${r.amount}: ${_refundStatus(r.status)}'
                  '${r.rejectReason == null ? '' : ' · ${r.rejectReason}'}',
                  style: jakarta(
                    13,
                    FontWeight.w600,
                    color: r.waiting ? NavidColors.warn : NavidColors.greenDark,
                  ),
                ),
              ),
          ],
          if (canRefund) ...[
            const SizedBox(height: 10),
            Text(
              'Refund',
              style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
            ),
            RadioGroup<_Refund>(
              groupValue: _choice,
              onChanged: (c) => setState(() => _choice = c ?? _choice),
              child: Column(
                children: [
                  for (final c in _Refund.values)
                    RadioListTile<_Refund>(
                      value: c,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      activeColor: NavidColors.green,
                      title: Text(
                        c == _Refund.full
                            ? 'Full · ${naira(t.priceKobo!)}'
                            : 'Half · ${naira(t.priceKobo! ~/ 2)}',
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
                  ? 'This is over ${naira(t.secondAdminOverKobo)}, so a second '
                        'admin must approve it before anything is sent.'
                  : 'Refunds over ${naira(t.secondAdminOverKobo)} need a '
                        'second admin. Refunds go back the way the person '
                        'paid.',
              style: jakarta(
                12,
                FontWeight.w500,
                color: needsSecond ? NavidColors.warn : NavidColors.muted,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _busy ? null : () => _refund(t),
                style: FilledButton.styleFrom(
                  backgroundColor: NavidColors.lime,
                  foregroundColor: NavidColors.forest,
                  minimumSize: const Size(0, 48),
                ),
                child: Text(needsSecond ? 'Ask a second admin' : 'Send refund'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 14),
          TextField(
            controller: _reply,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (_replyError != null) setState(() => _replyError = null);
            },
            decoration: InputDecoration(
              labelText: _internal ? 'Note for admins' : 'Reply to $first',
              hintText: _internal
                  ? 'Only admins see this'
                  : 'Sent by SMS and in the app',
              errorText: _replyError,
              errorMaxLines: 3,
            ),
          ),
          CheckboxListTile(
            value: _internal,
            onChanged: (v) => setState(() => _internal = v ?? false),
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              'Internal note (not sent to $first)',
              style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(
                onPressed: _busy ? null : _send,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                child: Text(_internal ? 'Add note' : 'Send reply'),
              ),
              if (row.assignedTo == null)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () => _api.updateTicket(row.id, assignToMe: true),
                          'Ticket is yours.',
                        ),
                  child: const Text('Take it'),
                ),
              if (!resolved && !row.clinical && row.status != 'escalated')
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _status('escalated', 'Ticket escalated.'),
                  child: const Text('Escalate'),
                ),
              if (!resolved)
                OutlinedButton(
                  onPressed: _busy || openRefund
                      ? null
                      : () => _status('resolved', 'Ticket resolved.'),
                  child: const Text('Mark resolved'),
                )
              else
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _status(
                          row.clinical ? 'escalated' : 'open',
                          'Ticket opened again.',
                        ),
                  child: const Text('Open again'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.message});
  final n.AdminTicketMessage message;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final (bg, fg, label) = m.internal
        ? (NavidColors.warnSoft, NavidColors.warn, 'Note · ${m.from}')
        : m.fromStaff
        ? (NavidColors.surfaceAlt, NavidColors.muted, '${m.from} · Navid')
        : (NavidColors.mint, NavidColors.greenDark, m.from);
    return Container(
      padding: const EdgeInsets.all(12),
      margin: EdgeInsets.only(left: m.fromStaff ? 32 : 0),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label · ${live.whenLabel(m.at)}',
            style: jakarta(11, FontWeight.w600, color: fg),
          ),
          const SizedBox(height: 4),
          Text(
            m.body,
            style: jakarta(
              14,
              FontWeight.w500,
              color: NavidColors.ink,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
