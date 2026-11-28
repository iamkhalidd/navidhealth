import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../call/call_session.dart';
import '../../data/demo_data.dart';

/// Recording consent: the doctor asks, the patient decides on their screen.
enum RecordState { idle, asked, on, off, declined }

/// Live only: where the call is.
enum LivePhase { admitting, waiting, inCall, failed }

/// Doctor side of a live consult: the patient on top, tools below.
class ConsultCallScreen extends StatefulWidget {
  const ConsultCallScreen({super.key, required this.consultId, this.demo});
  final String consultId;

  /// Demo states: 'nojoin' or 'offline'.
  final String? demo;

  /// How often to try letting the patient in while they haven't joined.
  static Duration retryEvery = const Duration(seconds: 5);

  @override
  State<ConsultCallScreen> createState() => _ConsultCallScreenState();
}

class _ConsultCallScreenState extends State<ConsultCallScreen> {
  Timer? _clock;

  /// Seconds spent waiting for the patient to join.
  int _waitSeconds = 0;

  /// Demo: the connection is lost mid-consult.
  late bool _demoOffline = widget.demo == 'offline';
  late final bool _demoNoJoin = widget.demo == 'nojoin';
  int _reconnectTries = 2;
  DateTime? _savedAt;

  Timer? _consent;
  int _seconds = 0;
  bool _micOn = true;
  bool _cameraOn = true;
  RecordState _rec = RecordState.idle;
  int _tab = 0;

  /// The notes sheet starts small so the video gets the screen; swipe it
  /// up to take notes.
  bool _sheetOpen = false;
  late final TextEditingController _subjective;
  late final TextEditingController _plan;
  bool _ending = false;

  // Live only.
  late final bool _live;
  LivePhase _phase = LivePhase.admitting;
  String? _liveError;
  Timer? _retry;
  CallSession? _session;
  n.Conversation? _conv;
  List<n.ChatMsg> _msgs = const [];
  Timer? _chatPoll;
  final _draft = TextEditingController();

