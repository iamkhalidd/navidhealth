import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/live.dart' as live;
import '../../app/state.dart';
import '../../data/demo_data.dart';
import 'doctor_web_shell.dart';

/// Monday of the demo "this week". Today is Wednesday 25 November.
final _demoMonday = DateTime(2026, 11, 23);
const _demoToday = 2;

/// The grid shows at least 9 AM to 5 PM, wider if bookings fall outside.
const _firstHour = 9;
const _lastHour = 17;
const _rowHeight = 44.0;

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class _Event {
  const _Event({
    required this.day,
    required this.start,
    required this.patientId,
    required this.mode,
    required this.reason,
    this.consultId,
    this.priority = false,
    this.minutes = 30,
    this.who,
  });

  /// 0 = Monday.
  final int day;

  /// Minutes after midnight.
  final int start;
  final int minutes;
  final String patientId;
  final ConsultMode mode;
  final String reason;
  final String? consultId;
  final bool priority;

  /// Live bookings carry the patient; demo ones look it up.
  final Patient? who;

  Patient get patient => who ?? patientById(patientId);
  String get id => consultId ?? '$day-$start-$patientId';
}

/// "2:30 PM" → minutes after midnight.
int _parseTime(String t) {
  final m = RegExp(r'(\d+):(\d+)\s*(AM|PM)').firstMatch(t)!;
  var h = int.parse(m[1]!) % 12;
  if (m[3] == 'PM') h += 12;
  return h * 60 + int.parse(m[2]!);
}

String _clock(int minutes) {
  final h = minutes ~/ 60;
  final m = (minutes % 60).toString().padLeft(2, '0');
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$m ${h < 12 ? 'AM' : 'PM'}';
}

/// Made-up bookings on the other days of this week.
const _otherDays = [
  _Event(
    day: 0,
    start: 10 * 60,
    patientId: 'musa',
    mode: ConsultMode.video,
    reason: 'Blood pressure review',
  ),
  _Event(
    day: 0,
    start: 11 * 60 + 30,
    patientId: 'halima',
    mode: ConsultMode.chat,
    reason: 'Questions about new tablets',
  ),
  _Event(
    day: 1,
    start: 9 * 60 + 30,
    patientId: 'bola',
    mode: ConsultMode.audio,
    reason: 'Swollen ankles check-in',
  ),
  _Event(
    day: 1,
    start: 14 * 60,
    patientId: 'chinedu',
    mode: ConsultMode.video,
    reason: 'Medicine review',
  ),
  _Event(
    day: 3,
    start: 10 * 60,
    patientId: 'amara',
    mode: ConsultMode.video,
    reason: 'Follow-up after today’s consult',
  ),
  _Event(
    day: 3,
    start: 15 * 60,
    patientId: 'halima',
    mode: ConsultMode.audio,
    reason: 'Fainted twice this week',
    minutes: 60,
    priority: true,
  ),
  _Event(
    day: 4,
    start: 11 * 60,
    patientId: 'chinedu',
    mode: ConsultMode.chat,
    reason: 'Home BP readings',
  ),
];

({Color fill, Color border}) _colors(_Event e) {
  if (e.priority) {
    return (fill: const Color(0xFFFFE3E8), border: const Color(0xFFE5334F));
  }
  if (e.mode == ConsultMode.video) {
    return (fill: const Color(0xFFE0F5BE), border: const Color(0xFF2F6B1C));
  }
  return (fill: const Color(0xFFE8F4E1), border: const Color(0xFF1F4A12));
}

String _tag(_Event e) => e.priority
    ? 'Priority · review before consult'
    : e.mode == ConsultMode.chat
    ? 'Patient will message first'
    : e.mode == ConsultMode.video
    ? 'Video link sent to patient'
    : 'Patient will be called';

/// Week calendar of booked consults with a detail panel.
class WebScheduleScreen extends StatefulWidget {
  const WebScheduleScreen({super.key});

  @override
  State<WebScheduleScreen> createState() => _WebScheduleScreenState();
}

class _WebScheduleScreenState extends State<WebScheduleScreen> {
  int _week = 0;
  String? _sel;
  late final bool _demo = AppScope.read(context).isDemo;

  /// Monday of this week and today's index (0 = Monday), Lagos time.
  late final DateTime _thisMonday;
  late final int _todayIndex;
  late int _day;

