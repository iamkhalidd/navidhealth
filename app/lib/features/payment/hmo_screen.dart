import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/page.dart';

enum _Check { idle, checking, covered }

/// Checks the patient's HMO plan before paying, so they know their share.
class HmoScreen extends StatefulWidget {
  const HmoScreen({super.key});

  @override
  State<HmoScreen> createState() => _HmoScreenState();
}

class _HmoScreenState extends State<HmoScreen> {
  String _hmo = demoHmos.first.$1;
  final _id = TextEditingController(text: demoHmoMemberId);
  _Check _check = _Check.idle;

  String get _hmoName => demoHmos.firstWhere((h) => h.$1 == _hmo).$2;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _checkCover() async {
    setState(() => _check = _Check.checking);
    // Stand-in for asking the HMO.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (mounted) setState(() => _check = _Check.covered);
  }

  void _payShare(Booking booking, int share) {
    final app = AppScope.read(context);
    final ref = (DateTime.now().millisecondsSinceEpoch % 1000000)
        .toString()
        .padLeft(6, '0');
    final route = booking.isToday ? app.joinRoute : '/home';
    // Leave first: paying rebuilds the pay screen underneath.
    context.go(route);
    app.markPaid(
      Payment(method: PayMethod.hmo, amount: share, reference: 'NVD-$ref'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final booking = AppScope.of(context).booking;
    final unpaid = booking != null && booking.payment == null;
    final doctor = booking?.doctor ?? demoDoctors.first;
    final fee = consultFee(doctor, booking?.mode ?? ConsultMode.video);
    final covered = (fee * hmoCoverShare).round();
    final share = fee - covered;
    final busy = _check == _Check.checking;

    return Scaffold(
      appBar: pageBar(
        context,
        eyebrow: 'Health insurance',
        title: 'Use my HMO',
        fallback: '/profile',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Semantics(
            header: true,
            child: Text(
              'Your HMO',
              style: jakarta(15, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
          const SizedBox(height: 10),
          for (final (id, name) in demoHmos) ...[
            ChoiceTile(
              label: name,
              selected: _hmo == id,
              onTap: busy
                  ? null
                  : () => setState(() {
                      _hmo = id;
                      _check = _Check.idle;
                    }),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: SizedBox(
                height: 40,
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _hmo == id ? NavidColors.forest : NavidColors.bg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Symbols.health_and_safety_rounded,
                        size: 20,
                        color: _hmo == id ? Colors.white : NavidColors.forest,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        name,
                        style: jakarta(
                          14,
                          FontWeight.w700,
                          color: NavidColors.forest,
                        ),
                      ),
                    ),
                    RadioDot(on: _hmo == id),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          Text(
            'Enrollee ID',
            style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _id,
            enabled: !busy,
            onChanged: (_) => setState(() => _check = _Check.idle),
            style: jakarta(
              16,
              FontWeight.w500,
              color: NavidColors.ink,
            ).copyWith(letterSpacing: 1),
            decoration: const InputDecoration(
              hintText: 'Enrollee ID',
              helperText: 'On the front of your HMO card',
            ),
          ),
          const SizedBox(height: 16),
          switch (_check) {
            _Check.idle => const NoteBox(
              icon: Symbols.info_rounded,
              text:
                  'We check your plan with the HMO before you pay, so you '
                  'know your share now, not later.',
            ),
            _Check.checking => Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: NavidColors.muted,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Checking with $_hmoName…',
                      style: jakarta(
                        14,
                        FontWeight.w700,
                        color: NavidColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _Check.covered => Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: NavidColors.forest, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Symbols.verified_user_rounded,
                        size: 26,
                        fill: 1,
                        color: NavidColors.green,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'You’re covered',
                              style: jakarta(
                                16,
                                FontWeight.w800,
                                color: NavidColors.forest,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$_hmoName · Family Plus · active until Mar 2027',
                              style: jakarta(
                                12,
                                FontWeight.w500,
                                color: NavidColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final (i, (k, v, strong)) in [
                    ('Consult fee', naira(fee), false),
                    ('HMO pays', '− ${naira(covered)}', false),
                    ('You pay', naira(share), true),
                  ].indexed)
                    Container(
                      padding: EdgeInsets.only(
                        top: strong ? 12 : 10,
                        bottom: strong ? 0 : 10,
                      ),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: NavidColors.line),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              k,
                              style: jakarta(
                                strong ? 16 : 14,
                                strong ? FontWeight.w800 : FontWeight.w500,
                                color: NavidColors.ink,
                              ),
                            ),
                          ),
                          Text(
                            v,
                            style: jakarta(
                              strong ? 16 : 14,
                              strong ? FontWeight.w800 : FontWeight.w700,
                              color: i == 1
                                  ? NavidColors.green
                                  : NavidColors.forest,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'Specialist consults may need a referral code from your '
                    'HMO. Dr. ${doctor.name.split(' ').last}’s is approved.',
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          },
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          if (_check == _Check.covered)
            FilledButton(
              onPressed: unpaid
                  ? () => _payShare(booking, share)
                  : () => leavePage(context, fallback: '/profile'),
              child: Text(unpaid ? 'Pay ${naira(share)} and continue' : 'Done'),
            )
          else
            FilledButton(
              onPressed: busy || _id.text.trim().isEmpty ? null : _checkCover,
              child: Text(busy ? 'Checking…' : 'Check my cover'),
            ),
        ],
      ),
    );
  }
}
