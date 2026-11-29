import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../data/from_api.dart' show clockLabel;
import '../../widgets/common.dart';
import '../../widgets/page.dart';
import 'checkout_screen.dart';

/// Checkout for the booked consult. Live, card and transfer open
/// Paystack's page; in the demo no money moves.
class PayScreen extends StatefulWidget {
  const PayScreen({super.key});

  @override
  State<PayScreen> createState() => _PayScreenState();
}

class _PayScreenState extends State<PayScreen> {
  PayMethod _method = PayMethod.card;
  bool _busy = false;

  /// Set when the card was declined; shows the "declined" screen.
  String? _declined;

  /// True while showing the full "waiting for your transfer" screen.
  bool _transferPending = false;

  /// When the held slot runs out (the booking's hold, or 10 min from now).
  DateTime? _heldUntil;
  DateTime _holdEnd(Booking b) =>
      b.holdUntil ?? DateTime.now().add(const Duration(minutes: 10));

  int _total(Booking b) => b.total;

  Future<void> _pay(Booking booking) async {
    // USSD and HMO have their own steps.
    if (_method == PayMethod.ussd) {
      context.push('/ussd');
      return;
    }
    if (_method == PayMethod.hmo) {
      context.push('/hmo');
      return;
    }
    setState(() => _busy = true);
    final app = AppScope.read(context);
    if (!app.isDemo) {
      String? problem;
      var notDeclined = false;
      try {
        final started = await app.startPayment(_method);
        var end = CheckoutEnd.returned;
        if (started.authorizationUrl case final url? when url.isNotEmpty) {
          if (!mounted) return;
          end = await openCheckout(
            context,
            url: url,
            reference: started.reference,
            isPaid: () async => (await app.checkPayment(started.id)).isPaid,
          );
        }
        // Closed by hand: one check, in case it went through anyway.
        final p = await app.waitForPayment(
          started.id,
          limit: end == CheckoutEnd.closed
              ? Duration.zero
              : const Duration(minutes: 3),
        );
        if (!p.isPaid) {
          problem =
              p.failureReason ??
              (!p.isPending
                  ? 'The payment didn’t go through. Try again.'
                  : end == CheckoutEnd.closed
                  ? 'You closed the payment page before it finished.'
                  : 'We haven’t heard from your bank yet. Try again in a minute.');
          // Not a decline: the patient stopped or the bank is slow.
          notDeclined = p.isPending;
        }
      } on ApiException catch (e) {
        problem = e.message;
      }
      if (!mounted) return;
      setState(() => _busy = false);
      if (problem != null) {
        if (_method == PayMethod.card && !notDeclined) {
          setState(() {
            _declined = problem;
            _heldUntil ??= _holdEnd(booking);
          });
        } else {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(problem)));
        }
      }
      return;
    }
    // Stand-in for the payment provider round trip.
    await Future<void>.delayed(
      Duration(milliseconds: _method == PayMethod.transfer ? 2000 : 1200),
    );
    if (!mounted) return;
    final ref = (DateTime.now().millisecondsSinceEpoch % 1000000)
        .toString()
        .padLeft(6, '0');
    AppScope.read(context).markPaid(
      Payment(method: _method, amount: _total(booking), reference: 'NVD-$ref'),
    );
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final booking = app.booking;
    // The API takes card, transfer and USSD. HMO cover comes later.
    final methods = app.isDemo
        ? PayMethod.values
        : PayMethod.values.where((m) => m != PayMethod.hmo);

    if (booking == null) return const _NothingToPay();
    if (booking.payment != null) return _Confirmed(booking: booking);

    final fee = booking.total - serviceFee;
    final total = _total(booking);
    if (_transferPending) {
      return _TransferPending(
        amount: total,
        expires: _heldUntil ??= DateTime.now().add(const Duration(minutes: 30)),
        busy: _busy,
        onSent: () => _pay(booking),
        onChange: () => setState(() {
          _transferPending = false;
          _method = PayMethod.card;
        }),
      );
    }
    if (_declined case final reason?) {
      return _Declined(
        reason: reason,
        amount: total,
        heldUntil: _heldUntil ??= _holdEnd(booking),
        showHmo: app.isDemo,
        onTransfer: () => setState(() {
          _declined = null;
          _method = PayMethod.transfer;
          _transferPending = true;
        }),
        onPick: (m) => setState(() {
          _declined = null;
          _method = m;
        }),
        onRetry: () => setState(() {
          _declined = null;
          _method = PayMethod.card;
        }),
      );
    }
    return Scaffold(
      appBar: pageBar(context, title: 'Review & pay'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          _BookingSummary(booking: booking),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Column(
              children: [
                _Line('${booking.mode.label} consult', naira(fee)),
                if (_method == PayMethod.hmo) ...[
                  const _Line('Covered by your HMO', 'Checked next', hmo: true),
                ] else ...[
                  _Line('Service fee', naira(serviceFee)),
                  const Divider(height: 20, color: NavidColors.line),
                  _Line('Total', naira(total), strong: true),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Pay with',
            style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
          ),
          const SizedBox(height: 8),
          for (final m in methods) ...[
            _MethodTile(
              method: m,
              selected: _method == m,
              enabled: !_busy,
              onTap: () => setState(() => _method = m),
            ),
            const SizedBox(height: 8),
          ],
          // Live transfers get their account number from Paystack.
          if (_method == PayMethod.transfer && app.isDemo) ...[
            _TransferDetails(amount: total),
            const SizedBox(height: 8),
          ],
          if (booking.holdUntil != null || app.isDemo) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (booking.holdUntil case final until?)
                  'We hold this time for you until ${clockLabel(until)}.',
                if (app.isDemo) 'Demo only: no money moves.',
              ].join(' '),
              textAlign: TextAlign.center,
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
          if (app.isDemo && _method == PayMethod.card)
            Center(
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _declined =
                            'Your bank stopped this payment. This often '
                            'happens with online spending limits.';
                        _heldUntil ??= _holdEnd(booking);
                      }),
                child: const Text('Demo: show a declined card'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _PayBar(
        total: total,
        label: switch (_method) {
          PayMethod.transfer => 'I’ve sent it',
          PayMethod.ussd => 'Get my USSD code',
          PayMethod.hmo => 'Check my HMO cover',
          PayMethod.card => 'Pay ${naira(total)}',
        },
        busy: _busy,
        busyLabel: _method == PayMethod.transfer
            ? 'Checking for your transfer…'
            : 'Processing…',
        onPay: () => _pay(booking),
      ),
    );
  }
}

