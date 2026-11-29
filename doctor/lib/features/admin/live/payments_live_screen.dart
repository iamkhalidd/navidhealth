import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'consults_live_screen.dart';
import 'live_common.dart';

const _statuses = <String?>[
  null,
  'paid',
  'pending',
  'failed',
  'partly_refunded',
  'refunded',
];

enum _Range { today, week, month, all }

String _rangeLabel(_Range r) => switch (r) {
  _Range.today => 'Today',
  _Range.week => '7 days',
  _Range.month => '30 days',
  _Range.all => 'All time',
};

String _day(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-'
    '${t.day.toString().padLeft(2, '0')}';

/// Live admin: payments with totals, and a CSV for the accounts.
class PaymentsLiveScreen extends StatefulWidget {
  const PaymentsLiveScreen({super.key});

  @override
  State<PaymentsLiveScreen> createState() => _PaymentsLiveScreenState();
}

class _PaymentsLiveScreenState extends State<PaymentsLiveScreen> {
  final _search = TextEditingController();
  String? _status;
  _Range _range = _Range.month;
  n.AdminPaymentList? _list;
  String? _error;
  bool _exporting = false;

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

  String? get _from {
    final now = DateTime.now();
    return switch (_range) {
      _Range.today => _day(now),
      _Range.week => _day(now.subtract(const Duration(days: 6))),
      _Range.month => _day(now.subtract(const Duration(days: 29))),
      _Range.all => null,
    };
  }

  Future<void> _load() async {
    setState(() {
      _list = null;
      _error = null;
    });
    try {
      final list = await AppScope.read(context).api!
          .adminPayments(status: _status, from: _from, q: _search.text.trim());
      if (mounted) setState(() => _list = list);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _export() async {
    final api = AppScope.read(context).api!;
    setState(() => _exporting = true);
    String? csv;
    final ok = await liveTry(context, () async {
      csv = await api.adminPaymentsCsv(
        status: _status,
        from: _from,
        q: _search.text.trim(),
      );
    });
    if (!mounted) return;
    setState(() => _exporting = false);
    if (!ok || csv == null) return;
    await Clipboard.setData(ClipboardData(text: csv!));
    if (!mounted) return;
    final lines = '\n'.allMatches(csv!.trimRight()).length;
    liveSnack(
      context,
      'Copied $lines ${lines == 1 ? 'payment' : 'payments'} as CSV. '
      'The export is in the access log.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final mayOpen = AppScope.of(context).adminCan(n.AdminPerm.consults);
    return LivePage(
      page: AdminPage.payments,
      title: 'Payments',
      subtitle: 'What came in, what went back, and fees. Dates are Lagos time.',
      actions: [
        OutlinedButton.icon(
          onPressed: _exporting ? null : _export,
          icon: const Icon(Symbols.content_copy_rounded, size: 18),
          label: const Text('Copy CSV'),
        ),
      ],
      children: [
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _load(),
          decoration: InputDecoration(
            hintText: 'Reference, Navid ID or payer name',
            prefixIcon: const Icon(Symbols.search_rounded),
            suffixIcon: IconButton(
              tooltip: 'Search',
              onPressed: _load,
              icon: const Icon(Symbols.arrow_forward_rounded),
            ),
          ),
        ),
        const SizedBox(height: 12),
        LiveChips<_Range>(
          values: _Range.values,
          value: _range,
          label: _rangeLabel,
          onChanged: (v) {
            setState(() => _range = v);
            _load();
          },
        ),
        const SizedBox(height: 8),
        LiveChips<String?>(
          values: _statuses,
          value: _status,
          label: (s) => s == null ? 'Any status' : paymentStatusLabel(s),
          onChanged: (v) {
            setState(() => _status = v);
            _load();
          },
        ),
        const SizedBox(height: 16),
        if (list == null)
          LiveStatus(loading: _error == null, error: _error, onRetry: _load)
        else ...[
          _Totals(totals: list.totals),
          const SizedBox(height: 16),
          if (list.payments.isEmpty)
            const LiveStatus(empty: 'No payments here.')
          else
            LiveCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, p) in list.payments.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    _PaymentTile(
                      payment: p,
                      onTap: mayOpen
                          ? () => context.push('/admin/consults/${p.consultId}')
                          : null,
                    ),
                  ],
                ],
              ),
            ),
          if (list.more)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Showing the newest ${list.payments.length}. Pick a shorter '
                'range or copy the CSV for more.',
                style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
              ),
            ),
        ],
      ],
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.totals});
  final n.AdminPaymentTotals totals;

  @override
  Widget build(BuildContext context) {
    Widget box(String label, String value) => SizedBox(
      width: 160,
      child: LiveCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: jakarta(18, FontWeight.w700, color: NavidColors.forest),
            ),
          ],
        ),
      ),
    );
    final t = totals;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        box('Payments', '${t.count}'),
        box('Paid in', t.paid),
        box('Fees', t.fees),
        box('Refunded', t.refunded),
        box('Refunds pending', t.refundPending),
        box('Net', t.net),
      ],
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({required this.payment, this.onTap});
  final n.AdminPayment payment;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = payment;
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
                        '${p.amount} · ${p.reference}',
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                      paymentPill(p.status),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${p.payer} (${p.navidId}) to ${p.doctor}',
                    style: muted,
                  ),
                  Text(
                    [
                      liveWhen(p.paidAt ?? p.createdAt),
                      p.paidWith ?? p.method,
                      if (p.refunded != '₦0') '${p.refunded} refunded',
                      if (p.refundPending != '₦0')
                        '${p.refundPending} refund pending',
                      if (p.failureReason != null) p.failureReason!,
                    ].join(' · '),
                    style: muted,
                  ),
                ],
              ),
            ),
            if (onTap != null)
              const Icon(
                Symbols.chevron_right_rounded,
                color: NavidColors.muted,
              ),
          ],
        ),
      ),
    );
  }
}
