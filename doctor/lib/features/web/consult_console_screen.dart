import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';
import 'doctor_web_shell.dart';

const _todayLong = 'Wednesday, 25 November';

/// Demo: how long each waiting patient has been in the room.
const _waited = {'c3': '4 min'};

/// Wide-screen consult console: waiting room, call and chart side by side.
/// Below 1024 px the three panes become tabs.
class ConsultConsoleScreen extends StatefulWidget {
  const ConsultConsoleScreen({super.key, this.consultId});
  final String? consultId;

  @override
  State<ConsultConsoleScreen> createState() => _ConsultConsoleScreenState();
}

class _ConsultConsoleScreenState extends State<ConsultConsoleScreen> {
  String? _sel;
  int _pane = 0;
  String _query = '';
  String? _liveId;
  int _seconds = 0;
  bool _mic = true;
  bool _cam = true;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _sel = widget.consultId;
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  List<Consult> _queue(DoctorState s) {
    final q = _query.trim().toLowerCase();
    final all = consoleQueue(s);
    if (q.isEmpty) return all;
    return all
        .where(
          (c) =>
              c.patient.name.toLowerCase().contains(q) ||
              chartFor(c.patient.id).navidId.toLowerCase().contains(q),
        )
        .toList();
  }

  Consult? _selected(DoctorState s) {
    final all = consoleQueue(s);
    return all.where((c) => c.id == _sel).firstOrNull ??
        all.where((c) => c.status == ConsultStatus.waiting).firstOrNull ??
        all.firstOrNull;
  }

  void _pick(Consult c, bool narrow) => setState(() {
    _sel = c.id;
    if (narrow) _pane = 1;
  });

  void _start(Consult c) {
    final live = _liveId;
    if (live != null && live != c.id) {
      final other = AppScope.read(context).consultById(live);
      showDemoNote(
        context,
        'End your consult with ${other.patient.firstName} first.',
      );
      return;
    }
    _clock?.cancel();
    setState(() {
      _liveId = c.id;
      _seconds = 0;
      _mic = true;
      _cam = c.mode == ConsultMode.video;
    });
    _clock = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _seconds++),
    );
  }

  Future<void> _end(Consult c) async {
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
    _clock?.cancel();
    setState(() {
      _liveId = null;
      _sel = null;
    });
    final app = AppScope.read(context);
    // Navigate first: the router refreshes when the state changes.
    context.push('/d/consult/${c.id}/note');
    app.endConsult(c.id);
  }

  String get _time {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final all = consoleQueue(state);
    final waiting = all.where((c) => c.status == ConsultStatus.waiting).length;
    final queue = _queue(state);
    final sel = _selected(state);

    return Scaffold(
      backgroundColor: NavidColors.bg,
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 1024;
          final menu = box.maxWidth >= 1200;
          final pad = wide ? 24.0 : 12.0;

          final queuePane = _QueuePane(
            queue: queue,
            selectedId: sel?.id,
            liveId: _liveId,
            query: _query,
            waiting: waiting,
            done: state.doneCount,
            toSign: state.notesToSign.length,
            onPick: (c) => _pick(c, !wide),
          );
          final callPane = sel == null
              ? const _Empty()
              : _CallPane(
                  consult: sel,
                  live: _liveId == sel.id,
                  time: _time,
                  mic: _mic,
                  cam: _cam,
                  onStart: () => _start(sel),
                  onEnd: () => _end(sel),
                  onMic: () => setState(() => _mic = !_mic),
                  onCam: () => setState(() => _cam = !_cam),
                );
          final chartPane = sel == null
              ? const _Empty()
              : _ChartPane(
                  key: ValueKey(sel.id),
                  consult: sel,
                  live: _liveId == sel.id,
                  onEnd: () => _end(sel),
                );

          final header = _Header(
            subtitle:
                '$_todayLong · ${state.consults.length} booked · '
                '$waiting waiting',
            wide: wide,
            onSearch: (v) => setState(() => _query = v),
          );

          final body = wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 280, child: queuePane),
                    const SizedBox(width: 20),
                    Expanded(child: callPane),
                    const SizedBox(width: 20),
                    SizedBox(width: 360, child: chartPane),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Segments(
                      labels: const ['Waiting room', 'Call', 'Chart'],
                      selected: _pane,
                      onPick: (i) => setState(() => _pane = i),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: switch (_pane) {
                        0 => queuePane,
                        1 => callPane,
                        _ => chartPane,
                      },
                    ),
                  ],
                );

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (menu) const DoctorSidebar(current: WebPage.consults),
              Expanded(
                child: SafeArea(
                  left: !menu,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, pad, pad, pad),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        SizedBox(height: wide ? 20 : 12),
                        Expanded(child: body),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.subtitle,
    required this.wide,
    required this.onSearch,
  });
  final String subtitle;
  final bool wide;
  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: NavidColors.lineStrong),
    );
    final search = SizedBox(
      width: wide ? 340 : double.infinity,
      height: 44,
      child: TextField(
        onChanged: onSearch,
        textInputAction: TextInputAction.search,
        style: jakarta(14, FontWeight.w500, color: NavidColors.ink),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search patients or Navid IDs',
          prefixIcon: const Icon(
            Symbols.search_rounded,
            size: 18,
            color: NavidColors.muted,
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: NavidColors.forest, width: 1.5),
          ),
        ),
      ),
    );
    final title = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Consults',
              style: display(24, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ),
    );
    final bell = SquareIconButton(
      tooltip: 'Notifications',
      icon: Symbols.notifications_rounded,
      onPressed: () => showDemoNote(context, 'Notifications aren’t built yet.'),
    );
    final back = SquareIconButton(
      tooltip: 'Back to Today',
      icon: Symbols.arrow_back_rounded,
      onPressed: () =>
          context.canPop() ? context.pop() : context.go('/d/today'),
    );

    if (wide) {
      return Row(
        children: [
          if (MediaQuery.sizeOf(context).width < 1200) ...[
            back,
            const SizedBox(width: 12),
          ],
          title,
          const SizedBox(width: 16),
          search,
          const SizedBox(width: 16),
          bell,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [back, const SizedBox(width: 12), title, bell]),
        const SizedBox(height: 12),
        search,
      ],
    );
  }
}

