import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException, Receipt;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../data/from_api.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// What one receipt shows, from the API or the demo data.
class _ReceiptView {
  const _ReceiptView({
    required this.paidOn,
    required this.amount,
    required this.title,
    required this.reference,
    required this.patient,
    required this.consultFee,
    this.hmoPays,
    required this.serviceNet,
    required this.vat,
    required this.paidWith,
    required this.processedBy,
    this.refunded = 0,
  });

  final String paidOn;
  final int amount;
  final String title;
  final String reference;
  final String patient;
  final int consultFee;
  final int? hmoPays;
  final int serviceNet;
  final int vat;
  final String paidWith;
  final String processedBy;
  final int refunded;

  factory _ReceiptView.fromApi(Receipt r) => _ReceiptView(
    paidOn: dateLabel(r.paidAt),
    amount: r.totalKobo ~/ 100,
    title: '${modeFromApi(r.mode)?.label ?? r.mode} consult · ${r.doctorName}',
    reference: r.reference,
    patient: '${r.patientName} · ${r.navidId}',
    consultFee: r.consultFeeKobo ~/ 100,
    // Rounded so the two lines add up to the service fee.
    serviceNet: r.serviceFeeKobo ~/ 100 - (r.vatKobo / 100).round(),
    vat: (r.vatKobo / 100).round(),
    paidWith:
        r.paidWith ??
        switch (r.method) {
          'ussd' => 'USSD',
          'transfer' => 'Bank transfer',
          _ => 'Card',
        },
    processedBy: r.processedBy,
    refunded: r.refundedKobo ~/ 100,
  );
}

/// The latest receipt and earlier payments.
class ReceiptScreen extends StatefulWidget {
  const ReceiptScreen({super.key});

  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  bool _saved = false;

  /// Live: the receipt from the server.
  late Future<Receipt?>? _live = _load();

  Future<Receipt?>? _load() {
    final app = AppScope.read(context);
    return app.isDemo ? null : app.loadReceipt();
  }

  _ReceiptView _demoView(AppState app, Booking? paid) {
    final doctor = paid?.doctor ?? demoDoctors.first;
    final mode = paid?.mode ?? ConsultMode.video;
    final fee = consultFee(doctor, mode);
    final payment =
        paid?.payment ??
        Payment(
          method: PayMethod.card,
          amount: fee + serviceFee,
          reference: 'NVD-482913',
        );
    final hmo = payment.method == PayMethod.hmo;
    final serviceNet = (serviceFee / (1 + vatRate)).round();
    return _ReceiptView(
      paidOn: '25 Nov 2026',
      amount: payment.amount,
      title: '${mode.label} consult · ${doctor.name}',
      reference: payment.reference,
      patient: '${app.patientFullName} · ${app.patientNavidId}',
      consultFee: fee,
      hmoPays: hmo ? fee - payment.amount : null,
      serviceNet: serviceNet,
      vat: serviceFee - serviceNet,
      paidWith: switch (payment.method) {
        PayMethod.card => 'Visa •••• $demoCardLast4',
        PayMethod.ussd => 'USSD',
        PayMethod.transfer => 'Bank transfer',
        PayMethod.hmo => 'HMO co-pay',
      },
      processedBy: 'Navid Pay (demo)',
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final paid = app.booking?.payment != null ? app.booking : null;
    final canJoin = paid != null && paid.isToday;
    final live = _live;

    final Widget body;
    if (live == null) {
      body = _body(context, _demoView(app, paid), earlier: true);
    } else {
      body = FutureBuilder<Receipt?>(
        future: live,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            final e = snap.error;
            return _Message(
              icon: Symbols.cloud_off_rounded,
              title: 'Couldn’t load your receipt',
              message: e is ApiException ? e.message : 'Try again.',
              action: 'Try again',
              onAction: () => setState(() => _live = _load()),
            );
          }
          final r = snap.data;
          if (r == null) {
            return const _Message(
              icon: Symbols.receipt_long_rounded,
              title: 'No payments yet',
              message: 'Receipts show here once you pay for a consult.',
            );
          }
          return _body(context, _ReceiptView.fromApi(r), earlier: false);
        },
      );
    }

