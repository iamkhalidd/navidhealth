import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../call/call_session.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// The consult call. In the demo, video and audio are simulated, the doctor
/// sends a greeting, and a weak-connection prompt shows after [weakAfter].
/// Live, it connects through [AppState.newCallSession], checks the consult
/// every [pollEvery] and the chat every [chatEvery].
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    this.greetingAfter = const Duration(seconds: 4),
    this.weakAfter = const Duration(seconds: 25),
    this.pollEvery = const Duration(seconds: 5),
    this.chatEvery = const Duration(seconds: 3),
  });

  final Duration greetingAfter;
  final Duration weakAfter;
  final Duration pollEvery;
  final Duration chatEvery;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class ChatMessage {
  const ChatMessage(this.text, {required this.fromDoctor});
  final String text;
  final bool fromDoctor;
}

class _CallScreenState extends State<CallScreen> {
  late final AppState _app = AppScope.read(context);

  /// Read once: the booking is cleared when the consult ends.
  late final Booking? _booking = _app.booking;
  late final bool _live = !_app.isDemo && _booking?.consultId != null;

  int _seconds = 0;
  bool _micOn = true;
  bool _camOn = true;
  bool _audioOnly = false;
  bool _weakShown = false;
  bool _weakDismissed = false;
  bool _replied = false;
  int _unread = 0;
  bool _chatOpen = false;
  final _demoMessages = ValueNotifier<List<ChatMessage>>([]);
  final _timers = <Timer>[];

  /// Demo: the signal is lost, then the call drops.
  _Drop _drop = _Drop.none;
  DateTime? _droppedAt;
  Timer? _dropTimer;

