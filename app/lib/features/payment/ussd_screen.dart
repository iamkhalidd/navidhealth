import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException, ApiPayment;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// Pay by dialling a bank USSD code. No internet or card needed.
class UssdScreen extends StatefulWidget {
  const UssdScreen({super.key});

  @override
  State<UssdScreen> createState() => _UssdScreenState();
}

/// The banks Navid's payment provider takes USSD from.
const _liveBanks = <UssdBank>[
  UssdBank('GTBank', '*737'),
  UssdBank('UBA', '*919'),
  UssdBank('Zenith', '*966'),
  UssdBank('Sterling', '*822'),
];

class _UssdScreenState extends State<UssdScreen> {
  UssdBank? _bank;
  bool _copied = false;
  bool _checking = false;
  Payment? _received;

  // Live: the payment the bank's code belongs to, and the check that runs
  // every few seconds until the money arrives.
  late final bool _live = !AppScope.read(context).isDemo;
  ApiPayment? _payment;
  String? _error;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _pickBank(UssdBank b) async {
    setState(() {
      _bank = b;
      _copied = false;
      _payment = null;
      _error = null;
    });
    if (!_live) return;
    _poll?.cancel();
    try {
      final p = await AppScope.read(context)
          .startPayment(PayMethod.ussd, bank: b.prefix!.substring(1));
      if (!mounted || _bank != b) return;
      setState(() => _payment = p);
      _poll = Timer.periodic(const Duration(seconds: 5), (_) => _check());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Live: asks the server once. True when the money arrived.
  Future<bool> _check() async {
    final id = _payment?.id;
    if (id == null || _received != null) return false;
    try {
      final p = await AppScope.read(context).checkPayment(id);
      if (!mounted) return false;
      if (p.isPaid) {
        _poll?.cancel();
        setState(
          () => _received = Payment(
            method: PayMethod.ussd,
            amount: p.amountKobo ~/ 100,
            reference: p.reference,
            id: p.id,
          ),
        );
        return true;
      }
      if (!p.isPending) {
        _poll?.cancel();
        setState(
          () => _error =
              p.failureReason ?? 'The payment didn’t go through. Try again.',
        );
      }
    } on ApiException {
      // The next check tries again.
    }
    return false;
  }

  Future<void> _checkNow(Booking booking, int amount) async {
    setState(() => _checking = true);
    if (_live) {
      final paid = await _check();
      if (!mounted) return;
      setState(() => _checking = false);
      if (!paid && _error == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nothing from your bank yet.')),
        );
      }
      return;
    }
    // Stand-in for the bank telling us the money arrived.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;
    final ref = (DateTime.now().millisecondsSinceEpoch % 1000000)
        .toString()
        .padLeft(6, '0');
    setState(() {
      _checking = false;
      _received = Payment(
        method: PayMethod.ussd,
        amount: amount,
        reference: 'NVD-$ref',
      );
    });
  }

  void _continue() {
    final app = AppScope.read(context);
    context.go('/receipt');
    app.markPaid(_received!);
  }

  @override
  Widget build(BuildContext context) {
    final booking = AppScope.of(context).booking;
    if (booking == null) {
      return Scaffold(
        appBar: pageBar(context, title: 'Pay with USSD'),
        body: const DoneView(
          mark: DoneMark(
            icon: Symbols.receipt_long_rounded,
            color: NavidColors.surfaceAlt,
            iconColor: NavidColors.faint,
          ),
          title: 'Nothing to pay yet',
          message: 'Book a consult first.',
        ),
      );
    }
    final amount = booking.total;
    final bank = _bank;
    final received = _received;
    final banks = _live ? _liveBanks : ussdBanks;
    // Live: the server's code, once it has one.
    String codeFor(UssdBank b) =>
        _live ? _payment?.ussdCode ?? 'Getting your code…' : b.codeFor(amount);

    return Scaffold(
      appBar: pageBar(
        context,
        eyebrow: '${booking.doctor.name} · ${naira(amount)}',
        title: 'Pay with USSD',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(
            'No internet or card needed. Dial the code from the phone line '
            'linked to your bank.',
            style: jakarta(
              14,
              FontWeight.w500,
              color: NavidColors.ink,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          const _H('1. Choose your bank'),
          const SizedBox(height: 10),
          GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: 60,
            ),
            children: [
              for (final b in banks)
                _BankTile(
                  bank: b,
                  selected: _bank == b,
                  onTap: received != null ? null : () => _pickBank(b),
                ),
            ],
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            NoteBox(
              icon: Symbols.error_rounded,
              tone: NoteTone.danger,
              text: error,
            ),
          ],
          if (bank != null) ...[
            const SizedBox(height: 16),
            const _H('2. Dial this code'),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              decoration: BoxDecoration(
                color: NavidColors.forest,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${bank.name} USSD',
                    style: jakarta(
                      12,
                      FontWeight.w600,
                      color: NavidColors.limeSoft,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    codeFor(bank),
                    style: display(
                      26,
                      FontWeight.w800,
                      color: Colors.white,
                    ).copyWith(letterSpacing: 1),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: NavidColors.lime,
                            foregroundColor: NavidColors.forest,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: () => showDemoNote(
                            context,
                            'Dialling is not connected in the demo.',
                          ),
                          icon: const Icon(Symbols.dialpad_rounded, size: 20),
                          label: const Text('Dial now'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.1,
                            ),
                            minimumSize: const Size.fromHeight(48),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: codeFor(bank)),
                            );
                            setState(() => _copied = true);
                          },
                          icon: Icon(
                            _copied
                                ? Symbols.check_rounded
                                : Symbols.content_copy_rounded,
                            size: 20,
                          ),
                          label: Text(_copied ? 'Copied' : 'Copy'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Your bank will ask for your PIN on the phone. Navid never '
              'sees it. Code expires in 10 minutes.',
              style: jakarta(
                12,
                FontWeight.w500,
                color: NavidColors.muted,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: received != null
                      ? const Color(0xFFE0F5BE)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: received != null
                      ? null
                      : Border.all(color: NavidColors.line),
                ),
                child: Row(
                  children: [
                    Icon(
                      received != null
                          ? Symbols.check_circle_rounded
                          : Symbols.hourglass_top_rounded,
                      size: 26,
                      fill: received != null ? 1 : 0,
                      color: received != null
                          ? NavidColors.green
                          : NavidColors.muted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            received != null
                                ? 'Payment received'
                                : 'Waiting for your bank',
                            style: jakarta(
                              14,
                              FontWeight.w800,
                              color: NavidColors.forest,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            received != null
                                ? '${naira(amount)} from ${bank.name} · ref '
                                      '${received.reference}'
                                : 'This page updates by itself when the money '
                                      'arrives. It can take up to 2 minutes.',
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: NavidColors.muted,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: bank == null
          ? null
          : BottomBar(
              children: [
                if (received != null)
                  FilledButton(
                    onPressed: _continue,
                    child: const Text('See receipt and continue'),
                  )
                else
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NavidColors.green,
                      side: const BorderSide(
                        color: NavidColors.forest,
                        width: 1.5,
                      ),
                    ),
                    onPressed: _checking
                        ? null
                        : () => _checkNow(booking, amount),
                    child: Text(
                      _checking ? 'Checking…' : 'I’ve paid, check now',
                    ),
                  ),
              ],
            ),
    );
  }
}

class _H extends StatelessWidget {
  const _H(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: jakarta(15, FontWeight.w800, color: NavidColors.forest),
    ),
  );
}

class _BankTile extends StatelessWidget {
  const _BankTile({
    required this.bank,
    required this.selected,
    required this.onTap,
  });
  final UssdBank bank;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = bank.name;
    final short = name.length <= 3
        ? name.toUpperCase()
        : name.substring(0, 2).toUpperCase();
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? const Color(0xFFE8F4E1) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? NavidColors.forest : NavidColors.line,
            width: 1.5,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? NavidColors.forest : NavidColors.bg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      short,
                      style: jakarta(
                        11,
                        FontWeight.w800,
                        color: selected ? Colors.white : NavidColors.forest,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          13,
                          FontWeight.w700,
                          color: NavidColors.forest,
                        ),
                      ),
                      if (bank.prefix != null)
                        Text(
                          '${bank.prefix}#',
                          style: jakarta(
                            11,
                            FontWeight.w600,
                            color: NavidColors.muted,
                          ),
                        ),
                    ],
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
