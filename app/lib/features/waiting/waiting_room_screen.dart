import 'dart:async';
import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException, Consult;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../data/from_api.dart' show clockLabel;
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// Device check while the doctor gets ready. In the demo the checks are
/// simulated and the doctor "joins" after [doctorJoinDelay]; live, the app
/// checks in with the server every [pollEvery] until the doctor lets the
/// patient in.
class WaitingRoomScreen extends StatelessWidget {
  const WaitingRoomScreen({
    super.key,
    this.doctorJoinDelay = const Duration(seconds: 8),
    this.pollEvery = const Duration(seconds: 3),
  });

  final Duration doctorJoinDelay;
  final Duration pollEvery;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final booking = app.booking;
    final live = !app.isDemo && booking?.consultId != null;
    // Only start the device check and timers once the consult is paid.
    if (booking != null && booking.payment == null) {
      return _Notice(
        icon: Symbols.lock_clock_rounded,
        title: 'Finish paying to join',
        body: 'Your consult is held for 30 minutes.',
        action: 'Go to payment',
        onAction: () => context.go('/pay'),
      );
    }
    if (booking != null && !booking.isToday) {
      return _Notice(
        icon: Symbols.event_upcoming_rounded,
        title: 'Your consult is on ${booking.day.display}',
        body:
            '${booking.when} with ${booking.doctor.name}. '
            'The waiting room opens 10 minutes before.',
        action: 'Back to home',
        onAction: () => context.go('/home'),
      );
    }
    return _Room(
      booking: booking,
      doctorJoinDelay: doctorJoinDelay,
      live: live,
      pollEvery: pollEvery,
    );
  }
}

class _Room extends StatefulWidget {
  const _Room({
    required this.booking,
    required this.doctorJoinDelay,
    required this.live,
    required this.pollEvery,
  });