  @override
  void initState() {
    super.initState();
    if (_demo) {
      _thisMonday = _demoMonday;
      _todayIndex = _demoToday;
    } else {
      final now = live.wat(DateTime.now());
      _todayIndex = now.weekday - 1;
      _thisMonday = DateTime(now.year, now.month, now.day - _todayIndex);
      _load();
    }
    _day = _todayIndex;
  }

  void _load() {
    final app = AppScope.read(context);
    if (app.scheduleFor(_week) == null) app.loadSchedule(_week);
  }

  void _goWeek(int week) {
    setState(() {
      _week = week;
      _sel = null;
    });
    if (!_demo) _load();
  }

  List<_Event> _events(DoctorState s) {
    final List<_Event> all;
    if (_demo) {
      if (_week != 0) return const [];
      all = [
        ..._otherDays,
        for (final c in s.consults)
          _Event(
            day: _todayIndex,
            start: _parseTime(c.time),
            patientId: c.patient.id,
            mode: c.mode,
            reason: c.reason,
            consultId: c.id,
            priority: c.flag != null,
          ),
      ];
    } else {
      all = [
        for (final c in s.scheduleFor(_week)?.consults ?? const [])
          if (live.consultFrom(c) case final k)
            _Event(
              day: live.wat(c.start).weekday - 1,
              start: live.wat(c.start).hour * 60 + live.wat(c.start).minute,
              minutes: c.end.difference(c.start).inMinutes.clamp(15, 240),
              patientId: k.patient.id,
              who: k.patient,
              mode: k.mode,
              reason: k.reason,
              consultId: c.id,
              priority: k.flag != null,
            ),
      ];
    }
    return all..sort(
      (a, b) => (a.day * 1440 + a.start).compareTo(b.day * 1440 + b.start),
    );
  }

  String _range() {
    final mon = _thisMonday.add(Duration(days: 7 * _week));
    final sun = mon.add(const Duration(days: 6));
    final end = '${sun.day} ${_months[sun.month - 1]} ${sun.year}';
    if (mon.month == sun.month) return '${mon.day} – $end';
    return '${mon.day} ${_months[mon.month - 1]} – $end';
  }