  Consult? get _consult {
    final all = AppScope.read(context).consults;
    return all.where((c) => c.id == widget.consultId).firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    _subjective = TextEditingController();
    _plan = TextEditingController();
    final app = AppScope.read(context);
    _live = !app.isDemo;
    // Demo: the patient is already 9 minutes 45 late.
    if (_demoNoJoin) _waitSeconds = 9 * 60 + 45;
    if (_demoOffline) _savedAt = DateTime.now();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        if ((!_live && !_demoNoJoin) || _phase == LivePhase.inCall) _seconds++;
        if (_offline && _seconds % 6 == 0) _reconnectTries++;
        if (_demoNoJoin || (_live && _phase == LivePhase.waiting)) {
          _waitSeconds++;
        }
      });
    });
    if (_live) {
      Future.microtask(_admit);
      final p = _consult?.patient.id;
      if (p != null && !app.chartLoaded(p)) {
        Future.microtask(() => app.loadChart(p));
      }
    }
  }

  bool _loadedNotes = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedNotes) return;
    _loadedNotes = true;
    final saved = AppScope.read(context).notesFor(widget.consultId);
    _subjective.text = saved.subjective;
    _plan.text = saved.plan;
    _subjective.addListener(_save);
    _plan.addListener(_save);
  }

  void _save() => AppScope.read(context).saveNotes(
    widget.consultId,
    ConsultNotes(subjective: _subjective.text, plan: _plan.text),
  );

  @override
  void dispose() {
    _clock?.cancel();
    _consent?.cancel();
    _retry?.cancel();
    _chatPoll?.cancel();
    _session?.removeListener(_onSession);
    _session?.dispose();
    _subjective.dispose();
    _plan.dispose();
    _draft.dispose();
    super.dispose();
  }

  // ---------- live ----------

  void _onSession() {
    if (mounted) setState(() {});
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Lets the patient in. Until they're in the waiting room, tries again.
  Future<void> _admit() async {
    final app = AppScope.read(context);
    final mode = _consult?.mode;
    try {
      final call = await app.admit(widget.consultId);
      if (!mounted) return;
      _retry?.cancel();
      setState(() {
        _phase = LivePhase.inCall;
        _liveError = null;
      });
      if (call != null) {
        final s = _session ??= app.newCallSession()..addListener(_onSession);
        await s.connect(call, video: mode == ConsultMode.video);
      } else if (mode == ConsultMode.chat) {
        await _openChat();
      }
    } on n.ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'patient_not_waiting' || e.isNetwork) {
        setState(() {
          _phase = LivePhase.waiting;
        });
        _retry?.cancel();
        _retry = Timer(ConsultCallScreen.retryEvery, _admit);
      } else {
        setState(() {
          _phase = LivePhase.failed;
          _liveError = e.message;
        });
      }
    }
  }

  Future<void> _openChat() async {
    final api = AppScope.read(context).api!;
    try {
      _conv = await api.consultConversation(widget.consultId);
      await _loadMessages();
      _chatPoll?.cancel();
      _chatPoll = Timer.periodic(
        const Duration(seconds: 4),
        (_) => _loadMessages(),
      );
    } on n.ApiException catch (e) {
      if (mounted) _say(e.message);
    }
  }

  Future<void> _loadMessages() async {
    final conv = _conv;
    if (conv == null) return;
    try {
      final m = await AppScope.read(context).api!.messages(conv.id);
      if (mounted) setState(() => _msgs = m);
    } on n.ApiException {
      // Kept as is; the next check tries again.
    }
  }

  Future<void> _send() async {
    final conv = _conv;
    final text = _draft.text.trim();
    if (conv == null || text.isEmpty) return;
    _draft.clear();
    try {
      final m = await AppScope.read(context).api!.sendMessage(
        conv.id,
        text,
        clientId: 'd${DateTime.now().microsecondsSinceEpoch}',
      );
      if (mounted) {
        setState(() => _msgs = [m, ..._msgs.where((x) => x.id != m.id)]);
      }
    } on n.ApiException catch (e) {
      if (!mounted) return;
      _draft.text = text;
      _say("Didn't send. ${e.message}");
    }
  }

  /// Asks the server, then checks until the patient answers.
  Future<void> _askRecording() async {
    final app = AppScope.read(context);
    setState(() => _rec = RecordState.asked);
    try {
      _applyRecording(await app.askRecording(widget.consultId));
    } on n.ApiException catch (e) {
      if (!mounted) return;
      setState(() => _rec = RecordState.idle);
      _say(e.message);
    }
  }

  void _applyRecording(n.Consult c) {
    if (!mounted || _rec != RecordState.asked) return;
    if (c.recordingDecided) {
      _consent?.cancel();
      _consent = null;
      setState(
        () => _rec = c.recordingAllowed ? RecordState.on : RecordState.declined,
      );
      return;
    }
    _consent ??= Timer.periodic(const Duration(seconds: 3), (_) async {
      try {
        _applyRecording(
          await AppScope.read(context).fetchConsult(widget.consultId),
        );
      } on n.ApiException {
        // Try again on the next tick.
      }
    });
  }

  bool get _mic => _live ? (_session?.micOn ?? true) : _micOn;
  bool get _camera => _live ? (_session?.camOn ?? false) : _cameraOn;

  void _toggleMic() {
    final s = _session;
    if (!_live) return setState(() => _micOn = !_micOn);
    if (s != null) unawaited(s.setMic(!s.micOn));
  }

  void _toggleCamera() {
    final s = _session;
    if (!_live) return setState(() => _cameraOn = !_cameraOn);
    if (s != null) unawaited(s.setCamera(!s.camOn));
  }

  // ---------- both ----------

  void _tapRecord() {
    switch (_rec) {
      case RecordState.idle:
      case RecordState.off:
      case RecordState.declined:
        if (_live) {
          unawaited(_askRecording());
          return;
        }
        setState(() => _rec = RecordState.asked);
        // Demo: the patient allows it after a moment.
        _consent?.cancel();
        _consent = Timer(const Duration(seconds: 2), () {
          if (mounted) setState(() => _rec = RecordState.on);
        });
      case RecordState.asked:
        _consent?.cancel();
        _consent = null;
        setState(() => _rec = RecordState.idle);
      case RecordState.on:
        setState(() => _rec = RecordState.off);
    }
  }

  void _leave() {
    _ending = true;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/d/today');
    }
  }

  Future<void> _confirmEnd() async {
    final c = _consult!;
    // Nobody to end the call with yet: just leave.
    if (_live && _phase != LivePhase.inCall) return _leave();
    final end = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('End consult with ${c.patient.firstName}?'),
        content: const Text(
          'The call ends for both of you. Next you check and sign the note.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep talking'),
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
    final app = AppScope.read(context);
    _save();
    if (!_live) {
      _ending = true;
      _clock?.cancel();
      // Navigate first: the router refreshes when the state changes.
      context.pushReplacement('/d/consult/${c.id}/note');
      app.endConsult(c.id);
      return;
    }
    try {
      final done = await app.endCall(c.id);
      if (!mounted) return;
      _ending = true;
      _clock?.cancel();
      _retry?.cancel();
      _chatPoll?.cancel();
      unawaited(_session?.leave());
      context.pushReplacement('/d/consult/${c.id}/note');
      app.applyConsult(done);
    } on n.ApiException catch (e) {
      if (mounted) _say("Couldn't end the call. ${e.message}");
    }
  }

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String get _time {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// What the stage says when there's no video to show.
  String? get _liveStatus {
    if (!_live) return null;
    final first = _consult?.patient.firstName ?? 'the patient';
    return switch (_phase) {
      LivePhase.admitting => 'Connecting…',
      LivePhase.waiting => 'Waiting for $first to join',
      LivePhase.failed => _liveError ?? "Couldn't start the call.",
      LivePhase.inCall => switch (_session?.state) {
        CallState.failed => _session?.error ?? "Couldn't connect the call.",
        CallState.reconnecting => 'Reconnecting…',
        CallState.connecting => 'Connecting…',
        CallState.ended => 'The call has ended.',
        _ when _session != null && !_session!.otherHere =>
          'Waiting for $first to connect',
        _ => null,
      },
    };
  }

  /// The call is down: live, the session is reconnecting; demo, on request.
  bool get _offline =>
      _demoOffline || _session?.state == CallState.reconnecting;

  Future<void> _markNoShow(Consult c) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await AppScope.read(context).markNoShow(c.id);
      if (!mounted) return;
      _leave();
    } on n.ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _consult;
    if (c == null) return const _NotFound();
    final app = AppScope.of(context);
    final p = app.findPatient(c.patient.id) ?? c.patient;
    final session = _session;
    final weak = session?.weak ?? false;

    if (_demoNoJoin || (_live && _phase == LivePhase.waiting)) {
      final waited = Duration(seconds: _waitSeconds);
      return PopScope(
        canPop: true,
        child: _NotJoined(
          consult: c,
          waited: waited,
          onCall: () => showDemoNote(
            context,
            _live
                ? "Calling from the app isn't available yet."
                : 'Calling is not in the demo.',
          ),
          onRemind: () =>
              showDemoNote(context, 'Reminder sent to ${c.patient.firstName}'),
          onNoShow: () => _markNoShow(c),
          onLeave: _leave,
        ),
      );
    }
    final offline = _offline;
    if (offline) _savedAt ??= DateTime.now();

    return PopScope(
      canPop: _ending,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmEnd();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: NavidColors.forest,
          body: LayoutBuilder(
            builder: (context, box) => Column(
              children: [
                if (offline)
                  _OfflineStrip(
                    onPhone: () => showDemoNote(
                      context,
                      _live
                          ? "Calling from the app isn't available yet."
                          : 'Calling is not in the demo.',
                    ),
                    onEscalate: () =>
                        context.push('/d/consult/${c.id}/escalate'),
                    onBack: _demoOffline
                        ? () => setState(() => _demoOffline = false)
                        : null,
                  ),
                Expanded(
                  child: _Stage(
                    consult: c,
                    patient: p,
                    time: _time,
                    connection: weak ? 'weak connection' : 'good connection',
                    cameraOn: _camera,
                    rec: _rec,
                    onRecord: _live && _phase != LivePhase.inCall
                        ? null
                        : _tapRecord,
                    status: offline
                        ? 'Reconnecting call… attempt $_reconnectTries'
                        : _liveStatus,
                    remote: session != null && session.otherVideo
                        ? session.otherView()
                        : null,
                    self: session != null && session.camOn
                        ? session.selfView()
                        : null,
                    chat: _live && c.mode == ConsultMode.chat
                        ? _ChatPanel(
                            messages: _msgs,
                            draft: _draft,
                            canSend: _conv != null && (_conv?.canSend ?? false),
                            onSend: _send,
                          )
                        : null,
                    controls: _Controls(
                      mode: c.mode,
                      micOn: _mic,
                      cameraOn: _camera,
                      onMic: _toggleMic,
                      onCamera: _toggleCamera,
                      onShare: () => showDemoNote(
                        context,
                        _live
                            ? "Sharing files in a call isn't available yet."
                            : 'Sharing files in a call is not in the demo yet.',
                      ),
                      onEnd: _confirmEnd,
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _ToolSheet(
                    consultId: widget.consultId,
                    patient: p,
                    tab: _tab,
                    onTab: (i) => setState(() => _tab = i),
                    subjective: _subjective,
                    plan: _plan,
                    open: _sheetOpen,
                    savedLocally: offline && _savedAt != null
                        ? 'Saved on this phone ${_hm(_savedAt!)} · '
                              'syncs when you’re back online'
                        : null,
                    bodyHeight: (box.maxHeight * 0.58 - 190).clamp(120, 560),
                    onOpen: (v) => setState(() => _sheetOpen = v),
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

class _Stage extends StatelessWidget {
  const _Stage({
    required this.consult,
    required this.patient,
    required this.time,
    required this.connection,
    required this.cameraOn,
    required this.rec,
    required this.onRecord,
    required this.controls,
    this.status,
    this.remote,
    this.self,
    this.chat,
  });

  final Consult consult;
  final Patient patient;
  final String time;
  final String connection;
  final bool cameraOn;
  final RecordState rec;
  final VoidCallback? onRecord;
  final Widget controls;

  /// Live: what's happening when there's nothing to show yet.
  final String? status;

  /// Live: the patient's video and your own camera.
  final Widget? remote;
  final Widget? self;

  /// Live chat consults: the conversation.
  final Widget? chat;

  @override
  Widget build(BuildContext context) {
    final p = patient;
    final video = consult.mode == ConsultMode.video;
    final placeholder =
        status ??
        switch (consult.mode) {
          ConsultMode.video => "Patient's live video",
          ConsultMode.audio => 'Audio call',
          ConsultMode.chat => 'Chat consult · messages show here',
        };
    final remote = this.remote;
    final chat = this.chat;
    return Container(
      color: const Color(0xFF08170F),
      child: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            if (remote != null && status == null)
              Positioned.fill(
                child: Semantics(
                  label: "${p.firstName}'s video",
                  child: remote,
                ),
              )
            else if (chat != null && status == null)
              Positioned(
                // Clears the name card above and the controls below.
                top: 128,
                left: 16,
                right: 16,
                bottom: 84,
                child: chat,
              )
            else
              Positioned.fill(
                child: Semantics(
                  label: placeholder,
                  liveRegion: status != null,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      // With the notes sheet open the stage is short, so the
                      // avatar shrinks to stay clear of the cards and controls.
                      final short = box.maxHeight < 440;
                      final size = short ? 64.0 : 112.0;
                      // Scrolls instead of overflowing on small phones and
                      // big text; it is centred whenever it fits.
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Clears the name card and record button above.
                              SizedBox(height: short ? 150 : 120),
                              ExcludeSemantics(
                                child: Container(
                                  width: size,
                                  height: size,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: NavidColors.mintStrong,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    p.initials,
                                    style:
                                        display(
                                          short ? 22 : 36,
                                          FontWeight.w800,
                                          color: NavidColors.forest,
                                        ).copyWith(
                                          letterSpacing: short ? -0.6 : -1.1,
                                        ),
                                  ),
                                ),
                              ),
                              SizedBox(height: short ? 6 : 10),
                              ExcludeSemantics(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  child: Text(
                                    placeholder,
                                    textAlign: TextAlign.center,
                                    style: jakarta(
                                      13,
                                      FontWeight.w600,
                                      color: NavidColors.limeSoft,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(height: short ? 76 : 72),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _NameCard(
                          patient: p,
                          time: time,
                          connection: connection,
                        ),
                        const SizedBox(height: 8),
                        _RecordButton(
                          state: rec,
                          firstName: p.firstName,
                          onTap: onRecord,
                        ),
                      ],
                    ),
                  ),
                  if (video) ...[
                    const SizedBox(width: 12),
                    _SelfView(cameraOn: cameraOn, child: self),
                  ],
                ],
              ),
            ),
            Positioned(left: 0, right: 0, bottom: 16, child: controls),
          ],
        ),
      ),
    );
  }
}

class _ChatPanel extends StatelessWidget {
  const _ChatPanel({
    required this.messages,
    required this.draft,
    required this.canSend,
    required this.onSend,
  });

  /// Newest first.
  final List<n.ChatMsg> messages;
  final TextEditingController draft;
  final bool canSend;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Text(
                    'No messages yet.',
                    style: jakarta(
                      13,
                      FontWeight.w600,
                      color: NavidColors.limeSoft,
                    ),
                  ),
                )
              : ListView.builder(
                  reverse: true,
                  padding: EdgeInsets.zero,
                  itemCount: messages.length,
                  itemBuilder: (context, i) {
                    final m = messages[i];
                    return Align(
                      alignment: m.mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        constraints: const BoxConstraints(maxWidth: 280),
                        decoration: BoxDecoration(
                          color: m.mine ? NavidColors.limeSoft : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          m.body,
                          style: jakarta(
                            14,
                            FontWeight.w500,
                            color: NavidColors.ink,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: draft,
                enabled: canSend,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => onSend(),
                decoration: const InputDecoration(
                  hintText: 'Message',
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Send',
              onPressed: canSend ? onSend : null,
              icon: const Icon(Symbols.send_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

class _NameCard extends StatelessWidget {
  const _NameCard({
    required this.patient,
    required this.time,
    required this.connection,
  });
  final Patient patient;
  final String time;
  final String connection;

  @override
  Widget build(BuildContext context) {
    final p = patient;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _glass80,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            p.nameAge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: jakarta(15, FontWeight.w700, color: Colors.white),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: NavidColors.lime,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '$time · $connection',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(12, FontWeight.w600, color: NavidColors.lime),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({
    required this.state,
    required this.firstName,
    required this.onTap,
  });

  final RecordState state;
  final String firstName;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, label, hint, bg, iconColor) = switch (state) {
      RecordState.idle => (
        Symbols.radio_button_checked_rounded,
        'Ask to record',
        '$firstName decides on their screen. Kept 30 days.',
        _glass85,
        const Color(0xFFFF8FA6),
      ),
      RecordState.asked => (
        Symbols.hourglass_top_rounded,
        'Waiting for $firstName · Cancel',
        'Recording starts only if $firstName allows it.',
        _glass85,
        NavidColors.limeSoft,
      ),
      RecordState.on => (
        Symbols.fiber_manual_record_rounded,
        'Recording · Stop',
        '$firstName allowed it and can stop it too.',
        NavidColors.danger,
        Colors.white,
      ),
      RecordState.off => (
        Symbols.radio_button_unchecked_rounded,
        'Not recording · Ask again',
        'Stopped. What was recorded is kept 30 days.',
        _glass85,
        NavidColors.limeSoft,
      ),
      RecordState.declined => (
        Symbols.block_rounded,
        'Declined · Ask again',
        "$firstName said no. This call isn't recorded.",
        _glass85,
        NavidColors.limeSoft,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 36),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16, color: iconColor),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(
                            13,
                            FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              hint,
              style: jakarta(
                11,
                FontWeight.w600,
                color: NavidColors.limeSoft,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelfView extends StatelessWidget {
  const _SelfView({required this.cameraOn, this.child});
  final bool cameraOn;

  /// Live: your camera.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: cameraOn ? 'Your camera preview' : 'Your camera is off',
      child: Container(
        width: 84,
        height: 112,
        alignment: Alignment.bottomCenter,
        padding: child == null ? const EdgeInsets.only(bottom: 8) : null,
        clipBehavior: child == null ? Clip.none : Clip.antiAlias,
        decoration: BoxDecoration(
          color: cameraOn ? NavidColors.forest : NavidColors.forest2,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: NavidColors.lime, width: 2),
        ),
        child: ExcludeSemantics(
          child:
              child ??
              Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!cameraOn)
                    const Icon(
                      Symbols.videocam_off_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  Text(
                    'You',
                    style: jakarta(11, FontWeight.w700, color: Colors.white),
                  ),
                ],
              ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.mode,
    required this.micOn,
    required this.cameraOn,
    required this.onMic,
    required this.onCamera,
    required this.onShare,
    required this.onEnd,
  });

  final ConsultMode mode;
  final bool micOn;
  final bool cameraOn;
  final VoidCallback onMic;
  final VoidCallback onCamera;
  final VoidCallback onShare;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (mode != ConsultMode.chat) ...[
          _RoundButton(
            tooltip: micOn ? 'Mute microphone' : 'Unmute microphone',
            icon: micOn ? Symbols.mic_rounded : Symbols.mic_off_rounded,
            off: !micOn,
            onTap: onMic,
          ),
          const SizedBox(width: 14),
        ],
        if (mode == ConsultMode.video) ...[
          _RoundButton(
            tooltip: cameraOn ? 'Turn camera off' : 'Turn camera on',
            icon: cameraOn
                ? Symbols.videocam_rounded
                : Symbols.videocam_off_rounded,
            off: !cameraOn,
            onTap: onCamera,
          ),
          const SizedBox(width: 14),
        ],
        _RoundButton(
          tooltip: 'Share screen or file',
          icon: Symbols.screen_share_rounded,
          onTap: onShare,
        ),
        const SizedBox(width: 14),
        Tooltip(
          message: 'End consult',
          child: Material(
            color: NavidColors.dangerBright,
            borderRadius: BorderRadius.circular(26),
            child: InkWell(
              borderRadius: BorderRadius.circular(26),
              onTap: onEnd,
              child: const SizedBox(
                width: 68,
                height: 52,
                child: Icon(
                  Symbols.call_end_rounded,
                  size: 24,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.off = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool off;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: off ? Colors.white : _glass85,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Icon(
              icon,
              size: 22,
              color: off ? NavidColors.forest : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolSheet extends StatelessWidget {
  const _ToolSheet({
    this.savedLocally,
    required this.consultId,
    required this.patient,
    required this.tab,
    required this.onTab,
    required this.subjective,
    required this.plan,
    required this.open,
    required this.bodyHeight,
    required this.onOpen,
  });

  final String consultId;
  final Patient patient;
  final int tab;
  final ValueChanged<int> onTab;
  final TextEditingController subjective;
  final TextEditingController plan;
  final bool open;

  /// Offline: where the notes are kept until the connection is back.
  final String? savedLocally;
  final double bodyHeight;
  final ValueChanged<bool> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v < -150) onOpen(true);
                  if (v > 150) onOpen(false);
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      button: true,
                      label: open ? 'Hide notes' : 'Show notes',
                      excludeSemantics: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onOpen(!open),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            children: [
                              Container(
                                width: 40,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: NavidColors.lineStrong,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              if (!open) ...[
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Symbols.edit_note_rounded,
                                      size: 18,
                                      color: NavidColors.forest,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        savedLocally ??
                                            (subjective.text.isEmpty &&
                                                    plan.text.isEmpty
                                                ? 'Swipe up for notes, history and files'
                                                : 'Notes saved, swipe up to edit'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: jakarta(
                                          13,
                                          FontWeight.w600,
                                          color: NavidColors.forest,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Symbols.keyboard_arrow_up_rounded,
                                      size: 20,
                                      color: NavidColors.muted,
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (open) ...[
                      const SizedBox(height: 8),
                      _Tabs(tab: tab, onTab: onTab),
                    ],
                  ],
                ),
              ),
              if (open) ...[
                const SizedBox(height: 14),
                SizedBox(
                  height: bodyHeight,
                  child: switch (tab) {
                    0 => _NotesTab(subjective: subjective, plan: plan),
                    1 => _HistoryTab(patient: patient),
                    _ => _FilesTab(patient: patient),
                  },
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      label: 'Escalate',
                      icon: Symbols.local_hospital_rounded,
                      bg: NavidColors.dangerSoft,
                      fg: NavidColors.danger,
                      onTap: () =>
                          context.push('/d/consult/$consultId/escalate'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionButton(
                      label: 'Order labs',
                      bg: NavidColors.mint,
                      fg: NavidColors.green,
                      onTap: () => context.push('/d/consult/$consultId/labs'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionButton(
                      label: 'Prescribe',
                      bg: NavidColors.forest,
                      fg: Colors.white,
                      onTap: () => context.push('/d/consult/$consultId/rx'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    this.icon,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(NavidRadius.button),
      child: InkWell(
        borderRadius: BorderRadius.circular(NavidRadius.button),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon case final icon?) ...[
                      Icon(icon, size: 20, color: fg),
                      const SizedBox(width: 6),
                    ],
                    Text(label, style: jakarta(14, FontWeight.w700, color: fg)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotesTab extends StatelessWidget {
  const _NotesTab({required this.subjective, required this.plan});
  final TextEditingController subjective;
  final TextEditingController plan;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        TextField(
          controller: subjective,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          style: jakarta(14, FontWeight.w500, color: NavidColors.ink),
          decoration: _field(
            'What the patient says',
            'Symptoms, how long, what makes it better or worse',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: plan,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          style: jakarta(14, FontWeight.w500, color: NavidColors.ink),
          decoration: _field(
            'Assessment and plan',
            'What you think it is and what happens next',
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Saved as you type. You check and sign the full note after the call.',
          style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
        ),
      ],
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final chart = AppScope.of(context).chartOf(patient.id);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (patient.allergies.isEmpty)
          const _Line('No known allergies')
        else
          for (final a in patient.allergies) _Line('Allergy: $a', danger: true),
        for (final c in patient.conditions) _Line(c),
        for (final m in chart.medicines) _Line('${m.name} · ${m.how}'),
        for (final v in chart.visits) _Line('${v.date} · ${v.summary}'),
        if (chart.visitCount case final n? when n > 0)
          _Line(
            n == 1
                ? '1 earlier consult on Navid'
                : '$n earlier consults on Navid',
          ),
        if (patient.conditions.isEmpty &&
            chart.medicines.isEmpty &&
            chart.visits.isEmpty &&
            (chart.visitCount ?? 0) == 0)
          const _Line('No other history on Navid yet.'),
      ],
    );
  }
}

class _FilesTab extends StatelessWidget {
  const _FilesTab({required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final files = sharedFiles[patient.id] ?? const <SharedFile>[];
    if (files.isEmpty) {
      return const _Line('No files shared yet.');
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        for (final f in files)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: NavidColors.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(
                  Symbols.description_rounded,
                  color: NavidColors.forest,
                ),
                title: Text(
                  f.name,
                  style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
                ),
                trailing: Text(
                  f.when,
                  style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
                ),
                onTap: () => showDemoNote(
                  context,
                  'Opening files is not in the demo yet.',
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text, {this.danger = false});
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: danger ? NavidColors.dangerSoft : NavidColors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: jakarta(
          14,
          danger ? FontWeight.w700 : FontWeight.w500,
          color: danger ? NavidColors.danger : NavidColors.ink,
        ),
      ),
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: NavidColors.surfaceAlt),
      body: Center(
        child: Text(
          "We couldn't find that consult.",
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }
}

const _glass80 = Color(0xCC16301F);
const _glass85 = Color(0xD916301F);

InputDecoration _field(String label, String hint) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    alignLabelWithHint: true,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: jakarta(13, FontWeight.w700, color: NavidColors.muted),
    floatingLabelStyle: jakarta(13, FontWeight.w700, color: NavidColors.muted),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: b(NavidColors.faint),
    enabledBorder: b(NavidColors.faint),
    focusedBorder: b(NavidColors.forest, 1.5),
  );
}

/// Notes · History · Files, as a mint segmented control.
class _Tabs extends StatelessWidget {
  const _Tabs({required this.tab, required this.onTab});
  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Consult tools',
      container: true,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: NavidColors.mint,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            for (final (i, label) in const [
              'Notes',
              'History',
              'Files',
            ].indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  selected: tab == i,
                  button: true,
                  child: Material(
                    color: tab == i ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    elevation: 0,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onTab(i),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: tab == i
                            ? BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x260C2016),
                                    blurRadius: 3,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                                color: Colors.white,
                              )
                            : null,
                        child: Text(
                          label,
                          style: jakarta(
                            14,
                            FontWeight.w700,
                            color: tab == i
                                ? NavidColors.forest
                                : NavidColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The patient hasn't come into the call. After 10 minutes the doctor may
/// mark a no-show.
class _NotJoined extends StatelessWidget {
  const _NotJoined({
    required this.consult,
    required this.waited,
    required this.onCall,
    required this.onRemind,
    required this.onNoShow,
    required this.onLeave,
  });

  final Consult consult;
  final Duration waited;
  final VoidCallback onCall;
  final VoidCallback onRemind;
  final VoidCallback onNoShow;
  final VoidCallback onLeave;

  static const _noShowAfter = Duration(minutes: 10);

  @override
  Widget build(BuildContext context) {
    final first = consult.patient.firstName;
    final m = waited.inMinutes;
    final s = (waited.inSeconds % 60).toString().padLeft(2, '0');
    final canNoShow = waited >= _noShowAfter;
    final left = _noShowAfter - waited;
    final leftLabel =
        '${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: NavidColors.bg,
        appBar: AppBar(
          backgroundColor: NavidColors.bg,
          leading: IconButton(
            tooltip: 'Leave',
            icon: const Icon(Symbols.arrow_back_rounded),
            onPressed: onLeave,
          ),
          title: Text('Waiting for $first to join'),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            EmptyState(
              icon: Symbols.person_off_rounded,
              tone: EmptyTone.warn,
              title: '$first hasn’t joined yet',
              body:
                  'We sent a reminder by push and SMS. '
                  'You can mark a no-show after 10 minutes.',
              children: [
                StatusPill(icon: Symbols.timer_rounded, label: 'Waiting $m:$s'),
              ],
            ),
            const SizedBox(height: 24),
            InfoRows(
              rows: [
                InfoRow(
                  icon: Symbols.call_rounded,
                  title: 'Call $first’s phone',
                  subtitle: 'A normal call, no data needed',
                  onTap: onCall,
                ),
                InfoRow(
                  icon: Symbols.notifications_active_rounded,
                  title: 'Send another reminder',
                  subtitle: 'Push and SMS',
                  onTap: onRemind,
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: canNoShow ? onNoShow : null,
                  child: Text(
                    canNoShow
                        ? 'Mark as no-show'
                        : 'Mark as no-show in $leftLabel',
                  ),
                ),
                TextButton(
                  onPressed: onLeave,
                  child: const Text('Keep waiting from Today'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Amber strip over the call while the connection is lost: notes stay on
/// the phone, and there are ways to reach the patient without data.
class _OfflineStrip extends StatelessWidget {
  const _OfflineStrip({
    required this.onPhone,
    required this.onEscalate,
    this.onBack,
  });

  final VoidCallback onPhone;
  final VoidCallback onEscalate;

  /// Demo only: brings the connection back.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Container(
      color: NavidColors.warnSoft,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Symbols.wifi_off_rounded,
                    size: 20,
                    color: NavidColors.forest,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Connection lost · notes are saved on this phone',
                      style: jakarta(
                        13,
                        FontWeight.w700,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Side by side when they fit, stacked on big text.
              OverflowBar(
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: onPhone,
                    icon: const Icon(Symbols.call_rounded, size: 18),
                    label: const Text('Call patient by phone'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onEscalate,
                    icon: const Icon(Symbols.emergency_rounded, size: 18),
                    label: const Text('Escalate care'),
                  ),
                  if (onBack != null)
                    TextButton(
                      onPressed: onBack,
                      child: const Text('Demo: back online'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
