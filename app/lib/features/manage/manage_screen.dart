import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

const cancelReasons = [
  'I feel better',
  'I can’t make this time',
  'I want a different doctor',
  'Something else',
];

/// Move or cancel the next consult.
class ManageScreen extends StatefulWidget {
  const ManageScreen({super.key});

  @override
  State<ManageScreen> createState() => _ManageScreenState();
}

class _ManageScreenState extends State<ManageScreen> {
  /// The consult being changed. Home shows a demo consult when nothing is
  /// booked, so stand in for that one.
  late final Booking _booking =
      AppScope.read(context).booking ??
      Booking(
        doctor: demoDoctors.first,
        mode: ConsultMode.video,
        day: bookDays.first,
        slot: '2:30 PM',
        reason: '',
        payment: Payment(
          method: PayMethod.card,
          amount: consultFee(demoDoctors.first, ConsultMode.video) + serviceFee,
          reference: 'NVD-482913',
        ),
      );

  bool _cancel = false;
  late BookDay _day = _booking.day;
  String? _slot;
  String? _reason;

  /// Set once the change is made: "moved" or "cancelled".
  String? _done;

  int get _refund =>
      _booking.payment?.amount ??
      consultFee(_booking.doctor, _booking.mode) + serviceFee;

  void _move() {
    final app = AppScope.read(context);
    final moved = Booking(
      doctor: _booking.doctor,
      mode: _booking.mode,
      day: _day,
      slot: _slot!,
      reason: _booking.reason,
      payment: _booking.payment,
    );
    setState(() => _done = 'moved');
    app.book(moved);
  }

  void _cancelIt() {
    setState(() => _done = 'cancelled');
    AppScope.read(context).cancelBooking();
  }

  String get _newWhen => '${_day.display}, $_slot';