  void _open(_Event e) {
    final id = e.consultId;
    if (id == null) {
      showDemoNote(
        context,
        'The consult opens on the day. ${e.patient.firstName} is booked for '
        '${_dayShort[e.day]} ${_clock(e.start)}.',
      );
      return;
    }
    // Only today's consults can be opened; the rest open on the day.
    final today = AppScope.read(context).consults
        .where((c) => c.id == id)
        .firstOrNull;
    if (today == null) {
      showDemoNote(
        context,
        'The consult opens on the day. ${e.patient.firstName} is booked for '
        '${_dayShort[e.day]} ${_clock(e.start)}.',
      );
      return;
    }
    switch (today.status) {
      case ConsultStatus.waiting || ConsultStatus.upcoming:
        context.go('/d/consult/$id');
      case ConsultStatus.noteToSign || ConsultStatus.done:
        context.push('/d/consult/$id/note');
      case ConsultStatus.noShow:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final events = _events(state);
    final sel = events.where((e) => e.id == _sel).firstOrNull;
    final daysOn = state.profile.days;

    return WebFrame(
      page: WebPage.schedule,
      title: 'Schedule',
      subtitle: '${_range()} · ${events.length} consults · WAT',
      actions: [
        IconButton(
          tooltip: 'Previous week',
          onPressed: () => _goWeek(_week - 1),
          icon: const Icon(Symbols.chevron_left_rounded),
        ),
        OutlinedButton(
          onPressed: _week == 0 ? null : () => _goWeek(0),
          child: const Text('This week'),
        ),
        IconButton(
          tooltip: 'Next week',
          onPressed: () => _goWeek(_week + 1),
          icon: const Icon(Symbols.chevron_right_rounded),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => context.go('/d/web/settings'),
          icon: const Icon(Symbols.schedule_rounded, size: 18),
          label: const Text('Edit hours'),
        ),
      ],
      builder: (context, wide) {
        if (!_demo && state.scheduleFor(_week) == null) {
          final error = state.scheduleError(_week);
          return Center(
            child: error == null
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        error,
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.danger,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => state.loadSchedule(_week),
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
          );
        }
        final side = _SidePanel(
          event: sel,
          onOpen: sel == null ? null : () => _open(sel),
        );
        if (!wide) {
          return _DayList(
            monday: _thisMonday,
            day: _day,
            week: _week,
            events: events,
            daysOn: daysOn,
            selectedId: _sel,
            onDay: (d) => setState(() => _day = d),
            onPick: (e) => setState(() => _sel = e.id == _sel ? null : e.id),
            detail: sel == null ? null : side,
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _WeekGrid(
                monday: _thisMonday,
                todayIndex: _todayIndex,
                week: _week,
                events: events,
                daysOn: daysOn,
                selectedId: _sel,
                onPick: (e) => setState(() => _sel = e.id),
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(width: 300, child: SingleChildScrollView(child: side)),
          ],
        );
      },
    );
  }
}

class _WeekGrid extends StatelessWidget {
  const _WeekGrid({
    required this.monday,
    required this.todayIndex,
    required this.week,
    required this.events,
    required this.daysOn,
    required this.selectedId,
    required this.onPick,
  });
  final DateTime monday;
  final int todayIndex;
  final int week;
  final List<_Event> events;
  final List<bool> daysOn;
  final String? selectedId;
  final ValueChanged<_Event> onPick;

  @override
  Widget build(BuildContext context) {
    final mon = monday.add(Duration(days: 7 * week));
    var firstHour = _firstHour;
    var lastHour = _lastHour;
    for (final e in events) {
      if (e.start ~/ 60 < firstHour) firstHour = e.start ~/ 60;
      final end = ((e.start + e.minutes) / 60).ceil();
      if (end > lastHour) lastHour = end.clamp(0, 24);
    }
    final rows = (lastHour - firstHour) * 2;
    final gridHeight = rows * _rowHeight;

    Widget dayHeader(int d) {
      final date = mon.add(Duration(days: d));
      final today = week == 0 && d == todayIndex;
      return Expanded(
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: today ? NavidColors.mint : null,
            border: const Border(left: BorderSide(color: NavidColors.line)),
          ),
          child: Text(
            '${_dayShort[d]} ${date.day}',
            style: jakarta(
              13,
              today ? FontWeight.w600 : FontWeight.w600,
              color: today ? NavidColors.forest : NavidColors.ink,
            ),
          ),
        ),
      );
    }

    Widget dayColumn(int d) {
      final today = week == 0 && d == todayIndex;
      final off = !daysOn[d];
      return Expanded(
        child: Container(
          decoration: BoxDecoration(
            color: today
                ? NavidColors.mint.withValues(alpha: 0.35)
                : off
                ? NavidColors.surfaceAlt
                : Colors.white,
            border: const Border(left: BorderSide(color: NavidColors.line)),
          ),
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                for (var r = 1; r < rows; r++)
                  Positioned(
                    top: r * _rowHeight,
                    left: 0,
                    right: 0,
                    child: Container(
                      height: 1,
                      color: r.isEven
                          ? NavidColors.line
                          : NavidColors.line.withValues(alpha: 0.4),
                    ),
                  ),
                for (final e in events.where((e) => e.day == d))
                  Positioned(
                    top: (e.start - firstHour * 60) / 30 * _rowHeight + 2,
                    left: 4,
                    width: box.maxWidth - 8,
                    height: e.minutes / 30 * _rowHeight - 4,
                    child: _EventBlock(
                      event: e,
                      selected: e.id == selectedId,
                      onTap: () => onPick(e),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return WebPane(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 64),
              for (var d = 0; d < 7; d++) dayHeader(d),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              child: SizedBox(
                height: gridHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 64,
                      child: Stack(
                        children: [
                          for (var r = 0; r < rows; r += 2)
                            Positioned(
                              top: r * _rowHeight + 4,
                              right: 8,
                              child: Text(
                                _clock((firstHour * 60) + r * 30)
                                    .replaceFirst(':00', ''),
                                style: jakarta(
                                  11,
                                  FontWeight.w600,
                                  color: NavidColors.muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    for (var d = 0; d < 7; d++) dayColumn(d),
                  ],
                ),
              ),
            ),
          ),
          if (events.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'No consults booked this week yet.',
                textAlign: TextAlign.center,
                style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _EventBlock extends StatelessWidget {
  const _EventBlock({
    required this.event,
    required this.selected,
    required this.onTap,
  });
  final _Event event;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = _colors(event);
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${event.patient.name}, ${_dayShort[event.day]} '
          '${_clock(event.start)}, ${event.mode.label}'
          '${event.priority ? ', priority' : ''}',
      excludeSemantics: true,
      child: Material(
        color: c.fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: c.border, width: selected ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.patient.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(12, FontWeight.w600, color: NavidColors.ink),
                ),
                Text(
                  '${_clock(event.start)} · ${event.mode.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(10, FontWeight.w600, color: c.border),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({required this.event, required this.onOpen});
  final _Event? event;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final e = event;
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              k,
              style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
            ),
          ),
        ],
      ),
    );

    final key = WebPane(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Key',
            style: jakarta(14, FontWeight.w600, color: NavidColors.forest),
          ),
          const SizedBox(height: 10),
          for (final (label, fill, border) in const [
            ('Video', Color(0xFFE0F5BE), Color(0xFF2F6B1C)),
            ('Audio or chat', Color(0xFFE8F4E1), Color(0xFF1F4A12)),
            ('Priority', Color(0xFFFFE3E8), Color(0xFFE5334F)),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Container(
                    width: 18,
                    height: 14,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: border),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: jakarta(12, FontWeight.w600, color: NavidColors.ink),
                  ),
                ],
              ),
            ),
          Text(
            'Shaded days are off in your hours.',
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WebPane(
          child: e == null
              ? Text(
                  'Pick a consult to see who it is and why they booked.',
                  style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        InitialsAvatar(e.patient.initials, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.patient.name,
                                style: jakarta(
                                  16,
                                  FontWeight.w600,
                                  color: NavidColors.forest,
                                ),
                              ),
                              Text(
                                '${e.patient.age} · ${e.patient.sex}',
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
                    const SizedBox(height: 14),
                    row(
                      'When',
                      '${_dayShort[e.day]} ${_clock(e.start)} – '
                          '${_clock(e.start + e.minutes)}',
                    ),
                    row('Type', e.mode.label),
                    row('Reason', e.reason),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: e.priority
                            ? NavidColors.dangerSoft
                            : NavidColors.limeSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _tag(e),
                        style: jakarta(
                          12,
                          FontWeight.w600,
                          color: e.priority
                              ? NavidColors.danger
                              : NavidColors.forest,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: onOpen,
                            child: const Text('Open consult'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () =>
                              context.push('/d/patient/${e.patientId}'),
                          child: const Text('Chart'),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        key,
      ],
    );
  }
}

/// Phone and tablet: pick a day, see its consults as a list.
class _DayList extends StatelessWidget {
  const _DayList({
    required this.monday,
    required this.day,
    required this.week,
    required this.events,
    required this.daysOn,
    required this.selectedId,
    required this.onDay,
    required this.onPick,
    required this.detail,
  });
  final DateTime monday;
  final int day;
  final int week;
  final List<_Event> events;
  final List<bool> daysOn;
  final String? selectedId;
  final ValueChanged<int> onDay;
  final ValueChanged<_Event> onPick;
  final Widget? detail;

  @override
  Widget build(BuildContext context) {
    final mon = monday.add(Duration(days: 7 * week));
    final today = events.where((e) => e.day == day).toList();
    return ListView(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var d = 0; d < 7; d++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    showCheckmark: false,
                    selected: d == day,
                    label: Text(
                      '${_dayShort[d]} ${mon.add(Duration(days: d)).day}',
                    ),
                    onSelected: (_) => onDay(d),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (today.isEmpty)
          WebPane(
            child: Text(
              daysOn[day] ? 'No consults booked.' : 'Day off.',
              style: jakarta(14, FontWeight.w600, color: NavidColors.muted),
            ),
          ),
        for (final e in today) ...[
          SizedBox(
            height: 56,
            child: _EventBlock(
              event: e,
              selected: e.id == selectedId,
              onTap: () => onPick(e),
            ),
          ),
          if (e.id == selectedId && detail != null) ...[
            const SizedBox(height: 8),
            detail!,
          ],
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