  // Live only.
  CallSession? _session;
  _LiveChat? _chat;
  String? _joinError;
  bool _askingRecording = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _timers.add(
      Timer.periodic(const Duration(seconds: 1), (_) {
        // The consult clock pauses while the call is down.
        setState(() {
          if (_drop == _Drop.none) _seconds++;
        });
      }),
    );
    if (_live) {
      _startLive();
      return;
    }
    _timers
      ..add(Timer(widget.greetingAfter, () => _doctorSays(_greeting)))
      ..add(
        Timer(widget.weakAfter, () {
          if (!_audioOnly) setState(() => _weakShown = true);
        }),
      );
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _dropTimer?.cancel();
    _demoMessages.dispose();
    _chat?.dispose();
    _session?.removeListener(_onSession);
    _session?.dispose();
    super.dispose();
  }

  Doctor get _doctor => _booking?.doctor ?? demoDoctors.first;
  ConsultMode get _mode => _booking?.mode ?? ConsultMode.video;
  ValueListenable<List<ChatMessage>> get _messages =>
      _chat?.messages ?? _demoMessages;
  String get _shortName => 'Dr. ${_doctor.name.split(' ').last}';

  String get _greeting =>
      'Hi ${_app.patientFirst}, I’m ${_doctor.name}. Tell me how you’ve '
      'been feeling.';

  // ---------- live ----------

  void _startLive() {
    _chat = _LiveChat(
      api: _app.api!,
      consultId: _booking!.consultId!,
      onNew: (n) {
        if (!_chatOpen && _mode != ConsultMode.chat) {
          setState(() => _unread += n);
        }
      },
      onError: _say,
      isOpen: () => _chatOpen || _mode == ConsultMode.chat,
    )..start(widget.chatEvery);
    if (_mode != ConsultMode.chat) {
      _session = _app.newCallSession()..addListener(_onSession);
      unawaited(_connect());
    }
    _timers.add(Timer.periodic(widget.pollEvery, (_) => _check()));
  }

  void _onSession() {
    if (!mounted) return;
    final s = _session!;
    setState(() {
      if (!s.weak) _weakDismissed = false;
      _weakShown = s.weak && !_audioOnly && !_weakDismissed;
    });
  }

  Future<void> _connect() async {
    setState(() => _joinError = null);
    try {
      final live = await _app.joinConsult();
      if (!mounted) return;
      final c = live.consult;
      if (c.isOver) return await _over(c);
      final started = c.startedAt;
      if (started != null) {
        _seconds = DateTime.now().difference(started).inSeconds.clamp(0, 86400);
      }
      final call = live.call;
      if (call == null) {
        setState(() => _joinError = '$_shortName hasn’t started the call.');
        return;
      }
      await _session?.connect(call, video: _mode == ConsultMode.video);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'ended') {
        await _check();
        return;
      }
      setState(() => _joinError = e.message);
    }
  }

  /// Checks the consult: has the doctor ended it or asked to record?
  Future<void> _check() async {
    if (_leaving) return;
    try {
      final c = await _app.refreshConsult();
      if (!mounted) return;
      if (c.isOver) return await _over(c);
      if (c.recordingAsked && !c.recordingDecided && !_askingRecording) {
        unawaited(_askRecording());
      }
    } on ApiException {
      // Try again on the next check.
    }
  }

  Future<void> _over(Consult c) async {
    if (_leaving) return;
    _leaving = true;
    await _session?.leave();
    if (!mounted) return;
    _app.consultEnded(c);
    context.go('/summary');
  }

  Future<void> _askRecording() async {
    _askingRecording = true;
    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text('$_shortName would like to record this consult'),
        content: const Text(
          'The recording is saved to your records for 30 days. You can say '
          'no and carry on as normal.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Don’t allow'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (allow == null || !mounted) return;
    try {
      await _app.decideRecording(allow: allow);
    } on ApiException catch (e) {
      _say(e.message);
    }
    _askingRecording = false;
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Live: the patient can step out; only the doctor ends the consult.
  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave the call?'),
        content: Text(
          'The consult stays open until $_shortName ends it. You can rejoin '
          'from Home.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NavidColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    _leaving = true;
    await _session?.leave();
    if (mounted) context.go('/home');
  }

  // ---------- demo ----------

  void _doctorSays(String text) {
    _demoMessages.value = [
      ..._demoMessages.value,
      ChatMessage(text, fromDoctor: true),
    ];
    if (!_chatOpen && _mode != ConsultMode.chat) setState(() => _unread++);
  }

  void _send(String text) {
    final chat = _chat;
    if (chat != null) {
      unawaited(chat.send(text));
      return;
    }
    _demoMessages.value = [
      ..._demoMessages.value,
      ChatMessage(text, fromDoctor: false),
    ];
    if (_replied) return;
    _replied = true;
    _timers.add(
      Timer(const Duration(milliseconds: 1500), () {
        _doctorSays('Thanks, noted. Let’s go through it together.');
      }),
    );
  }

  String get _clock {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _confirmEnd() async {
    if (_live) return _confirmLeave();
    final end = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End the consult?'),
        content: Text(
          'You can’t rejoin this call. ${_doctor.name} will send your '
          'summary and any prescriptions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NavidColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End consult'),
          ),
        ],
      ),
    );
    if (end != true || !mounted) return;
    _app.endConsult(
      doctor: _doctor,
      mode: _mode,
      when: _booking?.when ?? 'Today, 2:30 PM',
      duration: Duration(seconds: _seconds),
    );
    context.go('/summary');
  }

  Future<void> _openChat() async {
    setState(() {
      _chatOpen = true;
      _unread = 0;
    });
    unawaited(_chat?.markRead());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SafeArea(
            top: false,
            child: ChatThread(
              messages: _messages,
              doctor: _doctor,
              onSend: _send,
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() => _chatOpen = false);
  }

  /// Demo: the signal goes, the app tries to reconnect, then gives up.
  void _loseSignal() {
    _dropTimer?.cancel();
    setState(() {
      _drop = _Drop.reconnecting;
      _weakShown = false;
    });
    _dropTimer = Timer(const Duration(seconds: 4), () {
      setState(() {
        _drop = _Drop.dropped;
        _droppedAt = DateTime.now();
      });
    });
  }

  void _rejoin() {
    _dropTimer?.cancel();
    setState(() {
      _drop = _Drop.none;
      _droppedAt = null;
    });
  }

  void _switchToAudio() {
    _dropTimer?.cancel();
    if (_drop == _Drop.reconnecting) _drop = _Drop.none;
    setState(() {
      _audioOnly = true;
      _camOn = false;
      _weakShown = false;
    });
    unawaited(_session?.setCamera(false));
  }

  @override
  Widget build(BuildContext context) {
    final doctor = _doctor;
    final mode = _mode;
    final session = _session;
    // Back asks before ending, like the End button.
    Widget guard(Widget child) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmEnd();
      },
      child: child,
    );

    if (mode == ConsultMode.chat) {
      return guard(
        Scaffold(
          appBar: AppBar(
            backgroundColor: NavidColors.bg,
            surfaceTintColor: Colors.transparent,
            automaticallyImplyLeading: false,
            titleSpacing: 20,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doctor.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  'Chat consult · $_clock',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: NavidColors.danger,
                  ),
                  onPressed: _confirmEnd,
                  child: Text(_live ? 'Leave' : 'End'),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: ChatThread(
              messages: _messages,
              doctor: doctor,
              onSend: _send,
            ),
          ),
        ),
      );
    }

    if (_drop == _Drop.dropped) {
      final since = DateTime.now().difference(_droppedAt ?? DateTime.now());
      var left = const Duration(minutes: 2) - since;
      if (left.isNegative) left = Duration.zero;
      return guard(
        _Dropped(
          doctorName: _shortName,
          callBackIn:
              '${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}',
          onRejoin: _rejoin,
          onPhoneMe: () => showDemoNote(
            context,
            'We’ve asked $_shortName to call your phone.',
          ),
          onMessage: () async {
            await _openChat();
          },
        ),
      );
    }
    final reconnecting =
        _drop == _Drop.reconnecting || session?.state == CallState.reconnecting;
    final audio = mode == ConsultMode.audio || _audioOnly;
    final micOn = session?.micOn ?? _micOn;
    final camOn = session?.camOn ?? _camOn;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: guard(
        Scaffold(
          backgroundColor: const Color(0xFF08170F),
          body: Stack(
            children: [
              Positioned.fill(
                child: session == null
                    ? _RemoteView(doctor: doctor, audio: audio)
                    : _LiveRemote(
                        session: session,
                        doctor: doctor,
                        audio: audio,
                        joinError: _joinError,
                        onRetry: _connect,
                      ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 200,
                child: _Scrim(top: true),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 320,
                child: _Scrim(top: false),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doctor.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: display(
                                      18,
                                      FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const PulseDot(size: 8),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              '${audio ? 'Audio' : 'Video'} consult · $_clock',
                                              style: jakarta(
                                                12,
                                                FontWeight.w700,
                                                color: NavidColors.lime,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Symbols.lock_rounded,
                                            fill: 1,
                                            size: 14,
                                            color: Color(0xFFE4F7C8),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Encrypted',
                                            style: jakarta(
                                              12,
                                              FontWeight.w700,
                                              color: const Color(0xFFE4F7C8),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (!audio) ...[
                            const SizedBox(width: 12),
                            _SelfView(
                              camOn: camOn,
                              initials: _app.patientInitials,
                              video: session != null && camOn
                                  ? session.selfView()
                                  : null,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      Material(
                        color: const Color(0xFFFFE3E8),
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => context.push('/emergency'),
                          child: Container(
                            height: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Symbols.emergency_rounded,
                                  fill: 1,
                                  size: 18,
                                  color: Color(0xFFA3162F),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Feeling worse?',
                                  style: jakarta(
                                    13,
                                    FontWeight.w800,
                                    color: const Color(0xFFA3162F),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!_live && !_weakShown) ...[
                        const SizedBox(height: 4),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: NavidColors.limeSoft,
                          ),
                          onPressed: _loseSignal,
                          child: const Text('Demo: lose signal'),
                        ),
                      ],
                      if (_weakShown) ...[
                        const SizedBox(height: 12),
                        _WeakBanner(
                          onSwitch: _switchToAudio,
                          onDismiss: () => setState(() {
                            _weakShown = false;
                            _weakDismissed = true;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: _Controls(
                      micOn: micOn,
                      camOn: camOn,
                      showCamera: !audio,
                      unread: _unread,
                      endLabel: _live ? 'Leave call' : 'End call',
                      onMic: () => session != null
                          ? session.setMic(!session.micOn)
                          : setState(() => _micOn = !_micOn),
                      onCam: () => session != null
                          ? session.setCamera(!session.camOn)
                          : setState(() => _camOn = !_camOn),
                      onFlip: () => session != null
                          ? session.flipCamera()
                          : showDemoNote(
                              context,
                              'Switching cameras is not in the demo.',
                            ),
                      onChat: _openChat,
                      onEnd: _confirmEnd,
                    ),
                  ),
                ),
              ),
              if (reconnecting)
                Positioned.fill(
                  child: _Reconnecting(
                    doctor: doctor,
                    canSwitch: !audio,
                    onSwitch: _switchToAudio,
                    onEnd: _confirmEnd,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Scrim extends StatelessWidget {
  const _Scrim({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: top ? Alignment.topCenter : Alignment.bottomCenter,
          end: top ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [
            Color(top ? 0xBF08170F : 0xE608170F),
            const Color(0x0008170F),
          ],
        ),
      ),
    ),
  );
}

/// Live chat with the doctor, checked every few seconds.
class _LiveChat {
  _LiveChat({
    required this.api,
    required this.consultId,
    required this.onNew,
    required this.onError,
    required this.isOpen,
  });

  final NavidApi api;
  final String consultId;

  /// New messages from the doctor arrived.
  final ValueChanged<int> onNew;
  final ValueChanged<String> onError;

  /// The patient is looking at the chat, so new messages count as read.
  final bool Function() isOpen;

  final messages = ValueNotifier<List<ChatMessage>>([]);
  final _seen = <String>{};
  final _pending = <String, String>{}; // client id → text, until sent
  List<ChatMsg> _server = const [];
  String? _conversation;
  Timer? _timer;
  bool _busy = false;
  int _sent = 0;

  void start(Duration every) {
    unawaited(_tick());
    _timer = Timer.periodic(every, (_) => _tick());
  }

  Future<String> _id() async =>
      _conversation ??= (await api.consultConversation(consultId)).id;

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final list = await api.messages(await _id());
      var fresh = 0;
      for (final m in list) {
        if (_seen.add(m.id) && !m.mine) fresh++;
        _pending.remove(m.clientId);
      }
      _server = list;
      _publish();
      if (fresh > 0) {
        if (isOpen()) {
          unawaited(markRead());
        } else {
          onNew(fresh);
        }
      }
    } on ApiException {
      // Try again on the next tick.
    } finally {
      _busy = false;
    }
  }

  void _publish() {
    messages.value = [
      for (final m in _server.reversed)
        ChatMessage(m.body, fromDoctor: !m.mine),
      for (final t in _pending.values) ChatMessage(t, fromDoctor: false),
    ];
  }

  Future<void> send(String text) async {
    final clientId = 'p${DateTime.now().microsecondsSinceEpoch}-${_sent++}';
    _pending[clientId] = text;
    _publish();
    try {
      final m = await api.sendMessage(await _id(), text, clientId: clientId);
      _seen.add(m.id);
      _pending.remove(clientId);
      _server = [m, ..._server.where((s) => s.id != m.id)];
      _publish();
    } on ApiException catch (e) {
      _pending.remove(clientId);
      _publish();
      onError(e.message);
    }
  }

  Future<void> markRead() async {
    final id = _conversation;
    if (id == null) return;
    try {
      await api.markRead(id);
    } on ApiException {
      // Not worth bothering the patient about.
    }
  }

  void dispose() {
    _timer?.cancel();
    messages.dispose();
  }
}

/// The doctor's side of a live call: their video, or why it isn't showing.
class _LiveRemote extends StatelessWidget {
  const _LiveRemote({
    required this.session,
    required this.doctor,
    required this.audio,
    required this.joinError,
    required this.onRetry,
  });

  final CallSession session;
  final Doctor doctor;
  final bool audio;
  final String? joinError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = session;
    if (!audio && s.doctorVideo && s.state == CallState.connected) {
      return s.doctorView();
    }
    final short = 'Dr. ${doctor.name.split(' ').last}';
    final failed = joinError ?? (s.state == CallState.failed ? s.error : null);
    final note =
        failed ??
        switch (s.state) {
          CallState.connecting => 'Connecting…',
          CallState.reconnecting => 'Reconnecting…',
          CallState.ended => 'You’ve left the call',
          _ when !s.doctorHere => 'Waiting for $short to join',
          _ when audio => 'Audio only',
          _ => '$short’s camera is off',
        };
    return Container(
      color: NavidColors.forest,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DoctorAvatar(doctor: doctor, size: 120, online: s.doctorHere),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              note,
              textAlign: TextAlign.center,
              style: jakarta(14, FontWeight.w600, color: NavidColors.limeSoft),
            ),
          ),
          if (failed != null || s.state == CallState.ended) ...[
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: NavidColors.lime,
                foregroundColor: NavidColors.forest,
              ),
              onPressed: onRetry,
              child: Text(failed != null ? 'Try again' : 'Rejoin'),
            ),
          ],
        ],
      ),
    );
  }
}

class _RemoteView extends StatelessWidget {
  const _RemoteView({required this.doctor, required this.audio});
  final Doctor doctor;
  final bool audio;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.24),
          radius: 1.1,
          colors: [Color(0xFF24573C), NavidColors.forest, Color(0xFF08170F)],
          stops: [0, 0.48, 1],
        ),
      ),
      padding: const EdgeInsets.only(bottom: 60),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 150,
            height: 150,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFD6F5A3), Color(0xFF8ED04A)],
              ),
              boxShadow: [
                BoxShadow(
                  color: NavidColors.lime.withValues(alpha: 0.1),
                  spreadRadius: 14,
                ),
                BoxShadow(
                  color: NavidColors.lime.withValues(alpha: 0.05),
                  spreadRadius: 30,
                ),
              ],
            ),
            child: Text(
              doctor.initials,
              style: display(52, FontWeight.w800, color: NavidColors.night),
            ),
          ),
          const SizedBox(height: 34),
          Text(
            audio ? 'Audio only' : 'Doctor’s video (demo)',
            style: jakarta(13, FontWeight.w600, color: NavidColors.limeSoft),
          ),
        ],
      ),
    );
  }
}