/// Mint segmented control with white selected segments.
class _Segments extends StatelessWidget {
  const _Segments({
    required this.labels,
    required this.selected,
    required this.onPick,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: NavidColors.mint,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        for (final (i, label) in labels.indexed) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Semantics(
              selected: i == selected,
              button: true,
              child: Material(
                color: i == selected ? Colors.white : Colors.transparent,
                elevation: i == selected ? 1 : 0,
                shadowColor: const Color(0x260C2016),
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => onPick(i),
                  child: SizedBox(
                    height: 40,
                    child: Center(
                      child: Text(
                        label,
                        style: jakarta(
                          13,
                          FontWeight.w700,
                          color: i == selected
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
      ],
    ),
  );
}

/// White rounded pane.
class _Pane extends StatelessWidget {
  const _Pane({required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(28),
      boxShadow: NavidColors.cardShadow,
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => _Pane(
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Symbols.task_alt_rounded,
            size: 40,
            color: NavidColors.green,
          ),
          const SizedBox(height: 8),
          Text(
            'No one is waiting',
            style: display(17, FontWeight.w800, color: NavidColors.forest),
          ),
          const SizedBox(height: 4),
          Text(
            'New patients show up here when they join.',
            textAlign: TextAlign.center,
            style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ),
    ),
  );
}

// ───────────────────────── Waiting room ─────────────────────────

class _QueuePane extends StatelessWidget {
  const _QueuePane({
    required this.queue,
    required this.selectedId,
    required this.liveId,
    required this.query,
    required this.waiting,
    required this.done,
    required this.toSign,
    required this.onPick,
  });

  final List<Consult> queue;
  final String? selectedId;
  final String? liveId;
  final String query;
  final int waiting;
  final int done;
  final int toSign;
  final ValueChanged<Consult> onPick;

  @override
  Widget build(BuildContext context) {
    final first = queue
        .where((c) => c.status == ConsultStatus.waiting)
        .firstOrNull;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.zero,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Waiting room',
                      style: jakarta(
                        16,
                        FontWeight.w700,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                ),
                Text(
                  '$waiting in the room',
                  style: jakarta(12, FontWeight.w700, color: NavidColors.green),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: queue.isEmpty
                ? Center(
                    child: Text(
                      query.trim().isEmpty
                          ? 'No one left today.'
                          : 'No one matches “${query.trim()}”.',
                      textAlign: TextAlign.center,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: queue.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final c = queue[i];
                      return _QueueTile(
                        consult: c,
                        selected: c.id == selectedId,
                        live: c.id == liveId,
                        tag: c.id == first?.id
                            ? 'Next'
                            : chartFor(c.patient.id).visits.isNotEmpty
                            ? 'Follow-up'
                            : null,
                        onTap: () => onPick(c),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NavidColors.limeSoft),
            ),
            child: Text(
              '$done done today · $toSign ${toSign == 1 ? 'note' : 'notes'} '
              'to sign',
              style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.consult,
    required this.selected,
    required this.live,
    required this.tag,
    required this.onTap,
  });

  final Consult consult;
  final bool selected;
  final bool live;
  final String? tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = consult;
    final p = c.patient;
    final inRoom = c.status == ConsultStatus.waiting;
    final when = live
        ? 'In consult'
        : inRoom
        ? 'Waiting ${_waited[c.id] ?? 'now'}'
        : 'At ${c.time}';
    return Semantics(
      selected: selected,
      button: true,
      label: '${p.name}, ${c.mode.label}, $when${tag == null ? '' : ', $tag'}',
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x1A0C2016),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? NavidColors.forest : NavidColors.line,
              width: 2,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: inRoom
                          ? NavidColors.mintStrong
                          : NavidColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      p.initials,
                      style: jakarta(
                        14,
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
                          p.name,
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(
                            14,
                            FontWeight.w700,
                            color: NavidColors.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${c.mode.label} · booked ${c.time}',
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(
                            12,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          when,
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(
                            12,
                            FontWeight.w600,
                            color: live
                                ? NavidColors.danger
                                : NavidColors.forest,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (tag != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: NavidColors.mint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        tag!,
                        style: jakarta(
                          11,
                          FontWeight.w700,
                          color: tag == 'Next'
                              ? NavidColors.green
                              : NavidColors.forest,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Call ─────────────────────────

class _CallPane extends StatelessWidget {
  const _CallPane({
    required this.consult,
    required this.live,
    required this.time,
    required this.mic,
    required this.cam,
    required this.onStart,
    required this.onEnd,
    required this.onMic,
    required this.onCam,
  });

  final Consult consult;
  final bool live;
  final String time;
  final bool mic;
  final bool cam;
  final VoidCallback onStart;
  final VoidCallback onEnd;
  final VoidCallback onMic;
  final VoidCallback onCam;

  @override
  Widget build(BuildContext context) {
    final c = consult;
    final p = c.patient;
    final inRoom = c.status == ConsultStatus.waiting;
    final status = live
        ? 'In consult · $time'
        : inRoom
        ? 'In the waiting room'
        : 'Booked for ${c.time}';
    final video = c.mode == ConsultMode.video;

    Widget pill(
      String label,
      IconData icon,
      Color bg,
      Color fg,
      VoidCallback onTap,
    ) => Material(
      color: bg,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(label, style: jakarta(13, FontWeight.w700, color: fg)),
            ],
          ),
        ),
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF08170F),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Stack(
                children: [
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 128,
                          height: 128,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: NavidColors.mintStrong,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            p.initials,
                            style: display(
                              40,
                              FontWeight.w800,
                              color: NavidColors.forest,
                            ),
                          ),
                        ),
                        if (!video) ...[
                          const SizedBox(height: 12),
                          Text(
                            '${c.mode.label} consult',
                            style: jakarta(
                              13,
                              FontWeight.w600,
                              color: NavidColors.limeSoft,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Positioned(
                    left: 16,
                    top: 16,
                    right: 180,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xCC16301F),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${p.name} · ${p.age}',
                              overflow: TextOverflow.ellipsis,
                              style: jakarta(
                                15,
                                FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: live
                                        ? NavidColors.dangerBright
                                        : NavidColors.lime,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    status,
                                    overflow: TextOverflow.ellipsis,
                                    style: jakarta(
                                      12,
                                      FontWeight.w600,
                                      color: NavidColors.lime,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (live && video)
                    Positioned(
                      right: 16,
                      bottom: 16,
                      child: Container(
                        width: 152,
                        height: 104,
                        padding: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: NavidColors.forest,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: NavidColors.lime, width: 2),
                        ),
                        alignment: cam
                            ? Alignment.bottomCenter
                            : Alignment.center,
                        child: cam
                            ? Text(
                                'You',
                                style: jakarta(
                                  12,
                                  FontWeight.w700,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Symbols.videocam_off_rounded,
                                color: NavidColors.limeSoft,
                                semanticLabel: 'Your camera is off',
                              ),
                      ),
                    ),
                  if (!live)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 20,
                      child: Center(
                        child: inRoom
                            ? FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: NavidColors.lime,
                                  foregroundColor: NavidColors.forest,
                                  minimumSize: const Size(0, 48),
                                ),
                                onPressed: onStart,
                                icon: const Icon(Symbols.play_arrow_rounded),
                                label: Text(
                                  'Start consult with ${p.firstName}',
                                ),
                              )
                            : Text(
                                '${p.firstName} hasn’t joined yet.',
                                style: jakarta(
                                  13,
                                  FontWeight.w600,
                                  color: NavidColors.limeSoft,
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: NavidColors.cardShadow,
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                if (live)
                  Wrap(
                    spacing: 10,
                    children: [
                      _Round(
                        on: mic,
                        icon: mic
                            ? Symbols.mic_rounded
                            : Symbols.mic_off_rounded,
                        label: mic ? 'Mute microphone' : 'Unmute microphone',
                        onTap: onMic,
                      ),
                      if (video)
                        _Round(
                          on: cam,
                          icon: cam
                              ? Symbols.videocam_rounded
                              : Symbols.videocam_off_rounded,
                          label: cam ? 'Turn camera off' : 'Turn camera on',
                          onTap: onCam,
                        ),
                      _Round(
                        on: true,
                        soft: true,
                        icon: Symbols.screen_share_rounded,
                        label: 'Share screen',
                        onTap: () => showDemoNote(
                          context,
                          'Screen sharing isn’t in the demo yet.',
                        ),
                      ),
                      _Round(
                        on: true,
                        soft: true,
                        icon: Symbols.chat_rounded,
                        label: 'Open chat',
                        onTap: () => showDemoNote(
                          context,
                          'Chat in the call isn’t in the demo yet.',
                        ),
                      ),
                    ],
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    pill(
                      'Order labs',
                      Symbols.biotech_rounded,
                      NavidColors.mint,
                      NavidColors.green,
                      () => context.push('/d/consult/${c.id}/labs'),
                    ),
                    pill(
                      'Prescribe',
                      Symbols.prescriptions_rounded,
                      NavidColors.mint,
                      NavidColors.forest,
                      () => context.push('/d/consult/${c.id}/rx'),
                    ),
                    pill(
                      'Escalate',
                      Symbols.local_hospital_rounded,
                      NavidColors.dangerSoft,
                      NavidColors.danger,
                      () => context.push('/d/consult/${c.id}/escalate'),
                    ),
                    if (live)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: NavidColors.dangerBright,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                        ),
                        onPressed: onEnd,
                        icon: const Icon(Symbols.call_end_rounded, size: 18),
                        label: const Text('End'),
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

class _Round extends StatelessWidget {
  const _Round({
    required this.on,
    required this.icon,
    required this.label,
    required this.onTap,
    this.soft = false,
  });
  final bool on;
  final bool soft;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = soft
        ? (NavidColors.mint, NavidColors.forest)
        : on
        ? (NavidColors.forest, Colors.white)
        : (NavidColors.dangerSoft, NavidColors.danger);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, size: 22, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Chart ─────────────────────────

class _ChartPane extends StatefulWidget {
  const _ChartPane({
    super.key,
    required this.consult,
    required this.live,
    required this.onEnd,
  });
  final Consult consult;
  final bool live;
  final VoidCallback onEnd;

  @override
  State<_ChartPane> createState() => _ChartPaneState();
}

class _ChartPaneState extends State<_ChartPane> {
  int _tab = 0;
  final _subjective = TextEditingController();
  final _plan = TextEditingController();
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final saved = AppScope.read(context).notesFor(widget.consult.id);
    _subjective.text = saved.subjective;
    _plan.text = saved.plan;
    _subjective.addListener(_save);
    _plan.addListener(_save);
  }

  void _save() => AppScope.read(context).saveNotes(
    widget.consult.id,
    ConsultNotes(subjective: _subjective.text, plan: _plan.text),
  );

  @override
  void dispose() {
    _subjective.dispose();
    _plan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.consult;
    final p = c.patient;
    final chart = chartFor(p.id);
    final noAllergy = p.allergies.isEmpty;

    return _Pane(
      padding: EdgeInsets.zero,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: NavidColors.forest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  p.initials,
                  style: jakarta(14, FontWeight.w800, color: Colors.white),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: display(
                        17,
                        FontWeight.w800,
                        color: NavidColors.forest,
                      ),
                    ),
                    Text(
                      '${p.age} ${p.sex} · ${chart.navidId}',
                      style: jakarta(
                        12,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Open full chart',
                onPressed: () => context.push('/d/patient/${p.id}'),
                icon: const Icon(Symbols.open_in_new_rounded),
                color: NavidColors.forest,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: noAllergy ? NavidColors.mint : NavidColors.dangerSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Text(
                  'Allergy: ${noAllergy ? 'None known' : p.allergies.join(', ')}',
                  style: jakarta(
                    12,
                    FontWeight.w700,
                    color: noAllergy
                        ? NavidColors.greenDark
                        : NavidColors.danger,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: NavidColors.mint,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Text(
                  p.conditions.isEmpty
                      ? 'No long-term conditions'
                      : p.conditions.join(' · '),
                  style: jakarta(
                    12,
                    FontWeight.w600,
                    color: NavidColors.forest,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NavidColors.bg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reason for visit',
                  style: jakarta(11, FontWeight.w700, color: NavidColors.muted),
                ),
                const SizedBox(height: 4),
                Text(
                  c.reason,
                  style: jakarta(
                    14,
                    FontWeight.w500,
                    color: NavidColors.ink,
                    height: 1.45,
                  ),
                ),
                if (c.flag != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Symbols.warning_rounded,
                        size: 18,
                        color: NavidColors.warn,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Safety check: ${c.flag}',
                          style: jakarta(
                            12,
                            FontWeight.w600,
                            color: NavidColors.warn,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Segments(
            labels: const ['Notes', 'Vitals', 'History'],
            selected: _tab,
            onPick: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 14),
          ...switch (_tab) {
            0 => _notes(),
            1 => _vitals(chart),
            _ => _history(chart),
          },
        ],
      ),
    );
  }

  List<Widget> _notes() => [
    TextField(
      controller: _subjective,
      minLines: 3,
      maxLines: 6,
      textCapitalization: TextCapitalization.sentences,
      decoration: _field(
        labelText: 'What the patient says',
        hintText: 'Symptoms, how long, what makes it better or worse',
      ),
    ),
    const SizedBox(height: 10),
    TextField(
      controller: _plan,
      minLines: 3,
      maxLines: 6,
      textCapitalization: TextCapitalization.sentences,
      decoration: _field(
        labelText: 'Assessment and plan',
        hintText: 'What you think it is and what happens next',
      ),
    ),
    const SizedBox(height: 8),
    Text(
      'Saved as you type.',
      style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
    ),
    const SizedBox(height: 12),
    if (widget.live)
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: widget.onEnd,
        child: const Text('End consult and sign note'),
      )
    else
      Text(
        'You check and sign the full note after the consult.',
        style: jakarta(12, FontWeight.w600, color: NavidColors.forest),
      ),
  ];

  List<Widget> _vitals(Chart chart) {
    if (chart.vitals.isEmpty) {
      return [
        Text(
          'No readings shared yet.',
          style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
        ),
      ];
    }
    return [
      Row(
        children: [
          for (final (i, v) in chart.vitals.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _VitalTile(vital: v)),
          ],
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Reported by the patient before the consult · ${chart.vitalsWhen}',
        style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
      ),
    ];
  }

  List<Widget> _history(Chart chart) => [
    if (chart.visits.isEmpty && chart.medicines.isEmpty)
      Text(
        'No past consults on Navid.',
        style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
      ),
    for (final v in chart.visits)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 56,
              child: Text(
                v.date,
                style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.summary,
                    style: jakarta(
                      13,
                      FontWeight.w600,
                      color: NavidColors.forest,
                    ),
                  ),
                  Text(
                    v.doctor,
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
      ),
    if (chart.medicines.isNotEmpty) ...[
      const SizedBox(height: 4),
      Text(
        'Medicines',
        style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
      ),
      const SizedBox(height: 4),
      for (final m in chart.medicines)
        Text(
          '${m.name}, ${m.how}',
          style: jakarta(13, FontWeight.w600, color: NavidColors.forest),
        ),
    ],
  ];
}

class _VitalTile extends StatelessWidget {
  const _VitalTile({required this.vital});
  final Vital vital;

  @override
  Widget build(BuildContext context) {
    final v = vital;
    final (bg, fg) = switch (v.level) {
      VitalLevel.normal => (NavidColors.bg, NavidColors.ink),
      VitalLevel.high ||
      VitalLevel.low ||
      VitalLevel.check => (NavidColors.warnSoft, NavidColors.warn),
    };
    final note = switch (v.level) {
      VitalLevel.normal => '',
      VitalLevel.high => ', high',
      VitalLevel.low => ', low',
      VitalLevel.check => ', check soon',
    };
    return Semantics(
      label: '${v.label} ${v.value} ${v.unit}$note',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              v.label,
              style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                v.value,
                style: jakarta(17, FontWeight.w800, color: fg),
              ),
            ),
            Text(
              v.unit,
              style: jakarta(11, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _field({required String labelText, required String hintText}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    alignLabelWithHint: true,
    filled: true,
    fillColor: Colors.white,
    border: b(NavidColors.faint),
    enabledBorder: b(NavidColors.faint),
    focusedBorder: b(NavidColors.forest, 1.5),
  );
}