    return Scaffold(
      appBar: pageBar(context, title: 'Payments & receipts'),
      body: body,
      bottomNavigationBar: BottomBar(
        children: [
          if (canJoin) ...[
            FilledButton(
              onPressed: () => context.go(app.joinRoute),
              child: const Text('Go to waiting room'),
            ),
            OutlinedButton(
              onPressed: () => context.go('/home'),
              child: const Text('Back to home'),
            ),
          ] else
            FilledButton(
              onPressed: () => context.go('/home'),
              child: const Text('Back to home'),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, _ReceiptView r, {required bool earlier}) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: NavidColors.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: NavidColors.forest,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Symbols.check_circle_rounded,
                          size: 16,
                          fill: 1,
                          color: NavidColors.limeSoft,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Paid · ${r.paidOn}',
                            style: jakarta(
                              12,
                              FontWeight.w600,
                              color: NavidColors.limeSoft,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      naira(r.amount),
                      style: display(28, FontWeight.w800, color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r.title,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.limeSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    KeyValueLine('Receipt no.', r.reference),
                    KeyValueLine('Patient', r.patient),
                    KeyValueLine('Consult fee', naira(r.consultFee)),
                    if (r.hmoPays case final hmo?)
                      KeyValueLine('HMO pays', '−${naira(hmo)}')
                    else ...[
                      KeyValueLine('Service charge', naira(r.serviceNet)),
                      KeyValueLine('VAT (7.5%)', naira(r.vat)),
                    ],
                    KeyValueLine('Paid with', r.paidWith),
                    KeyValueLine('Processed by', r.processedBy),
                    const Divider(height: 20, color: NavidColors.line),
                    KeyValueLine('Total paid', naira(r.amount), strong: true),
                    if (r.refunded > 0)
                      KeyValueLine('Refunded', naira(r.refunded)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: _lightOutline,
                onPressed: _saved ? null : () => setState(() => _saved = true),
                icon: Icon(
                  _saved ? Symbols.check_rounded : Symbols.download_rounded,
                ),
                label: Text(_saved ? 'Saved' : 'Download PDF'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: _lightOutline,
                onPressed: () =>
                    showDemoNote(context, 'Sharing is not in the demo.'),
                icon: const Icon(Symbols.ios_share_rounded),
                label: const Text('Share'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'PDF is 40 KB. Good for HMO claims and work sick-pay.',
          style: jakarta(
            12,
            FontWeight.w500,
            color: NavidColors.muted,
            height: 1.5,
          ),
        ),
        if (earlier) ...[
          const SizedBox(height: 16),
          RowsCard(
            title: 'Earlier payments',
            children: [
              for (final (title, detail, amount, refund) in const [
                (
                  'GP consult · Dr. Kemi Adeyemi',
                  '12 Oct 2026 · USSD',
                  8500,
                  false,
                ),
                (
                  'Blood test · partner clinic',
                  '14 Oct · HMO co-pay',
                  1000,
                  false,
                ),
                ('Refund · cancelled consult', '2 Sep · to card', 8500, true),
              ])
                ListTile(
                  leading: IconBadge(
                    refund ? Symbols.undo_rounded : Symbols.receipt_rounded,
                    color: NavidColors.bg,
                    iconColor: NavidColors.forest,
                  ),
                  title: Text(
                    title,
                    style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                  ),
                  subtitle: Text(
                    detail,
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                  trailing: Text(
                    '${refund ? '+' : ''}${naira(amount)}',
                    style: jakarta(
                      14,
                      FontWeight.w600,
                      color: refund ? NavidColors.green : NavidColors.forest,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

final _lightOutline = OutlinedButton.styleFrom(
  minimumSize: const Size.fromHeight(48),
  side: const BorderSide(color: Color(0xFFDCE3D6)),
  backgroundColor: Colors.white,
  textStyle: jakarta(14, FontWeight.w700),
);

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.onAction,
  });
  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: NavidColors.faint),
            const SizedBox(height: 12),
            Text(title, style: text.titleMedium),
            const SizedBox(height: 4),
            Text(message, style: text.bodySmall, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}
