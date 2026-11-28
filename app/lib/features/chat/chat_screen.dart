import 'dart:async';
import 'dart:math';

import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../data/from_api.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

class _Msg {
  const _Msg(this.text, this.time, {this.mine = false, this.file});
  final String text;
  final String time;
  final bool mine;

  /// File name and size, for attachments.
  final (String, String)? file;
}

const _quickReplies = [
  'Thank you, doctor',
  'Where can I do the test?',
  'Can we talk on video?',
];

/// Messages with the patient's doctor between consults.
class ChatScreen extends StatelessWidget {
  const ChatScreen({
    super.key,
    this.conversationId,
    this.pollEvery = const Duration(seconds: 5),
  });

  /// Live: which chat to open. The newest when null.
  final String? conversationId;

  /// Live: how often new messages are checked for.
  final Duration pollEvery;

  @override
  Widget build(BuildContext context) => AppScope.of(context).isDemo
      ? const _DemoChat()
      : _LiveChat(conversationId: conversationId, pollEvery: pollEvery);
}

class _DemoChat extends StatefulWidget {
  const _DemoChat();

  @override
  State<_DemoChat> createState() => _DemoChatState();
}

class _DemoChatState extends State<_DemoChat> {
  final Doctor _doctor = doctorById('adeyemi')!;
  final _input = TextEditingController();
  final _messages = <_Msg>[
    const _Msg(
      'Hi Amara, how is the chest tightness today compared to yesterday?',
      '9:02',
    ),
    const _Msg(
      'Better. It only comes when I climb stairs now.',
      '9:05',
      mine: true,
    ),
    const _Msg(
      'Good. Please keep taking the aspirin and do this blood test before '
          'Thursday.',
      '9:07',
    ),
    const _Msg('', '9:07', file: ('Lipid panel request', 'PDF · 120 KB')),
  ];

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    final now = TimeOfDay.now();
    setState(
      () => _messages.add(
        _Msg(
          t,
          '${now.hour}:${now.minute.toString().padLeft(2, '0')}',
          mine: true,
        ),
      ),
    );
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final lastMine = _messages.lastIndexWhere((m) => m.mine);
    return Scaffold(
      appBar: _chatBar(
        context,
        doctor: _doctor,
        status: 'Online · replies in ~5 min',
        online: true,
      ),
      body: Column(
        children: [
          Expanded(
            // Reversed so the newest message stays in view.
            child: ListView(
              reverse: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              children: <Widget>[
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: NavidColors.mint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Today',
                      style: jakarta(
                        11,
                        FontWeight.w700,
                        color: NavidColors.muted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                for (final (i, m) in _messages.indexed) ...[
                  _Bubble(message: m, read: i == lastMine && i < 2),
                  const SizedBox(height: 8),
                ],
              ].reversed.toList(),
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              children: [
                for (final r in _quickReplies) ...[
                  Material(
                    color: Colors.white,
                    shape: const StadiumBorder(
                      side: BorderSide(color: Color(0xFFDCE3D6)),
                    ),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => _send(r),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        child: Text(
                          r,
                          style: jakarta(
                            13,
                            FontWeight.w600,
                            color: NavidColors.forest,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: NavidColors.line)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    _SquareButton(
                      tooltip: 'Attach a photo or file',
                      icon: Symbols.attach_file_rounded,
                      color: NavidColors.mint,
                      fg: NavidColors.forest,
                      onPressed: () => showDemoNote(
                        context,
                        'Attachments are not in the demo.',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _input,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _send,
                        decoration: _composer(
                          'Message Dr. ${_doctor.name.split(' ').last}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SquareButton(
                      tooltip: 'Send',
                      icon: Symbols.send_rounded,
                      color: NavidColors.forest,
                      fg: Colors.white,
                      onPressed: () => _send(_input.text),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

PreferredSizeWidget _chatBar(
  BuildContext context, {
  required Doctor doctor,
  required String status,
  bool online = false,
}) {
  return AppBar(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    automaticallyImplyLeading: false,
    toolbarHeight: 72,
    leadingWidth: 60,
    titleSpacing: 4,
    shape: const Border(bottom: BorderSide(color: NavidColors.line)),
    leading: Padding(
      padding: const EdgeInsets.only(left: 12),
      child: IconButton(
        tooltip: 'Back',
        onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        icon: const Icon(
          Symbols.arrow_back_rounded,
          size: 22,
          color: NavidColors.forest,
        ),
      ),
    ),
    title: Row(
      children: [
        SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: NavidColors.lime,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  doctor.initials,
                  style: jakarta(
                    14,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ),
                ),
              ),
              if (online)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: NavidColors.green,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                doctor.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: jakarta(16, FontWeight.w700, color: NavidColors.ink),
              ),
              Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: jakarta(
                  12,
                  FontWeight.w600,
                  color: online ? NavidColors.green : NavidColors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
    actions: [
      _SquareButton(
        tooltip: 'Book a video call',
        icon: Symbols.video_call_rounded,
        color: NavidColors.lime,
        fg: NavidColors.forest,
        onPressed: () => context.push('/book/${doctor.id}'),
      ),
      const SizedBox(width: 16),
    ],
  );
}

InputDecoration _composer(String hint) => InputDecoration(
  hintText: hint,
  filled: true,
  fillColor: NavidColors.bg,
  isDense: true,
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: Color(0xFF7F9479)),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: Color(0xFF7F9479)),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: NavidColors.forest, width: 1.5),
  ),
);

class _SquareButton extends StatelessWidget {
  const _SquareButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.fg,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final Color color;
  final Color fg;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 20, color: fg),
          ),
        ),
      ),
    ),
  );
}

/// A message on its way to the server, or one that didn't get there.
class _Outgoing {
  _Outgoing(this.clientId, this.body, this.at);
  final String clientId;
  final String body;
  final DateTime at;
  bool failed = false;
}

class _LiveChat extends StatefulWidget {
  const _LiveChat({required this.conversationId, required this.pollEvery});
  final String? conversationId;
  final Duration pollEvery;

  @override
  State<_LiveChat> createState() => _LiveChatState();
}

class _LiveChatState extends State<_LiveChat> {
  final _input = TextEditingController();
  final _random = Random();
  ConversationRow? _chat;
  var _messages = <ChatMsg>[]; // oldest first
  final _outgoing = <_Outgoing>[];
  bool _loading = true;
  bool _none = false;
  String? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    super.dispose();
  }

  NavidApi get _api => AppScope.read(context).api!;

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _api.conversations();
      if (!mounted) return;
      if (rows.isEmpty) {
        setState(() {
          _none = true;
          _loading = false;
        });
        return;
      }
      _chat = rows.firstWhere(
        (r) => r.id == widget.conversationId,
        orElse: () => rows.first,
      );
      await _refresh();
      _poll ??= Timer.periodic(widget.pollEvery, (_) => _refresh());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    final chat = _chat;
    if (chat == null) return;
    try {
      final newest = await _api.messages(chat.id);
      if (!mounted) return;
      final hadUnread =
          newest.isNotEmpty &&
          !newest.first.mine &&
          (_messages.isEmpty || newest.first.id != _messages.last.id);
      setState(() {
        _messages = newest.reversed.toList();
        final arrived = {for (final m in _messages) m.clientId};
        _outgoing.removeWhere((o) => arrived.contains(o.clientId));
      });
      if (hadUnread) _api.markRead(chat.id).ignore();
    } on ApiException {
      // The next check tries again.
    }
  }

  Future<void> _send(String text, {_Outgoing? retry}) async {
    final chat = _chat;
    final t = text.trim();
    if (chat == null || t.isEmpty) return;
    final out =
        retry ??
        _Outgoing(
          'm-${DateTime.now().microsecondsSinceEpoch}-'
          '${_random.nextInt(1 << 32)}',
          t,
          DateTime.now(),
        );
    setState(() {
      out.failed = false;
      if (retry == null) _outgoing.add(out);
    });
    _input.clear();
    try {
      final sent = await _api.sendMessage(chat.id, t, clientId: out.clientId);
      if (!mounted) return;
      setState(() {
        _outgoing.remove(out);
        if (!_messages.any((m) => m.id == sent.id)) _messages.add(sent);
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => out.failed = true);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final chat = _chat;
    if (chat == null) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: NavidColors.bg,
          surfaceTintColor: Colors.transparent,
          title: const Text('Messages'),
        ),
        bottomNavigationBar: _loading || _error != null
            ? null
            : _BottomAction(
                label: 'Book a consult',
                onPressed: () => context.push('/triage'),
              ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding: const EdgeInsets.all(20),
                child: _error != null
                    ? NoteBox(
                        tone: NoteTone.warn,
                        icon: Symbols.wifi_off_rounded,
                        text: _error!,
                        action: TextButton(
                          onPressed: _open,
                          child: const Text('Try again'),
                        ),
                      )
                    : ListView(
                        children: [
                          const SizedBox(height: 40),
                          EmptyState(
                            icon: Symbols.forum_rounded,
                            title: 'No messages yet',
                            body: _none
                                ? 'After a consult you can message your '
                                      'doctor here. Replies usually come '
                                      'within 2 hours.'
                                : 'Your messages with your doctor show '
                                      'up here.',
                          ),
                        ],
                      ),
              ),
      );
    }

    final doctor =
        app.doctorById(chat.doctorId) ??
        doctorNamed(chat.doctorId, chat.doctorName);
    final items = <_Msg>[
      for (final m in _messages)
        _Msg(m.body, clockLabel(m.createdAt), mine: m.mine),
    ];
    return Scaffold(
      appBar: _chatBar(
        context,
        doctor: doctor,
        status: chat.canSend ? 'Usually replies the same day' : 'Chat closed',
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              reverse: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              children: <Widget>[
                for (final m in items) ...[
                  _Bubble(message: m, read: false),
                  const SizedBox(height: 8),
                ],
                for (final o in _outgoing) ...[
                  _Bubble(
                    message: _Msg(
                      o.body,
                      o.failed ? 'Not sent · tap to retry' : 'Sending…',
                      mine: true,
                    ),
                    read: false,
                    onTap: o.failed ? () => _send(o.body, retry: o) : null,
                  ),
                  const SizedBox(height: 8),
                ],
              ].reversed.toList(),
            ),
          ),
          if (chat.canSend)
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: NavidColors.line)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.send,
                          onSubmitted: _send,
                          decoration: _composer('Message ${doctor.name}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _SquareButton(
                        tooltip: 'Send',
                        icon: Symbols.send_rounded,
                        color: NavidColors.forest,
                        fg: Colors.white,
                        onPressed: () => _send(_input.text),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: NoteBox(
                  tone: NoteTone.plain,
                  icon: Symbols.lock_rounded,
                  text:
                      'This chat has closed. Book a consult to talk to '
                      '${doctor.name} again.',
                  action: TextButton(
                    onPressed: () => context.push('/book/${doctor.id}'),
                    child: const Text('Book a consult'),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.read, this.onTap});
  final _Msg message;
  final bool read;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final mine = message.mine;
    final file = message.file;
    final fg = mine ? Colors.white : NavidColors.ink;
    final bubble = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Column(
          crossAxisAlignment: mine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (file != null)
              Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: NavidColors.line),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => showDemoNote(
                    context,
                    'Opening files is not in the demo.',
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const IconBadge(
                          Symbols.picture_as_pdf_rounded,
                          color: NavidColors.dangerSoft,
                          iconColor: NavidColors.danger,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                file.$1,
                                style: jakarta(
                                  14,
                                  FontWeight.w600,
                                  color: NavidColors.forest,
                                ),
                              ),
                              Text(
                                file.$2,
                                style: jakarta(
                                  12,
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
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: mine ? NavidColors.forest : Colors.white,
                  border: mine ? null : Border.all(color: NavidColors.line),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(mine ? 18 : 6),
                    bottomRight: Radius.circular(mine ? 6 : 18),
                  ),
                ),
                child: Text(
                  message.text,
                  style: jakarta(14, FontWeight.w500, color: fg, height: 1.45),
                ),
              ),
            const SizedBox(height: 2),
            Text(
              read ? '${message.time} · Read' : message.time,
              style: jakarta(11, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
        ),
      ),
    );
    return onTap == null
        ? bubble
        : GestureDetector(onTap: onTap, child: bubble);
  }
}

/// The white strip with one big green button at the foot of state screens.
class _BottomAction extends StatelessWidget {
  const _BottomAction({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: NavidColors.line)),
    ),
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
    child: SafeArea(
      top: false,
      child: FilledButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}
