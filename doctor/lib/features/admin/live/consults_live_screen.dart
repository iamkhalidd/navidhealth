import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'live_common.dart';

String consultModeLabel(String m) => switch (m) {
  'video' => 'Video',
  'audio' => 'Voice',
  'chat' => 'Chat',
  _ => m,
};

String consultStatusLabel(String s) => switch (s) {
  'booked' => 'Booked',
  'waiting' => 'In waiting room',
  'in_progress' => 'In progress',
  'note_to_sign' => 'Note to sign',
  'completed' => 'Completed',
  'cancelled' => 'Cancelled',
  'no_show' => 'No-show',
  'expired' => 'Expired',
  'held' => 'Held',
  _ => s,
};

String paymentStatusLabel(String s) => switch (s) {
  'paid' => 'Paid',
  'pending' => 'Pending',
  'failed' => 'Failed',
  'refunded' => 'Refunded',
  'partly_refunded' => 'Partly refunded',
  'unpaid' => 'Unpaid',
  _ => s,
};

LivePill consultPill(String status) {
  final (bg, fg) = switch (status) {
    'completed' => (NavidColors.mint, NavidColors.greenDark),
    'cancelled' || 'no_show' => (NavidColors.dangerSoft, NavidColors.danger),
    'waiting' ||
    'in_progress' ||
    'note_to_sign' => (NavidColors.warnSoft, NavidColors.warn),
    _ => (const Color(0xFFEFF3F0), NavidColors.muted),
  };
  return LivePill(consultStatusLabel(status), bg, fg);
}

LivePill paymentPill(String status) {
  final (bg, fg) = switch (status) {
    'paid' => (NavidColors.mint, NavidColors.greenDark),
    'failed' => (NavidColors.dangerSoft, NavidColors.danger),
    'refunded' ||
    'partly_refunded' ||
    'pending' => (NavidColors.warnSoft, NavidColors.warn),
    _ => (const Color(0xFFEFF3F0), NavidColors.muted),
  };
  return LivePill(paymentStatusLabel(status), bg, fg);
}

const _views = ['upcoming', 'today', 'past', 'cancelled', 'all'];

String _viewLabel(String v) => switch (v) {
  'upcoming' => 'Upcoming',
  'today' => 'Today',
  'past' => 'Past',
  'cancelled' => 'Cancelled',
  _ => 'All',
};

/// Live admin: every booking, how it was paid, and cancelling one.
class ConsultsLiveScreen extends StatefulWidget {
  const ConsultsLiveScreen({super.key});

  @override
  State<ConsultsLiveScreen> createState() => _ConsultsLiveScreenState();
}

class _ConsultsLiveScreenState extends State<ConsultsLiveScreen> {
  final _search = TextEditingController();
  String _view = 'upcoming';
  List<n.AdminConsult>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _list = null;
      _error = null;
    });
    try {
      final list = await AppScope.read(context).api!
          .adminConsults(view: _view, q: _search.text.trim());
      if (mounted) setState(() => _list = list);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return LivePage(
      page: AdminPage.consults,
      title: 'Consults',
      subtitle:
          'Every booking and how it was paid. Admins never see the reason '
          'for a visit or the notes.',
      children: [
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _load(),
          decoration: InputDecoration(
            hintText: 'Navid ID, patient or doctor name',
            prefixIcon: const Icon(Symbols.search_rounded),
            suffixIcon: IconButton(
              tooltip: 'Search',
              onPressed: _load,
              icon: const Icon(Symbols.arrow_forward_rounded),
            ),
          ),
        ),
        const SizedBox(height: 12),
        LiveChips<String>(
          values: _views,
          value: _view,
          label: _viewLabel,
          onChanged: (v) {
            setState(() => _view = v);
            _load();
          },
        ),
        const SizedBox(height: 16),
        if (list == null)
          LiveStatus(loading: _error == null, error: _error, onRetry: _load)
        else if (list.isEmpty)
          const LiveStatus(empty: 'No consults here.')
        else
          LiveCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, c) in list.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  _ConsultTile(
                    consult: c,
                    onTap: () async {
                      await context.push('/admin/consults/${c.id}');
                      if (mounted) _load();
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _ConsultTile extends StatelessWidget {
  const _ConsultTile({required this.consult, required this.onTap});
  final n.AdminConsult consult;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = consult;
    final muted = jakarta(12, FontWeight.w500, color: NavidColors.muted);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${liveWhen(c.at)} · ${consultModeLabel(c.mode)}',
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                      consultPill(c.status),
                      paymentPill(c.payment),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${c.patient} (${c.navidId}) with ${c.doctor}',
                    style: muted,
                  ),
                  Text(
                    [
                      c.price,
                      if (c.refunded != '₦0' && c.refunded.isNotEmpty)
                        '${c.refunded} refunded',
                    ].join(' · '),
                    style: muted,
                  ),
                ],
              ),
            ),
            const Icon(Symbols.chevron_right_rounded, color: NavidColors.muted),
          ],
        ),
      ),
    );
  }
}

/// One consult: times, payments, refunds, and cancel.
class ConsultLiveScreen extends StatefulWidget {
  const ConsultLiveScreen({super.key, required this.id});
  final String id;

  @override
  State<ConsultLiveScreen> createState() => _ConsultLiveScreenState();
}

