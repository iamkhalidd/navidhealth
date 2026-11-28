import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart' show showDemoNote;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../data/messages_data.dart';
import 'patient_web_frame.dart';

/// Patient messages on desktop (W-P-Chat). At 840 px and up the list and
/// the open thread sit side by side; below that they are two routes:
/// /web/messages (list) and /web/messages/:id (thread).
class WebMessagesScreen extends StatelessWidget {
  const WebMessagesScreen({super.key, this.doctorId});

  /// The open thread. Null shows the first thread on wide screens and
  /// the list on narrow ones.
  final String? doctorId;

  @override
  Widget build(BuildContext context) => PatientWebFrame(
    page: PatientWebPage.messages,
    builder: (context, wide) {
      final current = conversationFor(doctorId ?? '') ?? conversations.first;
      if (!wide) {
        if (doctorId == null) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              WebCard(
                padding: EdgeInsets.zero,
                child: _ThreadList(selected: null),
              ),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.all(12),
          child: _Thread(
            key: ValueKey(current.doctorId),
            convo: current,
            showBack: true,
          ),
        );
      }
      return LayoutBuilder(
        builder: (context, box) {
          final aside = box.maxWidth >= 1200;
          return Padding(
            padding: const EdgeInsets.fromLTRB(40, 24, 40, 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: box.maxWidth >= 1100 ? 320 : 280,
                  child: WebCard(
                    padding: EdgeInsets.zero,
                    child: SingleChildScrollView(
                      child: _ThreadList(selected: current.doctorId),
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: _Thread(
                    key: ValueKey(current.doctorId),
                    convo: current,
                    showBack: false,
                  ),
                ),
                if (aside) ...[
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 300,
                    child: SingleChildScrollView(
                      child: _DoctorAside(convo: current),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}

class _ThreadList extends StatelessWidget {
  const _ThreadList({required this.selected});
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Semantics(
            header: true,
            child: Text(
              'Messages',
              style: jakarta(20, FontWeight.w600, color: NavidColors.forest),
            ),
          ),
        ),
        for (final c in conversations)
          Builder(
            builder: (context) {
              final doc = doctorById(c.doctorId)!;
              final on = c.doctorId == selected;
              final sent = app.chatSent[c.doctorId] ?? const [];
              final preview = sent.isNotEmpty
                  ? 'You: ${sent.last}'
                  : c.lines.last.text;
              final unread = app.chatUnread[c.doctorId] ?? 0;
              return Semantics(
                selected: on,
                child: Material(
                  color: on ? NavidColors.mint : Colors.white,
                  child: InkWell(
                    onTap: () => context.go('/web/messages/${c.doctorId}'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: NavidColors.line),
                        ),
                      ),
                      child: Row(
                        children: [
                          InitialsBox(
                            doc.initials,
                            size: 44,
                            color: on
                                ? NavidColors.forest
                                : NavidColors.mintStrong,
                            textColor: on ? Colors.white : NavidColors.forest,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        doc.name,
                                        style: jakarta(14, FontWeight.w600),
                                      ),
                                    ),
                                    Text(
                                      sent.isNotEmpty ? 'Now' : c.time,
                                      style: jakarta(
                                        11,
                                        FontWeight.w600,
                                        color: NavidColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        preview,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: jakarta(
                                          13,
                                          unread > 0
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: unread > 0
                                              ? NavidColors.ink
                                              : NavidColors.muted,
                                        ),
                                      ),
                                    ),
                                    if (unread > 0) ...[
                                      const SizedBox(width: 8),
                                      Badge(
                                        backgroundColor: NavidColors.lime,
                                        textColor: NavidColors.forest,
                                        label: Text('$unread'),
                                      ),
                                    ],
                                  ],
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
            },
          ),
      ],
    );
  }
}

class _Thread extends StatefulWidget {
  const _Thread({super.key, required this.convo, required this.showBack});
  final Conversation convo;
  final bool showBack;

  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    // Opening a thread reads it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).openThread(widget.convo.doctorId);
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    AppScope.read(context).sendMessage(widget.convo.doctorId, t);
    _input.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = widget.convo;
    final doc = doctorById(c.doctorId)!;
    final lines = [
      ...c.lines,
      for (final t in app.chatSent[c.doctorId] ?? const <String>[])
        ChatLine(t, 'Now', mine: true),
    ];
    final online = c.status.startsWith('Online');

    return WebCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 18, 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: NavidColors.line)),
            ),
            child: Row(
              children: [
                if (widget.showBack)
                  IconButton(
                    tooltip: 'Back to messages',
                    onPressed: () => context.go('/web/messages'),
                    icon: const Icon(Symbols.arrow_back_rounded),
                  )
                else
                  const SizedBox(width: 6),
                InitialsBox(
                  doc.initials,
                  size: 44,
                  color: NavidColors.lime,
                  online: online,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc.name, style: jakarta(16, FontWeight.w600)),
                      Text(
                        c.status,
                        style: jakarta(
                          12,
                          FontWeight.w600,
                          color: online
                              ? NavidColors.greenDark
                              : NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    backgroundColor: NavidColors.lime,
                    foregroundColor: NavidColors.forest,
                  ),
                  onPressed: () => context.push('/book/${doc.id}'),
                  icon: const Icon(Symbols.video_call_rounded, size: 18),
                  label: const Text('Video call'),
                ),
              ],
            ),
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(20),
                children: [for (final l in lines) _Bubble(line: l)],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: NavidColors.line)),
            ),
            child: Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Attach file',
                  style: IconButton.styleFrom(
                    backgroundColor: NavidColors.mint,
                    foregroundColor: NavidColors.forest,
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: () => showDemoNote(
                    context,
                    'Attaching files is not in the demo.',
                  ),
                  icon: const Icon(Symbols.add_rounded),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _input,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Write a message',
                      labelText: 'Message',
                      floatingLabelBehavior: FloatingLabelBehavior.never,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _input.text.trim().isEmpty ? null : _send,
                  child: const Text('Send'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.line});
  final ChatLine line;

  @override
  Widget build(BuildContext context) {
    final me = line.mine;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: me ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: 0.7,
          alignment: me ? Alignment.centerRight : Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: me
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: me ? NavidColors.green : NavidColors.mint,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(me ? 18 : 6),
                    bottomRight: Radius.circular(me ? 6 : 18),
                  ),
                ),
                child: Text(
                  line.text,
                  style: jakarta(
                    14,
                    FontWeight.w500,
                    color: me ? Colors.white : NavidColors.ink,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                line.time,
                style: jakarta(11, FontWeight.w500, color: NavidColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DoctorAside extends StatelessWidget {
  const _DoctorAside({required this.convo});
  final Conversation convo;

  @override
  Widget build(BuildContext context) {
    final doc = doctorById(convo.doctorId)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WebCard(
          color: NavidColors.forest,
          bordered: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'YOUR DOCTOR',
                style: jakarta(12, FontWeight.w600, color: NavidColors.lime),
              ),
              const SizedBox(height: 10),
              Text(
                doc.name,
                style: jakarta(18, FontWeight.w600, color: Colors.white),
              ),
              const SizedBox(height: 6),
              Text(
                '${doc.role} · ${doc.years} years · MDCN verified',
                style: jakarta(
                  13,
                  FontWeight.w500,
                  color: NavidColors.limeSoft,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  backgroundColor: NavidColors.lime,
                  foregroundColor: NavidColors.forest,
                ),
                onPressed: () => context.push('/book/${doc.id}'),
                child: const Text('Book follow-up'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        WebCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Shared files',
                style: jakarta(14, FontWeight.w600, color: NavidColors.forest),
              ),
              const SizedBox(height: 10),
              if (convo.files.isEmpty)
                Text(
                  'No files yet.',
                  style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
                ),
              for (final (kind, name) in convo.files)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: NavidColors.mint,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          kind,
                          style: jakarta(
                            11,
                            FontWeight.w600,
                            color: NavidColors.greenDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(name, style: jakarta(13, FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: NavidColors.dangerSoft,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            'Messages are not for emergencies. If you have severe chest pain '
            'or trouble breathing, call emergency services.',
            style: jakarta(
              12,
              FontWeight.w600,
              color: NavidColors.danger,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}