  final Booking? booking;
  final Duration doctorJoinDelay;
  final bool live;
  final Duration pollEvery;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> with SingleTickerProviderStateMixin {
  bool _camOn = true;
  bool _micOn = true;
  int _checksDone = 0;
  bool _doctorReady = false;
  Timer? _checkTimer;
  Timer? _joinTimer;
  late final AnimationController _level = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  /// Live: what the server last said, when it isn't "waiting".
  String? _note;

  /// Live: the consult can't be joined any more.
  String? _blocked;

  /// The phone refused camera or mic access (demo trigger for now).
  bool _devicesBlocked = false;

  /// The doctor is running late: when they now expect to start.
  DateTime? _lateUntil;

  /// The patient chose "Keep waiting", so the other options fold away.
  bool _keepWaiting = false;

  void _runLate() {
    _joinTimer?.cancel();
    setState(() {
      _doctorReady = false;
      _keepWaiting = false;
      _lateUntil = DateTime.now().add(const Duration(minutes: 10));
    });
    _joinTimer = Timer(widget.doctorJoinDelay * 3, () {
      setState(() {
        _doctorReady = true;
        _lateUntil = null;
      });
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.live) {
      // AppScope.read is safe here (no dependency is registered).
      unawaited(_checkIn());
      return;
    }
    _checkTimer = Timer.periodic(const Duration(milliseconds: 700), (t) {
      setState(() => _checksDone++);
      if (_checksDone >= 3) t.cancel();
    });
    _joinTimer = Timer(widget.doctorJoinDelay, () {
      setState(() => _doctorReady = true);
    });
  }

  /// Live: tells the server the patient is here and asks whether the doctor
  /// has let them in yet; then checks again later.
  Future<void> _checkIn() async {
    final app = AppScope.read(context);
    var next = widget.pollEvery;
    try {
      final live = await app.joinConsult();
      if (!mounted) return;
      final c = live.consult;
      if (c.isOver) return _finished(app, c);
      setState(() {
        _checksDone = 1;
        _note = null;
        _doctorReady =
            live.call != null ||
            (c.mode == 'chat' && c.status == 'in_progress');
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      switch (e.code) {
        case 'consent_needed':
          context.go('/consent');
          return;
        case 'ended':
          try {
            final c = await app.refreshConsult();
            if (!mounted) return;
            if (c.isOver && c.status != 'no_show') return _finished(app, c);
          } on ApiException {
            // Fall through to the plain message.
          }
          if (mounted) setState(() => _blocked = e.message);
          return;
        case 'too_late' || 'not_joinable':
          setState(() => _blocked = e.message);
          return;
        case 'too_early':
          next = widget.pollEvery * 5;
        case 'network':
          _checksDone = 0;
      }
      setState(() {
        _note = e.message;
        _doctorReady = false;
      });
    }
    _joinTimer = Timer(next, _checkIn);
  }

  void _finished(AppState app, Consult c) {
    app.consultEnded(c);
    context.go('/summary');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLevel();
  }

  /// The mic meter moves only while the mic is on and motion is allowed.
  void _syncLevel() {
    final still = MediaQuery.disableAnimationsOf(context);
    if (_micOn && !still) {
      if (!_level.isAnimating) _level.repeat(reverse: true);
    } else {
      _level.stop();
    }
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _joinTimer?.cancel();
    _level.dispose();
    super.dispose();
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    // Without a booking, Home shows a demo consult; use the same one here.
    final doctor = booking?.doctor ?? demoDoctors.first;
    final mode = booking?.mode ?? ConsultMode.video;
    final blocked = _blocked;
    if (blocked != null) {
      return _Notice(
        icon: Symbols.event_busy_rounded,
        title: blocked,
        body: 'Book again if you still need to see a doctor.',
        action: 'Back to home',
        onAction: () => context.go('/home'),
      );
    }
    // Live, the camera and mic are only opened once the call starts, so the
    // one real check here is reaching the server.
    final checks = [
      if (!widget.live && mode == ConsultMode.video) 'Camera',
      if (!widget.live && mode != ConsultMode.chat) 'Microphone',
      'Connection',
    ];
    final checksOk = _checksDone >= checks.length;
    final canJoin = _doctorReady && checksOk;
    final shortName = 'Dr. ${doctor.name.split(' ').last}';

    final devices = !widget.live && mode != ConsultMode.chat;
    if (_devicesBlocked && devices) {
      return _DevicesBlocked(
        doctorName: shortName,
        onSettings: () {
          showDemoNote(
            context,
            'Opening Settings is not in the demo. Access is back on.',
          );
          setState(() => _devicesBlocked = false);
        },
        onChat: () {
          showDemoNote(context, 'Switching to chat is not in the demo yet.');
          setState(() => _devicesBlocked = false);
        },
        onBack: _leave,
      );
    }
    final lateUntil = _lateUntil;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: pageBar(
          context,
          eyebrow: '${mode.label} consult · ${booking?.when ?? 'Today'}',
          title: 'Waiting room',
          leading: SquareIconButton(
            tooltip: 'Leave waiting room',
            icon: Symbols.arrow_back_rounded,
            onPressed: _leave,
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            _DoctorStatus(
              doctor: doctor,
              ready: _doctorReady,
              waiting: widget.live
                  ? _note ?? 'Will let you in shortly'
                  : lateUntil != null
                  ? 'Running late · new start ${clockLabel(lateUntil)}'
                  : 'Finishing a consult · about 2 min',
              checks: checks,
              checksDone: _checksDone,
            ),
            const SizedBox(height: 16),
            if (lateUntil != null && !_doctorReady) ...[
              _RunningLate(
                doctorName: shortName,
                startsAt: lateUntil,
                specialty: doctor.specialty,
                folded: _keepWaiting,
                onOther: () => context.go(
                  '/doctors?specialty=${Uri.encodeComponent(doctor.specialty)}&now=1',
                ),
                onReschedule: () => context.push('/manage'),
              ),
              const SizedBox(height: 16),
            ],
            if (devices) ...[
              Semantics(
                header: true,
                child: Text(
                  mode == ConsultMode.video
                      ? 'Check your camera and sound'
                      : 'Check your sound',
                  style: jakarta(
                    16,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (mode == ConsultMode.video) ...[
                _SelfPreview(
                  camOn: _camOn,
                  onToggle: () => setState(() => _camOn = !_camOn),
                ),
                const SizedBox(height: 10),
              ],
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Column(
                children: [
                  if (devices)
                    _CheckRow(
                      first: true,
                      icon: _micOn
                          ? Symbols.mic_rounded
                          : Symbols.mic_off_rounded,
                      title: 'Microphone',
                      detail: _micOn
                          ? 'Say something. The bars should move.'
                          : 'Your mic is off',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _MicMeter(on: _micOn, level: _level),
                          const SizedBox(width: 8),
                          _RoundToggle(
                            on: _micOn,
                            onIcon: Symbols.mic_rounded,
                            offIcon: Symbols.mic_off_rounded,
                            label: 'Microphone',
                            onTap: () => setState(() {
                              _micOn = !_micOn;
                              _syncLevel();
                            }),
                          ),
                        ],
                      ),
                    )
                  else
                    _CheckRow(
                      first: true,
                      icon: mode == ConsultMode.chat
                          ? Symbols.chat_rounded
                          : Symbols.mic_rounded,
                      title: mode == ConsultMode.chat
                          ? 'Chat consult'
                          : 'Camera and mic',
                      detail: switch (mode) {
                        ConsultMode.chat => 'No camera or mic needed',
                        ConsultMode.audio =>
                          'Your mic turns on when the call starts',
                        ConsultMode.video =>
                          'Your camera and mic turn on when the call starts',
                      },
                    ),
                  _CheckRow(
                    icon: Symbols.signal_cellular_alt_rounded,
                    title: checksOk
                        ? 'Connection is good'
                        : 'Checking connection…',
                    detail: mode == ConsultMode.video
                        ? 'A video consult uses about 6 MB a minute'
                        : 'An audio consult uses under 1 MB a minute',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              child: InkWell(
                borderRadius: BorderRadius.circular(26),
                onTap: () =>
                    showDemoNote(context, 'Sharing files is not in the demo.'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Symbols.add_photo_alternate_rounded,
                        size: 24,
                        color: NavidColors.forest,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Share a photo or report',
                              style: jakarta(
                                14,
                                FontWeight.w700,
                                color: NavidColors.ink,
                              ),
                            ),
                            Text(
                              '$shortName can look at it before you join',
                              style: jakarta(
                                12,
                                FontWeight.w500,
                                color: NavidColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Symbols.chevron_right_rounded,
                        size: 22,
                        color: NavidColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: NavidColors.danger,
                ),
                onPressed: () => context.push('/emergency'),
                icon: const Icon(Symbols.emergency_rounded, size: 18),
                label: const Text('Feeling worse while you wait? Get help now'),
              ),
            ),
            if (!widget.live && !_doctorReady) ...[
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (lateUntil == null)
                    TextButton(
                      onPressed: _runLate,
                      child: const Text('Demo: doctor runs late'),
                    ),
                  if (devices)
                    TextButton(
                      onPressed: () => setState(() => _devicesBlocked = true),
                      child: const Text('Demo: camera blocked'),
                    ),
                ],
              ),
            ],
          ],
        ),
        bottomNavigationBar: BottomBar(
          children: [
            if (lateUntil != null && !_doctorReady && !_keepWaiting)
              FilledButton(
                onPressed: () => setState(() => _keepWaiting = true),
                child: const Text('Keep waiting'),
              )
            else
              FilledButton.icon(
                onPressed: canJoin
                    ? () => context.pushReplacement('/call')
                    : null,
                icon: Icon(
                  mode == ConsultMode.chat
                      ? Symbols.chat_rounded
                      : mode == ConsultMode.audio
                      ? Symbols.call_rounded
                      : Symbols.videocam_rounded,
                ),
                label: Text(
                  canJoin
                      ? 'Join ${mode.label.toLowerCase()} call'
                      : !checksOk
                      ? 'Checking your device…'
                      : 'Waiting for $shortName…',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SelfPreview extends StatelessWidget {
  const _SelfPreview({required this.camOn, required this.onToggle});
  final bool camOn;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 168,
      decoration: BoxDecoration(
        color: const Color(0xFF08170F),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Stack(
        children: [
          Center(
            child: camOn
                ? Semantics(
                    label: 'Camera preview (demo)',
                    child: Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: NavidColors.forest,
                        shape: BoxShape.circle,
                        border: Border.all(color: NavidColors.lime, width: 3),
                      ),
                      child: Text(
                        'AO',
                        style: display(
                          24,
                          FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Symbols.videocam_off_rounded,
                        size: 32,
                        color: NavidColors.limeSoft,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Camera is off',
                        style: jakarta(
                          13,
                          FontWeight.w600,
                          color: NavidColors.limeSoft,
                        ),
                      ),
                    ],
                  ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xD916301F),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Text(
                'You',
                style: jakarta(12, FontWeight.w700, color: Colors.white),
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: 12,
            child: _RoundToggle(
              on: camOn,
              onIcon: Symbols.videocam_rounded,
              offIcon: Symbols.videocam_off_rounded,
              label: 'Camera',
              onTap: onToggle,
              light: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.icon,
    required this.title,
    required this.detail,
    this.trailing,
    this.first = false,
  });
  final IconData icon;
  final String title;
  final String detail;
  final Widget? trailing;
  final bool first;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: BoxDecoration(
      border: first
          ? null
          : const Border(top: BorderSide(color: NavidColors.line)),
    ),
    child: Row(
      children: [
        Icon(icon, size: 24, color: NavidColors.forest),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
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
        if (trailing case final w?) ...[const SizedBox(width: 8), w],
      ],
    ),
  );
}

class _MicMeter extends StatelessWidget {
  const _MicMeter({required this.on, required this.level});
  final bool on;
  final Animation<double> level;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: on ? 'Microphone is picking up sound' : 'Microphone is off',
      excludeSemantics: true,
      child: Container(
        height: 28,
        alignment: Alignment.center,
        child: on
            ? AnimatedBuilder(
                animation: level,
                builder: (context, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 5; i++) ...[
                      if (i > 0) const SizedBox(width: 3),
                      Container(
                        width: 4,
                        height:
                            6 +
                            12 *
                                (0.35 +
                                    0.65 *
                                        math
                                            .sin(
                                              (level.value + i * 0.23) *
                                                  math.pi,
                                            )
                                            .abs()),
                        decoration: BoxDecoration(
                          color: NavidColors.forest,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ],
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _RoundToggle extends StatelessWidget {
  const _RoundToggle({
    required this.on,
    required this.onIcon,
    required this.offIcon,
    required this.label,
    required this.onTap,
    this.light = false,
  });

  final bool on;
  final IconData onIcon;
  final IconData offIcon;
  final String label;
  final VoidCallback onTap;

  /// White on the dark camera preview.
  final bool light;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      toggled: on,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: light
            ? Colors.white
            : on
            ? NavidColors.mint
            : NavidColors.dangerSoft,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              on ? onIcon : offIcon,
              size: 22,
              color: on ? NavidColors.forest : NavidColors.danger,
            ),
          ),
        ),
      ),
    );
  }
}

class _DoctorStatus extends StatelessWidget {
  const _DoctorStatus({
    required this.doctor,
    required this.ready,
    required this.waiting,
    required this.checks,
    required this.checksDone,
  });

  final Doctor doctor;
  final bool ready;

  /// What to say while the doctor isn't ready.
  final String waiting;
  final List<String> checks;
  final int checksDone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NavidColors.forest,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: NavidColors.lime,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  doctor.initials,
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
                      doctor.name,
                      style: jakarta(16, FontWeight.w800, color: Colors.white),
                    ),
                    Text(
                      doctor.role,
                      style: jakarta(
                        12,
                        FontWeight.w500,
                        color: NavidColors.limeSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      ready
                          ? Symbols.check_circle_rounded
                          : Symbols.schedule_rounded,
                      size: 16,
                      color: NavidColors.lime,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      ready ? 'Ready' : 'Waiting',
                      style: jakarta(12, FontWeight.w700, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              ready ? 'Ready for you' : waiting,
              style: jakarta(
                13,
                ready ? FontWeight.w700 : FontWeight.w500,
                color: ready ? NavidColors.lime : const Color(0xFFE0F5BE),
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, c) in checks.indexed)
                _CheckChip(label: c, done: checksDone > i),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckChip extends StatelessWidget {
  const _CheckChip({required this.label, required this.done});
  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          done
              ? const Icon(
                  Symbols.check_circle_rounded,
                  size: 16,
                  color: NavidColors.lime,
                )
              : const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: NavidColors.limeSoft,
                  ),
                ),
          const SizedBox(width: 6),
          Text(
            done && label == 'Connection' ? 'Connection good' : label,
            style: jakarta(12, FontWeight.w600, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: pageBar(context, title: 'Waiting room'),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: NavidColors.faint),
              const SizedBox(height: 12),
              Text(title, textAlign: TextAlign.center, style: text.titleMedium),
              const SizedBox(height: 4),
              Text(body, textAlign: TextAlign.center, style: text.bodySmall),
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(action)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Amber card: the doctor is late, here is the new time and what else
/// the patient can do.
class _RunningLate extends StatelessWidget {
  const _RunningLate({
    required this.doctorName,
    required this.startsAt,
    required this.specialty,
    required this.folded,
    required this.onOther,
    required this.onReschedule,
  });

  final String doctorName;
  final DateTime startsAt;
  final String specialty;
  final bool folded;
  final VoidCallback onOther;
  final VoidCallback onReschedule;

  @override
  Widget build(BuildContext context) {
    final who = switch (specialty) {
      'General' => 'GP',
      'Cardiology' => 'cardiologist',
      'Dermatology' => 'dermatologist',
      'Pediatrics' => 'paediatrician',
      _ => 'doctor',
    };
    final other = 'See another $who now';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: NavidColors.warnSoft,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StatusPill(
                  icon: Symbols.schedule_rounded,
                  label: 'Running about 10 minutes late',
                ),
                const SizedBox(height: 10),
                Text(
                  'New start time ${clockLabel(startsAt)}',
                  style: display(
                    20,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ).copyWith(letterSpacing: -0.5),
                ),
                const SizedBox(height: 4),
                Text(
                  '$doctorName’s last consult ran over. Stay here and we’ll '
                  'let you in the moment they’re free. You won’t pay more.',
                  style: jakarta(
                    13,
                    FontWeight.w500,
                    color: NavidColors.ink,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!folded) ...[
          const SizedBox(height: 12),
          InfoRows(
            rows: [
              InfoRow(
                icon: Symbols.person_search_rounded,
                title: other,
                subtitle: 'We’ll move your payment to a $who who is free',
                onTap: onOther,
              ),
              InfoRow(
                icon: Symbols.event_repeat_rounded,
                title: 'Reschedule for free',
                subtitle: 'Pick another time with $doctorName',
                onTap: onReschedule,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Shown when the phone has blocked the camera or microphone.
class _DevicesBlocked extends StatelessWidget {
  const _DevicesBlocked({
    required this.doctorName,
    required this.onSettings,
    required this.onChat,
    required this.onBack,
  });

  final String doctorName;
  final VoidCallback onSettings;
  final VoidCallback onChat;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    const steps = [
      'Open your phone’s Settings',
      'Tap Apps, then Navid, then Permissions',
      'Allow Camera and Microphone, then come back',
    ];
    return Scaffold(
      appBar: pageBar(
        context,
        title: 'Waiting room',
        leading: SquareIconButton(
          tooltip: 'Leave waiting room',
          icon: Symbols.arrow_back_rounded,
          onPressed: onBack,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          EmptyState(
            icon: Symbols.videocam_off_rounded,
            tone: EmptyTone.warn,
            title: 'Navid can’t use your camera or microphone',
            body:
                'Your phone has blocked access. Turn it back on so '
                '$doctorName can see and hear you.',
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Column(
              children: [
                for (final (i, step) in steps.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: NavidColors.mint,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: jakarta(
                              13,
                              FontWeight.w800,
                              color: NavidColors.forest,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            step,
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
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Your place in the queue is kept while you do this.',
            textAlign: TextAlign.center,
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          FilledButton(
            onPressed: onSettings,
            child: const Text('Open phone Settings'),
          ),
          TextButton(
            onPressed: onChat,
            child: const Text('Switch to a chat consult'),
          ),
        ],
      ),
    );
  }
}