class _ConsultLiveScreenState extends State<ConsultLiveScreen> {
  n.AdminConsultDetail? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final d = await AppScope.read(context).api!.adminConsult(widget.id);
      if (mounted) {
        setState(() {
          _d = d;
          _error = null;
        });
      }
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _cancel() async {
    final d = _d!;
    final state = AppScope.read(context);
    final mayRefund =
        d.refundableKobo > 0 && state.adminCan(n.AdminPerm.refundRequest);
    final answer = await showDialog<(String, bool)>(
      context: context,
      builder: (_) =>
          _CancelDialog(mayRefund: mayRefund, refundable: d.refundableKobo),
    );
    if (answer == null || !mounted) return;
    final (reason, refund) = answer;
    n.AdminConsultDetail? out;
    final ok = await liveTry(
      context,
      () async => out = await state.api!.cancelConsult(
        d.consult.id,
        reason,
        refund: refund,
      ),
    );
    if (!ok || !mounted) return;
    setState(() => _d = out);
    final waiting = out!.refunds.any(
      (r) => r.status == 'awaiting_second_approval',
    );
    liveSnack(
      context,
      refund
          ? waiting
                ? 'Cancelled. The refund needs a second admin to approve it.'
                : 'Cancelled and refund started. Patient and doctor are told.'
          : 'Cancelled. Patient and doctor are told.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final c = d?.consult;
    final state = AppScope.of(context);
    return LivePage(
      page: AdminPage.consults,
      title: c == null ? 'Consult' : '${c.patient} with ${c.doctor}',
      subtitle: c == null
          ? 'Loading…'
          : '${liveWhen(c.at)} · ${consultModeLabel(c.mode)} · '
                '${consultStatusLabel(c.status)}',
      actions: [
        if (d != null && d.canCancel)
          OutlinedButton.icon(
            onPressed: _cancel,
            style: OutlinedButton.styleFrom(
              foregroundColor: NavidColors.danger,
            ),
            icon: const Icon(Symbols.event_busy_rounded, size: 18),
            label: const Text('Cancel consult'),
          ),
      ],
      children: d == null || c == null
          ? [LiveStatus(loading: _error == null, error: _error, onRetry: _load)]
          : [
              LiveCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LiveHeading('Consult'),
                    LiveRow('Patient', '${c.patient} · ${c.navidId}'),
                    LiveRow('Doctor', c.doctor),
                    LiveRow(
                      'Time',
                      '${liveWhen(c.at)} to ${liveWhen(c.ends).split(', ').last}',
                    ),
                    LiveRow('Mode', consultModeLabel(c.mode)),
                    LiveRow('Status', consultStatusLabel(c.status)),
                    LiveRow('Price', c.price),
                    LiveRow('Booked', liveWhen(d.bookedAt)),
                    if (d.rescheduled) const LiveRow('Moved', 'Rescheduled'),
                    if (d.startedAt != null)
                      LiveRow('Started', liveWhen(d.startedAt!)),
                    if (d.endedAt != null)
                      LiveRow('Ended', liveWhen(d.endedAt!)),
                    if (d.cancelledAt != null)
                      LiveRow('Cancelled', liveWhen(d.cancelledAt!)),
                    if (d.stars != null) LiveRow('Rating', '${d.stars} of 5'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (state.adminCan(n.AdminPerm.patients))
                          OutlinedButton(
                            onPressed: () =>
                                context.push('/admin/patients/${c.patientId}'),
                            child: const Text('Open patient'),
                          ),
                        if (state.adminCan(n.AdminPerm.doctors))
                          OutlinedButton(
                            onPressed: () => context.push(
                              '/admin/doctors/all/${c.doctorId}',
                            ),
                            child: const Text('Open doctor'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              LiveCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LiveHeading('Payments'),
                    if (d.payments.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'No payment on this consult.',
                          style: jakarta(
                            13,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                      ),
                    for (final p in d.payments)
                      LiveRow(
                        p.reference,
                        [
                          p.amount,
                          paymentStatusLabel(p.status),
                          p.paidWith ?? p.method,
                          if (p.paidAt != null) liveWhen(p.paidAt!),
                        ].join(' · '),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              LiveCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LiveHeading('Refunds'),
                    if (d.refunds.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'No refunds.',
                          style: jakarta(
                            13,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                      ),
                    for (final r in d.refunds)
                      LiveRow(
                        r.amount,
                        '${_refundStatus(r.status)} · ${r.reason}',
                      ),
                  ],
                ),
              ),
            ],
    );
  }
}

String _refundStatus(String s) => switch (s) {
  'requested' => 'Requested',
  'awaiting_second_approval' => 'Needs a second admin',
  'approved' => 'Approved, sending',
  'paid' => 'Sent',
  'rejected' => 'Rejected',
  _ => s,
};

class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.mayRefund, required this.refundable});
  final bool mayRefund;
  final int refundable;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _c = TextEditingController();
  late bool _refund = widget.mayRefund;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String get _amount {
    final v = (widget.refundable ~/ 100).toString();
    final b = StringBuffer();
    for (var i = 0; i < v.length; i++) {
      if (i > 0 && (v.length - i) % 3 == 0) b.write(',');
      b.write(v[i]);
    }
    return '₦$b';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Cancel this consult?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('The patient and doctor are told it was cancelled.'),
        const SizedBox(height: 12),
        TextField(
          controller: _c,
          autofocus: true,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Why (kept in the audit log)',
          ),
        ),
        if (widget.mayRefund) ...[
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _refund,
            onChanged: (v) => setState(() => _refund = v ?? false),
            title: Text('Refund $_amount'),
            subtitle: const Text('Over ₦20,000 a second admin approves it.'),
          ),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Keep it'),
      ),
      FilledButton(
        onPressed: _c.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (_c.text.trim(), _refund)),
        child: const Text('Cancel consult'),
      ),
    ],
  );
}
