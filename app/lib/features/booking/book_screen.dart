import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';

class BookScreen extends StatefulWidget {
  const BookScreen({super.key, required this.doctorId});
  final String doctorId;

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  late final Doctor? _doctor = AppScope.read(context)
      .doctorById(widget.doctorId);

  /// A paid booking with this doctor. Picking a new time moves it and keeps
  /// the payment instead of charging again.
  late final Booking? _paid = () {
    final b = AppScope.read(context).booking;
    return b != null && b.doctor.id == widget.doctorId && b.payment != null
        ? b
        : null;
  }();
  late final bool _live = !AppScope.read(context).isDemo;
  late ConsultMode _mode =
      _paid?.mode ?? _doctor?.modes.firstOrNull ?? ConsultMode.video;

  /// Live: the doctor's free days, null while they load.
  List<BookDay>? _liveDays;
  String? _slotsError;
  bool _busy = false;

  List<BookDay> get _days => _live ? _liveDays ?? const [] : bookDays;

  late BookDay _day =
      _paid?.day ??
      (_live ? const BookDay('', 0, {}, times: []) : bookDays.first);
  late String? _slot = _paid?.slot;
  late final _reason = TextEditingController(
    text:
        _paid?.reason ??
        (_live ? '' : 'Tightness in chest after climbing stairs, 3 days.'),
  );

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
    if (_live && _doctor != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadSlots());
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _loadSlots() async {
    setState(() {
      _liveDays = null;
      _slotsError = null;
    });
    try {
      final days = await AppScope.read(context).loadSlots(_doctor!.id, _mode);
      if (!mounted) return;
      setState(() {
        _liveDays = days;
        // Keep the picked day and time if they are still free.
        _day =
            days.where((d) => d.display == _day.display).firstOrNull ??
            days.firstOrNull ??
            const BookDay('', 0, {}, times: []);
        if (!(_day.times?.contains(_slot) ?? false)) _slot = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _slotsError = e.message);
    }
  }

  Future<void> _confirm() async {
    final app = AppScope.read(context);
    final booking = Booking(
      doctor: _doctor!,
      mode: _mode,
      day: _day,
      slot: _slot!,
      reason: _reason.text.trim(),
      payment: _paid?.payment,
      consultId: _paid?.consultId,
      start: _day.starts[_slot],
      price: _paid?.price,
    );
    if (_live) {
      setState(() => _busy = true);
      try {
        if (_paid == null) {
          await app.holdSlot(booking);
        } else {
          await app.moveBooking(booking);
        }
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
        // Someone may have taken the time: show what's free now.
        if (e.code.contains('slot') || e.status == 409) _loadSlots();
        return;
      }
      if (!mounted) return;
      setState(() => _busy = false);
      if (_paid == null) {
        context.push('/pay');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Moved to ${booking.when}. No extra charge.')),
        );
        _leave();
      }
      return;
    }
    if (_paid == null) {
      app.book(booking);
      context.push('/pay');
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Moved to ${booking.when}. No extra charge.')),
    );
    // Leave first: the router refreshes on state changes and would
    // otherwise undo the pop.
    _leave();
    app.book(booking);
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/doctors');
    }
  }

  /// Opened from a link there is nothing to pop, so give a way out anyway.
  Widget? _backButton() => context.canPop()
      ? null
      : IconButton(
          tooltip: 'Back',
          onPressed: _leave,
          icon: const Icon(Symbols.arrow_back_rounded),
        );

  Widget _guard(Widget child) => PopScope(
    canPop: context.canPop(),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final doctor = _doctor;
    if (doctor == null) {
      return _guard(
        Scaffold(
          appBar: AppBar(leading: _backButton()),
          body: const Center(child: Text('Doctor not found')),
        ),
      );
    }
    final paid = _paid;
    final small = jakarta(12, FontWeight.w600, color: NavidColors.muted);
    return _guard(
      AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: NavidColors.bg,
          body: ListView(
            padding: EdgeInsets.zero,
            children: [
              _DoctorHeader(
                doctor: doctor,
                title: paid == null ? 'Book a consult' : 'Reschedule',
                onBack: _leave,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ModeSwitch(
                      selected: _mode,
                      enabled: (m) =>
                          !_busy &&
                          doctor.modes.contains(m) &&
                          (paid == null || m == paid.mode),
                      onPick: (m) {
                        setState(() => _mode = m);
                        if (_live) _loadSlots();
                      },
                    ),
                    if (paid != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'You paid for a ${paid.mode.label.toLowerCase()} consult, so the type stays the same.',
                        style: small,
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _live || _day.monthName.isEmpty
                                ? 'Pick a day'
                                : '${_day.monthName} 2026',
                            style: _h2,
                          ),
                        ),
                        Text('Your time zone (WAT)', style: small),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_live && _slotsError != null)
                      _SlotsNote(
                        message: _slotsError!,
                        action: 'Try again',
                        onAction: _loadSlots,
                      )
                    else if (_live && _liveDays == null)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_days.isEmpty)
                      _SlotsNote(
                        message:
                            'No free times in the next 7 days for '
                            '${_mode.label.toLowerCase()}. Try another type or doctor.',
                      )
                    else ...[
                      SizedBox(
                        height: 80,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          padding: const EdgeInsets.only(bottom: 8),
                          itemCount: _days.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, i) {
                            final d = _days[i];
                            return _DayTile(
                              day: d,
                              selected: d.display == _day.display,
                              onTap: () => setState(() {
                                _day = d;
                                if (d.taken.contains(_slot) ||
                                    !(d.times ?? timeSlots).contains(_slot)) {
                                  _slot = null;
                                }
                              }),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text('Pick a time', style: _h2),
                      const SizedBox(height: 10),
                      // Four slots per row, three on very narrow phones.
                      LayoutBuilder(
                        builder: (context, box) {
                          final perRow = box.maxWidth >= 340 ? 4 : 3;
                          final width =
                              (box.maxWidth - 8 * (perRow - 1)) / perRow;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final t in _day.times ?? timeSlots)
                                SizedBox(
                                  width: width,
                                  child: _SlotChip(
                                    time: t,
                                    taken: _day.taken.contains(t),
                                    selected: _slot == t,
                                    onTap: () => setState(() => _slot = t),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      "What's bothering you?",
                      style: jakarta(
                        14,
                        FontWeight.w800,
                        color: NavidColors.night,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _reason,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 300,
                      textCapitalization: TextCapitalization.sentences,
                      style: jakarta(
                        14,
                        FontWeight.w500,
                        color: NavidColors.night,
                      ),
                      decoration: InputDecoration(
                        hintText:
                            'Describe your symptoms so the doctor can prepare',
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: const BorderSide(
                            color: Color(0xFFAEBBA8),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: const BorderSide(
                            color: Color(0xFF5FA82B),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                    Text('Only your doctor sees this.', style: small),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: _ConfirmBar(
            summary: _slot == null
                ? 'Pick a time'
                : '${_mode.label} · ${_day.display}, $_slot',
            price: paid == null
                ? naira(consultFee(doctor, _mode))
                : 'Already paid',
            action: _busy
                ? 'Holding…'
                : paid == null
                ? 'Confirm booking'
                : 'Save new time',
            onConfirm: _slot == null || _busy || _reason.text.trim().length < 2
                ? null
                : _confirm,
          ),
        ),
      ),
    );
  }
}

TextStyle get _h2 => display(18, FontWeight.w600, color: NavidColors.night);

class _DoctorHeader extends StatelessWidget {
  const _DoctorHeader({
    required this.doctor,
    required this.title,
    required this.onBack,
  });
  final Doctor doctor;
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final soft = jakarta(12, FontWeight.w500, color: NavidColors.limeSoft);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: NavidColors.heroGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
        boxShadow: [
          BoxShadow(
            color: Color(0x380C2016),
            blurRadius: 36,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(right: -80, top: -80, child: _ring(240, 0.22)),
          Positioned(right: -40, top: -40, child: _ring(160, 0.3)),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _glassButton('Back', Symbols.arrow_back_rounded, onBack),
                      Expanded(
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: jakarta(
                            15,
                            FontWeight.w700,
                            color: const Color(0xFFE4F7C8),
                          ),
                        ),
                      ),
                      _glassButton(
                        'Save doctor',
                        Symbols.bookmark_rounded,
                        () => showDemoNote(
                          context,
                          'Saved doctors are not in the demo.',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Container(
                        width: 68,
                        height: 68,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFFD6F5A3), Color(0xFF8ED04A)],
                          ),
                        ),
                        child: Text(
                          doctor.initials,
                          style: display(
                            22,
                            FontWeight.w700,
                            color: NavidColors.night,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doctor.name,
                              style: display(
                                24,
                                FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${doctor.role} · ${doctor.credentials}',
                              style: jakarta(
                                13,
                                FontWeight.w500,
                                color: NavidColors.limeSoft,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                if (doctor.availableNow) ...[
                                  const PulseDot(size: 8),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    doctor.availableNow
                                        ? 'Online now'
                                        : 'Next: ${doctor.nextSlot}',
                                    style: jakarta(
                                      12,
                                      FontWeight.w700,
                                      color: NavidColors.lime,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _stat('${doctor.years} yrs', 'Experience', soft),
                      const SizedBox(width: 8),
                      _stat(
                        doctor.rating.toStringAsFixed(1),
                        '${doctor.reviews} reviews',
                        soft,
                      ),
                      const SizedBox(width: 8),
                      _stat(
                        doctor.languages
                            .map(
                              (l) => l.length <= 3
                                  ? l.toUpperCase()
                                  : l.substring(0, 2).toUpperCase(),
                            )
                            .join(', '),
                        'Languages',
                        soft,
                        semantics: 'Speaks ${doctor.languages.join(', ')}',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassButton(String tooltip, IconData icon, VoidCallback onTap) =>
      Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.white.withValues(alpha: 0.12),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(icon, color: Colors.white, size: 22),
            ),
          ),
        ),
      );

  Widget _stat(
    String value,
    String label,
    TextStyle soft, {
    String? semantics,
  }) => Expanded(
    child: Semantics(
      label: semantics,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: display(18, FontWeight.w700, color: Colors.white),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: soft,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _ring(double size, double alpha) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: NavidColors.lime.withValues(alpha: alpha)),
      ),
    ),
  );
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({
    required this.selected,
    required this.enabled,
    required this.onPick,
  });
  final ConsultMode selected;
  final bool Function(ConsultMode) enabled;
  final ValueChanged<ConsultMode> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE4EADD),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          for (final m in ConsultMode.values)
            Expanded(
              child: Semantics(
                inMutuallyExclusiveGroup: true,
                checked: m == selected,
                enabled: enabled(m),
                child: Material(
                  color: m == selected
                      ? NavidColors.forest
                      : Colors.transparent,
                  shape: const StadiumBorder(),
                  elevation: m == selected ? 4 : 0,
                  shadowColor: const Color(0x66123222),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: enabled(m) && m != selected ? () => onPick(m) : null,
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      child: Text(
                        m.label,
                        style: jakarta(
                          14,
                          FontWeight.w800,
                          color: m == selected
                              ? NavidColors.lime
                              : enabled(m)
                              ? const Color(0xFF3E4E43)
                              : NavidColors.faint,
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

/// Live: why there are no times to pick, and maybe a retry.
class _SlotsNote extends StatelessWidget {
  const _SlotsNote({required this.message, this.action, this.onAction});
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: NavidColors.line),
      ),
      child: Row(
        children: [
          const Icon(Symbols.event_busy_rounded, color: NavidColors.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodySmall),
          ),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({
    required this.day,
    required this.selected,
    required this.onTap,
  });
  final BookDay day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      label: '${day.label} ${day.date} ${day.monthName}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x598ED04A),
                    blurRadius: 20,
                    offset: Offset(0, 10),
                  ),
                ]
              : NavidColors.cardShadow,
        ),
        child: Material(
          color: selected ? NavidColors.lime : Colors.white,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: onTap,
            child: SizedBox(
              width: 64,
              height: 68,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    day.label,
                    style: jakarta(
                      12,
                      FontWeight.w600,
                      color: NavidColors.night.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${day.date}',
                    style: display(
                      20,
                      FontWeight.w700,
                      color: NavidColors.night,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({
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
    final fg = taken
        ? const Color(0xFF6A776D)
        : selected
        ? Colors.white
        : NavidColors.night;
    return Semantics(
      button: true,
      enabled: !taken,
      selected: selected,
      label: taken ? '$time, taken' : time,
      excludeSemantics: true,
      child: Material(
        color: taken
            ? const Color(0xFFEBEFE6)
            : selected
            ? NavidColors.forest
            : Colors.white,
        shape: StadiumBorder(
          side: taken || selected
              ? BorderSide.none
              : const BorderSide(color: Color(0xFFDCE3D6)),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: taken ? null : onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                time,
                style: jakarta(13, FontWeight.w700, color: fg).copyWith(
                  decoration: taken ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfirmBar extends StatelessWidget {
  const _ConfirmBar({
    required this.summary,
    required this.price,
    required this.action,
    required this.onConfirm,
  });
  final String summary;
  final String price;
  final String action;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xEBFFFFFF),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Color(0x140C2016),
            blurRadius: 30,
            offset: Offset(0, -12),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(
                        12,
                        FontWeight.w600,
                        color: const Color(0xFF4B5B4F),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      price,
                      style: display(
                        22,
                        FontWeight.w700,
                        color: NavidColors.night,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: NavidColors.forest,
                    foregroundColor: Colors.white,
                    textStyle: jakarta(16, FontWeight.w800),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: onConfirm,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          action,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Symbols.arrow_forward_rounded,
                        size: 20,
                        color: onConfirm == null ? null : NavidColors.lime,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
