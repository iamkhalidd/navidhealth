import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show ApiException;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/inbox_data.dart';
import 'doctor_web_shell.dart';

enum _Filter {
  all('All'),
  messages('Messages'),
  refills('Refills'),
  labs('Labs');

  const _Filter(this.label);
  final String label;
}

/// Demo conversation so far: (from the patient?, text).
const _logs = <String, List<(bool, String)>>{
  't1': [
    (false, 'How is the chest tightness since we started the new tablets?'),
    (true, 'Much better, thank you doctor.'),
    (true, 'Better. It only comes when I climb stairs now.'),
  ],
  't2': [
    (true, 'Good morning doctor.'),
    (true, 'My BP reading this morning was 162/98'),
  ],
  't3': [
    (false, 'Let me know how the new tablets suit you.'),
    (true, 'Thank you doctor, the new tablets are fine'),
  ],
  't4': [(true, 'Can you take my 3 PM follow-up?')],
  't5': [(true, 'Your November payout summary is ready')],
  'r1': [(true, 'Please can I get my amlodipine refilled? I have 3 left.')],
  'r2': [(true, 'Are my kidney results back?')],
  'r3': [],
  'r4': [(true, 'I need a note for work for the 2 days I was off.')],
};

/// Facts shown on each request card.
const _facts = <String, List<(String, String)>>{
  'r1': [
    ('Medicine', 'Amlodipine 5 mg'),
    ('Last filled', '26 Oct'),
    ('Last BP', '142/90'),
  ],
  'r2': [
    ('Result', 'eGFR 48 (low)'),
    ('Previous', '61 in Aug'),
    ('Ordered by', 'You'),
  ],
  'r3': [
    ('Result', 'LDL 4.1 mmol/L'),
    ('Target', 'Below 3.0'),
    ('Ordered by', 'You'),
  ],
  'r4': [('Days', '2'), ('Reason', 'Racing heart'), ('Seen', 'Today')],
};

/// One row in the web inbox: a message thread or a request.
class _Item {
  _Item.thread(InboxThread t, DoctorState s)
    : id = t.id,
      name = t.from,
      initials = t.initials,
      time = t.time,
      label = 'MESSAGE',
      preview = t.preview,
      urgent = t.urgent,
      open = s.unreadIn(t) > 0,
      patientId = t.patientId,
      meta = t.flag ?? _threadMeta(t, s),
      filter = _Filter.messages,
      request = null;

  _Item.request(InboxRequest r, DoctorState s)
    : id = r.id,
      name = _nameFor(r, s),
      initials = _initials(_nameFor(r, s)),
      time = r.when.replaceFirst('Requested ', ''),
      label = switch (r.kind) {
        RequestKind.refill => 'REFILL',
        RequestKind.lab => 'LAB',
        RequestKind.sickNote => 'NOTE',
      },
      preview = r.title,
      urgent = r.urgent,
      open = s.decisionOn(r.id) == null,
      patientId = r.patientId,
      meta = _patientMeta(r.patientId, s),
      filter = r.kind == RequestKind.refill ? _Filter.refills : _Filter.labs,
      request = r;

  final String id;
  final String name;
  final String initials;
  final String time;
  final String label;
  final String preview;
  final bool urgent;
  final bool open;
  final String? patientId;
  final String meta;
  final _Filter filter;
  final InboxRequest? request;

  static String _nameFor(InboxRequest r, DoctorState s) =>
      r.patientName ?? s.findPatient(r.patientId)?.name ?? 'Patient';

  static String _initials(String name) => name
      .split(' ')
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => w[0].toUpperCase())
      .join();

  /// "41 · Male · NV-30117", leaving out what the server hasn't sent yet.
  static String _patientMeta(String id, DoctorState s) {
    final p = s.findPatient(id);
    return [
      if (p != null && p.age > 0) '${p.age}',
      if (p != null && p.sex.isNotEmpty) p.sex,
      if (s.chartOf(id).navidId case final n when n.isNotEmpty) n,
    ].join(' · ');
  }

  static String _threadMeta(InboxThread t, DoctorState s) => switch (t.kind) {
    ThreadKind.patient => _patientMeta(t.patientId ?? '', s),
    ThreadKind.colleague => 'Colleague',
    ThreadKind.team => 'Navid care team',
  };
}

String _approveLabel(RequestKind k) => switch (k) {
  RequestKind.refill => 'Approve refill',
  RequestKind.lab => 'Sign & share result',
  RequestKind.sickNote => 'Issue note',
};

/// Wide-screen inbox: list on the left, the open item on the right.
/// Below 1024 px the list and the item take turns.
class WebInboxScreen extends StatefulWidget {
  const WebInboxScreen({super.key});

  @override
  State<WebInboxScreen> createState() => _WebInboxScreenState();
}