  @override
  Widget build(BuildContext context) {
    if (_done != null) return _doneView(context);
    final b = _booking;
    final lastName = b.doctor.name.split(' ').last;
    return Scaffold(
      appBar: pageBar(
        context,
        eyebrow: '${b.doctor.name} · ${b.when}',
        title: 'Change consult',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFE1E7DB),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                for (final (v, label) in const [
                  (false, 'Reschedule'),
                  (true, 'Cancel'),
                ])
                  Expanded(
                    child: Semantics(
                      selected: _cancel == v,
                      button: true,
                      child: Material(
                        color: _cancel == v ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _cancel = v),
                          child: SizedBox(
                            height: 40,
                            child: Center(
                              child: Text(
                                label,
                                style: jakarta(
                                  14,
                                  FontWeight.w700,
                                  color: _cancel == v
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
          ),
          const SizedBox(height: 16),
          const NoteBox(
            icon: Symbols.schedule_rounded,
            text:
                'Free to change or cancel up to 15 minutes before the start. '
                'After that, you get a 50% refund.',
          ),
          const SizedBox(height: 20),
          if (!_cancel) ...[
            const _H('Pick a day'),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final (i, d) in bookDays.take(4).indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _Pick(
                      label: d.display,
                      selected: _day == d,
                      height: 68,
                      onTap: () => setState(() {
                        _day = d;
                        if (d.taken.contains(_slot)) _slot = null;
                      }),
                      builder: (fg, sub) => Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            d.label,
                            style: jakarta(12, FontWeight.w600, color: sub),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${d.date}',
                            style: jakarta(18, FontWeight.w800, color: fg),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 20),
            const _H('Pick a time'),
            const SizedBox(height: 10),
            GridView(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                mainAxisExtent: 44,
              ),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final t in timeSlots)
                  _TimeChip(
                    time: t,
                    taken:
                        _day.taken.contains(t) ||
                        (_day == b.day && t == b.slot),
                    selected: _slot == t,
                    onTap: () => setState(() => _slot = t),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Times shown in WAT. Same doctor, same fee.',
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _H('Why are you cancelling?'),
                  const SizedBox(height: 6),
                  for (final (i, r) in cancelReasons.indexed)
                    Semantics(
                      selected: _reason == r,
                      button: true,
                      child: InkWell(
                        onTap: () => setState(() => _reason = r),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          decoration: BoxDecoration(
                            border: i == 0
                                ? null
                                : const Border(
                                    top: BorderSide(color: NavidColors.line),
                                  ),
                          ),
                          child: Row(
                            children: [
                              RadioDot(on: _reason == r),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  r,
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
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: NavidColors.forest,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Symbols.payments_rounded,
                    size: 24,
                    color: NavidColors.lime,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Full refund · ${naira(_refund)}',
                          style: jakarta(
                            15,
                            FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Back to your card ending $demoCardLast4. It can '
                          'take 3 to 5 working days to show.',
                          style: jakarta(
                            12,
                            FontWeight.w500,
                            color: NavidColors.limeSoft,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() => _cancel = false),
              child: const Text(
                'Feeling better? You can reschedule for free instead',
              ),
            ),
          ],
          if (!_cancel) const SizedBox(height: 4),
          if (!_cancel)
            Text(
              'Dr. $lastName will get a message about the change.',
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          if (!_cancel)
            FilledButton(
              onPressed: _slot == null ? null : _move,
              child: Text(_slot == null ? 'Pick a time' : 'Move to $_newWhen'),
            )
          else
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: NavidColors.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: _reason == null ? null : _cancelIt,
              child: Text(
                _reason == null
                    ? 'Choose a reason'
                    : 'Cancel and refund ${naira(_refund)}',
              ),
            ),
        ],
      ),
    );
  }

  Widget _doneView(BuildContext context) {
    final moved = _done == 'moved';
    final lastName = _booking.doctor.name.split(' ').last;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/home');
      },
      child: Scaffold(
        body: SafeArea(
          child: DoneView(
            mark: moved
                ? const DoneMark(icon: Symbols.event_available_rounded)
                : const DoneMark(
                    icon: Symbols.event_busy_rounded,
                    color: NavidColors.surfaceAlt,
                    iconColor: NavidColors.forest,
                  ),
            title: moved ? 'Moved to $_newWhen' : 'Consult cancelled',
            message: moved
                ? 'We’ve told Dr. $lastName and sent you an SMS with the new '
                      'time.'
                : 'Your refund of ${naira(_refund)} is on its way. It can '
                      'take 3 to 5 working days to show on your card.',
          ),
        ),
        bottomNavigationBar: BottomBar(
          children: [
            FilledButton(
              onPressed: () => context.go('/home'),
              child: const Text('Back to home'),
            ),
            if (moved)
              OutlinedButton.icon(
                onPressed: () => showDemoNote(
                  context,
                  'Calendar is not connected in the demo.',
                ),
                icon: const Icon(Symbols.calendar_add_on_rounded),
                label: const Text('Add to my calendar'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TimeChip extends StatelessWidget {
  const _TimeChip({
    required this.time,
    required this.taken,
    required this.selected,
    required this.onTap,
  });

  final String time;
  final bool taken;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Pick(
      label: taken ? '$time, taken' : time,
      selected: selected,
      height: 44,
      radius: 14,
      onTap: taken ? null : onTap,
      builder: (fg, _) => Center(
        child: Text(
          time,
          style: jakarta(
            14,
            FontWeight.w700,
            color: taken ? NavidColors.faint : fg,
            decoration: taken ? TextDecoration.lineThrough : null,
          ),
        ),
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
      style: jakarta(16, FontWeight.w800, color: NavidColors.forest),
    ),
  );
}

/// A tile that turns forest when picked.
class _Pick extends StatelessWidget {
  const _Pick({
    required this.label,
    required this.selected,
    required this.height,
    required this.onTap,
    required this.builder,
    this.radius = 16,
  });

  final String label;
  final bool selected;
  final double height;
  final double radius;
  final VoidCallback? onTap;
  final Widget Function(Color fg, Color sub) builder;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    selected: selected,
    button: true,
    excludeSemantics: true,
    child: Material(
      color: selected ? NavidColors.forest : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(
          color: selected ? NavidColors.forest : NavidColors.line,
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: builder(
            selected ? Colors.white : NavidColors.forest,
            selected ? NavidColors.limeSoft : NavidColors.muted,
          ),
        ),
      ),
    ),
  );
}