class _BookingSummary extends StatelessWidget {
  const _BookingSummary({required this.booking});
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final d = booking.doctor;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NavidColors.forest,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: NavidColors.lime,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  d.initials,
                  style: jakarta(
                    15,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.name,
                      style: jakarta(16, FontWeight.w700, color: Colors.white),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${d.specialty} · ${booking.mode.label} consult',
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
          const SizedBox(height: 14),
          Row(
            children: [
              for (final (i, (k, v)) in [
                ('Date', booking.day.display),
                ('Time', '${booking.slot} WAT'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          k,
                          style: jakarta(
                            11,
                            FontWeight.w600,
                            color: NavidColors.limeSoft,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          v,
                          style: jakarta(
                            14,
                            FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({
    required this.method,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final PayMethod method;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, title, detail) = switch (method) {
      PayMethod.card => (
        Symbols.credit_card_rounded,
        'Card',
        AppScope.of(context).isDemo
            ? 'Visa •••• $demoCardLast4 · saved'
            : 'Debit or credit card',
      ),
      PayMethod.ussd => (
        Symbols.dialpad_rounded,
        'USSD code',
        'No internet needed · all major banks',
      ),
      PayMethod.transfer => (
        Symbols.account_balance_rounded,
        'Bank transfer',
        'Pay from any Nigerian bank app',
      ),
      PayMethod.hmo => (
        Symbols.health_and_safety_rounded,
        'HMO',
        'Insurance · we check your cover first',
      ),
    };
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: '$title, $detail',
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? NavidColors.forest : NavidColors.line,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: NavidColors.mint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: NavidColors.forest),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: jakarta(
                          14,
                          FontWeight.w700,
                          color: NavidColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                RadioDot(on: selected),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TransferDetails extends StatelessWidget {
  const _TransferDetails({required this.amount});
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NavidColors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Send exactly ${naira(amount)} to',
            style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      demoTransferAccount,
                      style: jakarta(
                        22,
                        FontWeight.w600,
                        color: NavidColors.forest,
                      ),
                    ),
                    Text(
                      '$demoTransferBank · $demoTransferName',
                      style: jakarta(
                        13,
                        FontWeight.w600,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () {
                  Clipboard.setData(
                    const ClipboardData(text: demoTransferAccount),
                  );
                  showDemoNote(context, 'Account number copied');
                },
                icon: const Icon(Symbols.content_copy_rounded, size: 18),
                label: const Text('Copy'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Send it within 30 minutes to keep your slot.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.strong = false, this.hmo = false});
  final String label;
  final String value;
  final bool strong;
  final bool hmo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: strong
                  ? jakarta(16, FontWeight.w700, color: NavidColors.ink)
                  : jakarta(
                      14,
                      hmo ? FontWeight.w600 : FontWeight.w500,
                      color: hmo ? NavidColors.green : NavidColors.muted,
                    ),
            ),
          ),
          if (hmo)
            Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: NavidColors.mint,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Text(
                value,
                style: jakarta(12, FontWeight.w700, color: NavidColors.green),
              ),
            )
          else
            Text(
              value,
              style: strong
                  ? jakarta(16, FontWeight.w800, color: NavidColors.forest)
                  : jakarta(14, FontWeight.w700, color: NavidColors.ink),
            ),
        ],
      ),
    );
  }
}

class _PayBar extends StatelessWidget {
  const _PayBar({
    required this.total,
    required this.label,
    required this.busy,
    required this.busyLabel,
    required this.onPay,
  });

  final int total;
  final String label;
  final bool busy;
  final String busyLabel;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Symbols.currency_exchange_rounded,
                    size: 14,
                    color: NavidColors.muted,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Full refund if you cancel 2 hours before',
                      style: jakarta(
                        12,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: busy ? null : onPay,
                child: busy
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: NavidColors.green,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(busyLabel),
                        ],
                      )
                    : Text(label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Confirmed extends StatelessWidget {
  const _Confirmed({required this.booking});
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final payment = booking.payment!;
    final isToday = booking.day.label == 'Today';
    return PopScope(
      // Going back would land on the booking form for a paid consult.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/home');
      },
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
            children: [
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: const BoxDecoration(
                    color: NavidColors.lime,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Symbols.check_rounded,
                    size: 48,
                    weight: 700,
                    color: NavidColors.forest,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'You’re booked',
                textAlign: TextAlign.center,
                style: text.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                '${booking.mode.label} consult with ${booking.doctor.name}\n'
                '${booking.when}',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: NavidColors.muted),
              ),
              const SizedBox(height: 28),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _Line('Paid', naira(payment.amount)),
                      _Line('Method', payment.method.label),
                      _Line('Reference', payment.reference),
                    ],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.push('/receipt'),
                  icon: const Icon(Symbols.receipt_long_rounded),
                  label: const Text('See receipt'),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Symbols.notifications_active_rounded,
                    size: 18,
                    color: NavidColors.green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'We’ll remind you 15 minutes before by SMS.',
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isToday) ...[
                  FilledButton(
                    onPressed: () =>
                        context.go(AppScope.read(context).joinRoute),
                    child: const Text('Go to waiting room'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => context.go('/home'),
                    child: const Text('Back to home'),
                  ),
                ] else ...[
                  FilledButton(
                    onPressed: () => context.go('/home'),
                    child: const Text('Back to home'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => showDemoNote(
                      context,
                      'Calendar is not connected in the demo.',
                    ),
                    icon: const Icon(Symbols.calendar_add_on_rounded),
                    label: const Text('Add to calendar'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NothingToPay extends StatelessWidget {
  const _NothingToPay();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: NavidColors.bg,
        surfaceTintColor: Colors.transparent,
        title: const Text('Pay'),
        titleTextStyle: text.titleLarge,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Symbols.receipt_long_rounded,
                size: 48,
                color: NavidColors.faint,
              ),
              const SizedBox(height: 12),
              Text('Nothing to pay yet', style: text.titleMedium),
              const SizedBox(height: 4),
              Text('Book a consult first.', style: text.bodySmall),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/doctors'),
                child: const Text('Find a doctor'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rebuilds every second with the time left until [end], as m:ss.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.end, required this.builder});
  final DateTime end;
  final Widget Function(BuildContext context, String left) builder;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var left = widget.end.difference(DateTime.now());
    if (left.isNegative) left = Duration.zero;
    final m = left.inMinutes;
    final s = (left.inSeconds % 60).toString().padLeft(2, '0');
    return widget.builder(context, '$m:$s');
  }
}

/// White foot strip: one big green button and a quiet text button.
class _StateActions extends StatelessWidget {
  const _StateActions({
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.onSecondary,
    this.busy = false,
    this.busyLabel = '',
  });

  final String primary;
  final VoidCallback onPrimary;
  final String secondary;
  final VoidCallback onSecondary;
  final bool busy;
  final String busyLabel;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: NavidColors.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: busy ? null : onPrimary,
              child: busy
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: NavidColors.green,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(child: Text(busyLabel)),
                      ],
                    )
                  : Text(primary),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: busy ? null : onSecondary,
              child: Text(secondary),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Declined extends StatelessWidget {
  const _Declined({
    required this.reason,
    required this.amount,
    required this.heldUntil,
    required this.showHmo,
    required this.onTransfer,
    required this.onPick,
    required this.onRetry,
  });

  final String reason;
  final int amount;
  final DateTime heldUntil;
  final bool showHmo;
  final VoidCallback onTransfer;
  final ValueChanged<PayMethod> onPick;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(context, title: 'Review & pay'),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        EmptyState(
          icon: Symbols.credit_card_off_rounded,
          tone: EmptyTone.warn,
          title: 'Your card was declined',
          body: [
            const TextSpan(
              text: 'Nothing was charged. ',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: NavidColors.ink,
              ),
            ),
            TextSpan(text: reason),
          ],
          children: [
            _Countdown(
              end: heldUntil,
              builder: (context, left) => StatusPill(
                icon: Symbols.timer_rounded,
                label: 'Slot held for $left',
                tone: EmptyTone.calm,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'Other ways to pay',
          style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
        ),
        const SizedBox(height: 8),
        InfoRows(
          rows: [
            InfoRow(
              icon: Symbols.account_balance_rounded,
              title: 'Bank transfer',
              subtitle: 'Usually confirmed in 2 minutes',
              onTap: onTransfer,
            ),
            InfoRow(
              icon: Symbols.dialpad_rounded,
              title: 'USSD',
              subtitle: 'Dial a code from any phone, no data needed',
              onTap: () => onPick(PayMethod.ussd),
            ),
            if (showHmo)
              InfoRow(
                icon: Symbols.health_and_safety_rounded,
                title: 'HMO cover',
                subtitle: 'Check if your plan pays for this consult',
                onTap: () => onPick(PayMethod.hmo),
              ),
          ],
        ),
      ],
    ),
    bottomNavigationBar: _StateActions(
      primary: 'Pay ${naira(amount)} by bank transfer',
      onPrimary: onTransfer,
      secondary: 'Try the card again',
      onSecondary: onRetry,
    ),
  );
}

class _TransferPending extends StatelessWidget {
  const _TransferPending({
    required this.amount,
    required this.expires,
    required this.busy,
    required this.onSent,
    required this.onChange,
  });

  final int amount;
  final DateTime expires;
  final bool busy;
  final VoidCallback onSent;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final label = jakarta(12, FontWeight.w700, color: NavidColors.muted);
    return Scaffold(
      appBar: pageBar(context, title: 'Bank transfer'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Transfer exactly', style: label),
                const SizedBox(height: 4),
                Text(
                  naira(amount),
                  style: display(
                    34,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ).copyWith(letterSpacing: -1),
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: NavidColors.line),
                const SizedBox(height: 16),
                Text('Account number', style: label),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        demoTransferAccount,
                        style: jakarta(
                          22,
                          FontWeight.w700,
                          color: NavidColors.ink,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: () {
                        Clipboard.setData(
                          const ClipboardData(text: demoTransferAccount),
                        );
                        showDemoNote(context, 'Account number copied');
                      },
                      icon: const Icon(Symbols.content_copy_rounded, size: 18),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('Account name', style: label),
                const SizedBox(height: 4),
                Text(
                  '$demoTransferName · $demoTransferBank',
                  style: jakarta(15, FontWeight.w600, color: NavidColors.ink),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: NavidColors.warnSoft,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: NavidColors.warn,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Waiting for your transfer',
                          style: jakarta(
                            14,
                            FontWeight.w700,
                            color: NavidColors.warn,
                          ),
                        ),
                        const SizedBox(height: 2),
                        _Countdown(
                          end: expires,
                          builder: (context, left) => Text(
                            'This account expires in $left',
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: NavidColors.warn,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Send the exact amount so we can match it to your booking. '
            'We confirm it automatically, usually within 2 minutes.',
            textAlign: TextAlign.center,
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ),
      bottomNavigationBar: _StateActions(
        primary: 'I’ve sent the money',
        onPrimary: onSent,
        secondary: 'Change payment method',
        onSecondary: onChange,
        busy: busy,
        busyLabel: 'Checking for your transfer…',
      ),
    );
  }
}