class _WebInboxScreenState extends State<WebInboxScreen> {
  _Filter _filter = _Filter.all;
  String? _sel;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (!app.isDemo) app.loadInbox();
  }

  bool _showDetail = false;
  final Map<String, List<String>> _sent = {};

  List<_Item> _items(DoctorState s) {
    final all = [
      for (final r in s.requests) _Item.request(r, s),
      for (final t in s.threads) _Item.thread(t, s),
    ];
    // Open and urgent first, the rest after, keeping their order.
    int rank(_Item i) => i.open ? (i.urgent ? 0 : 1) : 2;
    final sorted = all.indexed.toList()
      ..sort((a, b) {
        final r = rank(a.$2).compareTo(rank(b.$2));
        return r != 0 ? r : a.$1.compareTo(b.$1);
      });
    return [for (final (_, i) in sorted) i];
  }

  void _pick(_Item i) {
    setState(() {
      _sel = i.id;
      _showDetail = true;
    });
    if (i.request == null) AppScope.read(context).markRead(i.id);
  }

  void _send(_Item i, String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    setState(() => (_sent[i.id] ??= []).add(t));
    if (i.request == null) AppScope.read(context).markRead(i.id);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final all = _items(state);
    final shown = _filter == _Filter.all
        ? all
        : all.where((i) => i.filter == _filter).toList();
    final openCount = all.where((i) => i.open).length;
    final sel =
        shown.where((i) => i.id == _sel).firstOrNull ?? shown.firstOrNull;
    // Pin the open item so it stays put when its status changes.
    _sel = sel?.id;

    return WebFrame(
      page: WebPage.inbox,
      title: 'Inbox',
      subtitle:
          '$openCount need your action · patients see replies in their app',
      builder: (context, wide) {
        final list = _ListPane(
          items: shown,
          filter: _filter,
          counts: {
            for (final f in _Filter.values)
              f: f == _Filter.all
                  ? all.where((i) => i.open).length
                  : all.where((i) => i.filter == f && i.open).length,
          },
          selectedId: wide ? sel?.id : null,
          onFilter: (f) => setState(() {
            _filter = f;
            _sel = null;
          }),
          onPick: _pick,
        );
        final detail = sel == null
            ? const WebPane(child: Center(child: Text('Nothing here.')))
            : _DetailPane(
                key: ValueKey(sel.id),
                item: sel,
                sent: _sent[sel.id] ?? const [],
                onSend: (t) => _send(sel, t),
                onBack: wide ? null : () => setState(() => _showDetail = false),
              );
        if (!wide) return _showDetail && sel != null ? detail : list;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 380, child: list),
            const SizedBox(width: 16),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}

class _ListPane extends StatelessWidget {
  const _ListPane({
    required this.items,
    required this.filter,
    required this.counts,
    required this.selectedId,
    required this.onFilter,
    required this.onPick,
  });
  final List<_Item> items;
  final _Filter filter;
  final Map<_Filter, int> counts;
  final String? selectedId;
  final ValueChanged<_Filter> onFilter;
  final ValueChanged<_Item> onPick;

  @override
  Widget build(BuildContext context) => WebPane(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in _Filter.values)
                ChoiceChip(
                  label: Text(
                    counts[f]! > 0 ? '${f.label} ${counts[f]}' : f.label,
                  ),
                  selected: f == filter,
                  showCheckmark: false,
                  onSelected: (_) => onFilter(f),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(
                    'Nothing here.',
                    style: jakarta(
                      14,
                      FontWeight.w600,
                      color: NavidColors.muted,
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) => _Row(
                    item: items[i],
                    selected: items[i].id == selectedId,
                    onTap: () => onPick(items[i]),
                  ),
                ),
        ),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.selected, required this.onTap});
  final _Item item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Material(
      color: selected ? NavidColors.limeSoft : Colors.white,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(item.initials),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(
                              14,
                              item.open ? FontWeight.w600 : FontWeight.w600,
                              color: NavidColors.ink,
                            ),
                          ),
                        ),
                        Text(
                          item.time,
                          style: jakarta(
                            12,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.label,
                      style: jakarta(
                        11,
                        FontWeight.w600,
                        color: item.urgent && item.open
                            ? NavidColors.danger
                            : NavidColors.green,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.open) ...[
                const SizedBox(width: 8),
                Semantics(
                  label: 'Needs action',
                  child: Container(
                    margin: const EdgeInsets.only(top: 6),
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: NavidColors.lime,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _DetailPane extends StatefulWidget {
  const _DetailPane({
    super.key,
    required this.item,
    required this.sent,
    required this.onSend,
    this.onBack,
  });
  final _Item item;
  final List<String> sent;
  final ValueChanged<String> onSend;
  final VoidCallback? onBack;

  @override
  State<_DetailPane> createState() => _DetailPaneState();
}

class _DetailPaneState extends State<_DetailPane> {
  final _reply = TextEditingController();

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  void _send() {
    widget.onSend(_reply.text);
    _reply.clear();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final log = _logs[item.id] ?? const [];
    final isPatient = item.patientId != null;

    final header = Row(
      children: [
        if (widget.onBack != null) ...[
          IconButton(
            tooltip: 'Back to inbox',
            onPressed: widget.onBack,
            icon: const Icon(Symbols.arrow_back_rounded),
          ),
          const SizedBox(width: 4),
        ],
        InitialsAvatar(item.initials, size: 44),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: jakarta(17, FontWeight.w600, color: NavidColors.forest),
              ),
              Text(
                item.meta,
                overflow: TextOverflow.ellipsis,
                style: jakarta(
                  12,
                  FontWeight.w600,
                  color: item.urgent ? NavidColors.danger : NavidColors.muted,
                ),
              ),
            ],
          ),
        ),
        if (isPatient) ...[
          OutlinedButton.icon(
            onPressed: () => context.push('/d/patient/${item.patientId}'),
            icon: const Icon(Symbols.folder_shared_rounded, size: 18),
            label: const Text('Open chart'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => showDemoNote(
              context,
              'Demo: a video link would go to ${item.name.split(' ').first}.',
            ),
            icon: const Icon(Symbols.videocam_rounded, size: 18),
            label: const Text('Start video'),
          ),
        ],
      ],
    );

    return WebPane(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.all(16), child: header),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (item.request != null) ...[
                  _RequestCard(request: item.request!),
                  const SizedBox(height: 16),
                ],
                for (final (fromPatient, text) in log)
                  _Bubble(text: text, mine: !fromPatient),
                for (final text in widget.sent) _Bubble(text: text, mine: true),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final q in const [
                      'Approved, collect today',
                      'Please book a video consult',
                      'Results look fine',
                    ])
                      ActionChip(
                        label: Text(q),
                        onPressed: () => setState(() => _reply.text = q),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _reply,
                        minLines: 1,
                        maxLines: 4,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: isPatient ? 'Reply to patient' : 'Reply',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _send,
                      icon: const Icon(Symbols.send_rounded, size: 18),
                      label: const Text('Send'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({required this.request});
  final InboxRequest request;

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  bool _busy = false;
  String? _error;

  Future<void> _sign() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.read(context).signResult(widget.request.id);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final state = AppScope.of(context);
    final decision = state.decisionOn(request.id);
    final facts = _facts[request.id] ?? const [];
    final kind = switch (request.kind) {
      RequestKind.refill => 'REFILL',
      RequestKind.lab => 'LAB RESULT',
      RequestKind.sickNote => 'SICK NOTE',
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: request.urgent && decision == null
            ? NavidColors.dangerSoft
            : NavidColors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NavidColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$kind REQUEST · ${request.when}',
            style: jakarta(
              11,
              FontWeight.w600,
              color: request.urgent ? NavidColors.danger : NavidColors.green,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            request.title,
            style: jakarta(17, FontWeight.w600, color: NavidColors.forest),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (k, v) in facts)
                Container(
                  constraints: const BoxConstraints(minWidth: 130),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        k,
                        style: jakarta(
                          11,
                          FontWeight.w600,
                          color: NavidColors.muted,
                        ),
                      ),
                      Text(
                        v,
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (decision == null && !state.isDemo) ...[
            if (_error case final error?) ...[
              Text(
                error,
                style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton.icon(
              onPressed: _busy ? null : _sign,
              icon: const Icon(Symbols.check_rounded, size: 18),
              label: Text(_busy ? 'Signing…' : 'Sign & share result'),
            ),
          ] else if (decision == null)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => state.decide(request.id, true),
                  icon: const Icon(Symbols.check_rounded, size: 18),
                  label: Text(_approveLabel(request.kind)),
                ),
                OutlinedButton(
                  onPressed: () => state.decide(request.id, false),
                  child: const Text('Decline'),
                ),
                TextButton(
                  onPressed: () => state.decide(request.id, false),
                  child: const Text('Book a consult instead'),
                ),
              ],
            )
          else
            Row(
              children: [
                Icon(
                  decision
                      ? Symbols.check_circle_rounded
                      : Symbols.block_rounded,
                  size: 20,
                  color: decision ? NavidColors.green : NavidColors.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    decision
                        ? 'Done · sent to the patient and logged in their chart'
                        : 'Declined · patient asked to book a consult',
                    style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
                  ),
                ),
                if (state.isDemo)
                  TextButton(
                    onPressed: () => state.undoDecision(request.id),
                    child: const Text('Undo'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine});
  final String text;
  final bool mine;

  @override
  Widget build(BuildContext context) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? NavidColors.forest : NavidColors.mint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: jakarta(
          14,
          FontWeight.w500,
          color: mine ? Colors.white : NavidColors.ink,
        ),
      ),
    ),
  );
}