class _SelfView extends StatelessWidget {
  const _SelfView({required this.camOn, required this.initials, this.video});
  final bool camOn;
  final String initials;

  /// Live: the real camera.
  final Widget? video;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: camOn ? 'Your camera' : 'Your camera is off',
      excludeSemantics: true,
      child: Container(
        width: 100,
        height: 136,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: NavidColors.lime.withValues(alpha: 0.7),
            width: 2,
          ),
          gradient: camOn
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2F6B1C), NavidColors.forest],
                )
              : null,
          color: camOn ? null : NavidColors.forest2,
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 28,
              offset: Offset(0, 14),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: video != null
            ? SizedBox.expand(child: video)
            : Stack(
                alignment: Alignment.center,
                children: [
                  if (!camOn)
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: NavidColors.mintStrong,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        initials,
                        style: jakarta(
                          16,
                          FontWeight.w700,
                          color: NavidColors.forest,
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 10,
                    child: Text(
                      camOn ? 'You' : 'Camera off',
                      style: jakarta(12, FontWeight.w700, color: Colors.white),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _WeakBanner extends StatelessWidget {
  const _WeakBanner({required this.onSwitch, required this.onDismiss});
  final VoidCallback onSwitch;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        decoration: BoxDecoration(
          color: NavidColors.warnSoft,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            const Icon(
              Symbols.network_check_rounded,
              color: NavidColors.warn,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Weak connection. Audio keeps the call going.',
                style: jakarta(13, FontWeight.w600, color: NavidColors.warn),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: NavidColors.warn),
              onPressed: onSwitch,
              child: const Text('Switch to audio'),
            ),
            IconButton(
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              onPressed: onDismiss,
              icon: const Icon(
                Symbols.close_rounded,
                size: 18,
                color: NavidColors.warn,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.micOn,
    required this.camOn,
    required this.showCamera,
    required this.unread,
    required this.endLabel,
    required this.onMic,
    required this.onCam,
    required this.onFlip,
    required this.onChat,
    required this.onEnd,
  });

  final bool micOn;
  final bool camOn;
  final bool showCamera;
  final int unread;
  final String endLabel;
  final VoidCallback onMic;
  final VoidCallback onCam;
  final VoidCallback onFlip;
  final VoidCallback onChat;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 84,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(42),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _CallButton(
            label: micOn ? 'Mute' : 'Unmute',
            icon: micOn ? Symbols.mic_rounded : Symbols.mic_off_rounded,
            off: !micOn,
            onTap: onMic,
          ),
          if (showCamera) ...[
            _CallButton(
              label: camOn ? 'Camera off' : 'Camera on',
              icon: camOn
                  ? Symbols.videocam_rounded
                  : Symbols.videocam_off_rounded,
              off: !camOn,
              onTap: onCam,
            ),
            _CallButton(
              label: 'Flip camera',
              icon: Symbols.cameraswitch_rounded,
              onTap: onFlip,
            ),
          ],
          _CallButton(
            label: 'Chat',
            icon: Symbols.chat_rounded,
            badge: unread,
            onTap: onChat,
          ),
          _CallButton(
            label: endLabel,
            icon: Symbols.call_end_rounded,
            end: true,
            onTap: onEnd,
          ),
        ],
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.off = false,
    this.end = false,
    this.badge = 0,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool off;
  final bool end;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final bg = end
        ? const Color(0xFFE5334F)
        : off
        ? Colors.white
        : Colors.white.withValues(alpha: 0.16);
    final fg = end
        ? Colors.white
        : off
        ? NavidColors.danger
        : Colors.white;
    final shape = end
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))
        : const CircleBorder();
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: badge > 0 ? '$label, $badge new' : label,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            boxShadow: end
                ? const [
                    BoxShadow(
                      color: Color(0x73E5334F),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: Material(
            color: bg,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: SizedBox(
                width: end ? 76 : 56,
                height: 56,
                child: Badge(
                  isLabelVisible: badge > 0,
                  label: Text('$badge'),
                  backgroundColor: NavidColors.lime,
                  textColor: NavidColors.forest,
                  alignment: const AlignmentDirectional(0.55, -0.6),
                  child: Center(child: Icon(icon, color: fg)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Messages with the doctor, used in-call and for chat consults.
class ChatThread extends StatefulWidget {
  const ChatThread({
    super.key,
    required this.messages,
    required this.doctor,
    required this.onSend,
  });

  final ValueListenable<List<ChatMessage>> messages;
  final Doctor doctor;
  final ValueChanged<String> onSend;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

class _ChatThreadState extends State<ChatThread> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    widget.onSend(text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ValueListenableBuilder<List<ChatMessage>>(
            valueListenable: widget.messages,
            builder: (context, messages, _) {
              if (messages.isEmpty) {
                return Center(
                  child: Text(
                    '${widget.doctor.name} will message you here.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                );
              }
              return ListView.separated(
                reverse: true,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                itemCount: messages.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) =>
                    _Bubble(message: messages[messages.length - 1 - i]),
              );
            },
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: NavidColors.line)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    hintText: 'Message your doctor',
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Send',
                onPressed: _submit,
                icon: const Icon(
                  Symbols.send_rounded,
                  color: NavidColors.green,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final mine = !message.fromDoctor;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: mine ? NavidColors.green : NavidColors.mint,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(mine ? 18 : 4),
              bottomRight: Radius.circular(mine ? 4 : 18),
            ),
          ),
          child: Text(
            message.text,
            style: jakarta(
              14,
              FontWeight.w500,
              color: mine ? Colors.white : NavidColors.ink,
              height: 1.4,
            ),
          ),
        ),
      ),
    );
  }
}

enum _Drop { none, reconnecting, dropped }

/// Covers the call while the connection is being won back.
class _Reconnecting extends StatelessWidget {
  const _Reconnecting({
    required this.doctor,
    required this.canSwitch,
    required this.onSwitch,
    required this.onEnd,
  });

  final Doctor doctor;
  final bool canSwitch;
  final VoidCallback onSwitch;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) => Container(
    color: NavidColors.forest,
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          children: [
            const Align(
              child: StatusPill(
                icon:
                    Symbols.signal_cellular_connected_no_internet_0_bar_rounded,
                label: 'Weak signal',
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: NavidColors.lime, width: 3),
              ),
              child: DoctorAvatar(doctor: doctor, size: 112, online: false),
            ),
            const SizedBox(height: 20),
            Semantics(
              liveRegion: true,
              header: true,
              child: Text(
                'Reconnecting…',
                style: display(
                  24,
                  FontWeight.w800,
                  color: Colors.white,
                ).copyWith(letterSpacing: -0.7),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your consult time is paused. This usually takes a few seconds.',
              textAlign: TextAlign.center,
              style: jakarta(
                14,
                FontWeight.w500,
                color: NavidColors.limeSoft,
                height: 1.5,
              ),
            ),
            const Spacer(),
            if (canSwitch) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: NavidColors.lime,
                    foregroundColor: NavidColors.forest,
                  ),
                  onPressed: onSwitch,
                  icon: const Icon(Symbols.call_rounded),
                  label: const Text('Switch to audio now'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Audio needs far less signal',
                style: jakarta(
                  12,
                  FontWeight.w500,
                  color: NavidColors.limeSoft,
                ),
              ),
              const SizedBox(height: 20),
            ],
            _CallButton(
              label: 'End call',
              icon: Symbols.call_end_rounded,
              end: true,
              onTap: onEnd,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Shown after the call dropped and reconnecting gave up.
class _Dropped extends StatelessWidget {
  const _Dropped({
    required this.doctorName,
    required this.callBackIn,
    required this.onRejoin,
    required this.onPhoneMe,
    required this.onMessage,
  });

  final String doctorName;
  final String callBackIn;
  final VoidCallback onRejoin;
  final VoidCallback onPhoneMe;
  final VoidCallback onMessage;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: NavidColors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
          children: [
            EmptyState(
              icon: Symbols.call_end_rounded,
              tone: EmptyTone.warn,
              title: 'The call ended unexpectedly',
              body:
                  'Your connection dropped. The consult is still open and '
                  'nothing you shared was lost.',
              children: [
                StatusPill(
                  icon: Symbols.phone_callback_rounded,
                  label: '$doctorName calling back · $callBackIn',
                  tone: EmptyTone.calm,
                ),
              ],
            ),
            const SizedBox(height: 24),
            InfoRows(
              rows: [
                InfoRow(
                  icon: Symbols.phone_in_talk_rounded,
                  title: 'Ask the doctor to phone me',
                  subtitle: 'A normal call to your number, no data needed',
                  onTap: onPhoneMe,
                ),
                InfoRow(
                  icon: Symbols.chat_rounded,
                  title: 'Message $doctorName',
                  subtitle: 'Carry on by chat if the signal stays weak',
                  onTap: onMessage,
                ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomBar(
        children: [
          FilledButton.icon(
            onPressed: onRejoin,
            icon: const Icon(Symbols.videocam_rounded),
            label: const Text('Rejoin the call'),
          ),
        ],
      ),
    ),
  );
}
