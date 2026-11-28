import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart' show ConsultModeLabel;
import '../../data/from_api.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

const healthTabs = ['prescriptions', 'labs', 'visits'];

/// The Health tab: readings, prescriptions, lab results and past visits.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key, this.tab});

  /// One of [healthTabs]. Defaults to prescriptions.
  final String? tab;

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (!app.isDemo) Future.microtask(app.loadHealth);
  }

  @override
  Widget build(BuildContext context) {
    final demo = AppScope.of(context).isDemo;
    final tab = widget.tab;
    final index = healthTabs.indexOf(tab ?? '');
    return DefaultTabController(
      length: 3,
      initialIndex: index < 0 ? 0 : index,
      child: Scaffold(
        backgroundColor: NavidColors.bg,
        body: SafeArea(
          bottom: false,
          child: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'My health',
                                style: display(
                                  30,
                                  FontWeight.w700,
                                  color: NavidColors.night,
                                ),
                              ),
                            ),
                            Tooltip(
                              message: 'Share my records',
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  boxShadow: NavidColors.cardShadow,
                                ),
                                child: TextButton.icon(
                                  onPressed: () => showDemoNote(
                                    context,
                                    'Sharing is not in the demo.',
                                  ),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    backgroundColor: Colors.white,
                                    foregroundColor: NavidColors.night,
                                    textStyle: jakarta(13, FontWeight.w800),
                                    shape: const StadiumBorder(),
                                  ),
                                  icon: const Icon(
                                    Symbols.ios_share_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Share'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      demo ? const _Vitals(_demoVitals) : const _LiveVitals(),
                    ],
                  ),
                ),
              ),
              SliverPersistentHeader(pinned: true, delegate: _TabsHeader()),
            ],
            body: TabBarView(
              children: demo
                  ? const [_Prescriptions(), _Labs(), _Visits()]
                  : const [_LivePrescriptions(), _LiveLabs(), _LiveVisits()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Three-way segmented switch: a soft track with a white thumb.
class _TabsHeader extends SliverPersistentHeaderDelegate {
  @override
  double get minExtent => 60;
  @override
  double get maxExtent => 60;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    return Container(
      height: maxExtent,
      color: NavidColors.bg,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: const Color(0xFFE4EADD),
          borderRadius: BorderRadius.circular(26),
        ),
        child: TabBar(
          dividerColor: Colors.transparent,
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            boxShadow: const [
              BoxShadow(
                color: Color(0x140C2016),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          labelColor: NavidColors.night,
          unselectedLabelColor: const Color(0xFF4B5B4F),
          labelStyle: jakarta(13, FontWeight.w800),
          unselectedLabelStyle: jakarta(13, FontWeight.w600),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashBorderRadius: BorderRadius.circular(22),
          tabs: const [
            Tab(text: 'Prescriptions', height: 40),
            Tab(text: 'Labs', height: 40),
            Tab(text: 'Visits', height: 40),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _TabsHeader oldDelegate) => false;
}

typedef _Reading = (IconData, String, String, String, String);

const _demoVitals = <_Reading>[
  (Symbols.blood_pressure_rounded, 'Blood pressure', '128/84', 'mmHg', 'today'),
  (Symbols.favorite_rounded, 'Heart rate', '76', 'bpm', 'today'),
  (Symbols.monitor_weight_rounded, 'Weight', '68', 'kg', '2 Nov'),
];

/// First reading as a dark hero with a trend line, the next two as tiles.
class _Vitals extends StatelessWidget {
  const _Vitals(this.readings);
  final List<_Reading> readings;

  @override
  Widget build(BuildContext context) {
    final (_, label, value, unit, at) = readings.first;
    final rest = readings.skip(1).take(2).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: '$label $value $unit, $at',
          excludeSemantics: true,
          child: Container(
            constraints: const BoxConstraints(minHeight: 118),
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            decoration: BoxDecoration(
              gradient: NavidColors.heroGradient,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x400C2016),
                  blurRadius: 32,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$label · $at',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          12,
                          FontWeight.w700,
                          color: NavidColors.limeSoft,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          value,
                          style: display(
                            40,
                            FontWeight.w700,
                            color: Colors.white,
                            height: 1,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        unit,
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: NavidColors.limeSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(
                  width: 150,
                  height: 76,
                  child: CustomPaint(painter: _TrendPainter()),
                ),
              ],
            ),
          ),
        ),
        if (rest.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (i, r) in rest.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _VitalTile(reading: r, lime: i == 0),
                ),
              ],
              if (rest.length == 1) const Expanded(child: SizedBox()),
            ],
          ),
        ],
      ],
    );
  }
}

class _VitalTile extends StatelessWidget {
  const _VitalTile({required this.reading, required this.lime});
  final _Reading reading;
  final bool lime;

  @override
  Widget build(BuildContext context) {
    final (icon, label, value, unit, at) = reading;
    // Short units sit with the number ("68 kg"); long ones go below.
    final inline = unit == 'kg' || unit == '%' || unit == '°C';
    return Semantics(
      container: true,
      label: '$label $value $unit, $at',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: lime ? NavidColors.mintStrong : Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: lime ? null : NavidColors.cardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: lime ? Colors.white : NavidColors.mint,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                icon,
                fill: 1,
                size: 22,
                color: const Color(0xFF2F6B1C),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      inline ? '$value $unit' : value,
                      style: display(
                        22,
                        FontWeight.w700,
                        color: NavidColors.night,
                      ),
                    ),
                  ),
                  Text(
                    inline ? at : '$unit · $at',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(
                      12,
                      FontWeight.w600,
                      color: lime
                          ? const Color(0xFF35561F)
                          : const Color(0xFF4B5B4F),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The small lime trend line in the vitals hero.
class _TrendPainter extends CustomPainter {
  const _TrendPainter();

  static const _pts = [
    Offset(4, 50),
    Offset(29, 38),
    Offset(54, 46),
    Offset(79, 28),
    Offset(104, 36),
    Offset(129, 20),
    Offset(146, 24),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 150, size.height / 76);
    final line = Path()..moveTo(_pts.first.dx, _pts.first.dy);
    for (final p in _pts.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    final fill = Path.from(line)
      ..lineTo(146, 76)
      ..lineTo(4, 76)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x59B5EA6B), Color(0x00B5EA6B)],
        ).createShader(const Rect.fromLTWH(0, 0, 150, 76)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = NavidColors.lime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final end = _pts.last;
    canvas.drawCircle(end, 6, Paint()..color = NavidColors.lime);
    canvas.drawCircle(
      end,
      11,
      Paint()
        ..color = const Color(0x59B5EA6B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// White rounded card used across the demo tabs.
class _HCard extends StatelessWidget {
  const _HCard({required this.child, this.onTap, this.padding});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: padding ?? const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _MedIcon extends StatelessWidget {
  const _MedIcon({this.strong = false});
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: strong ? NavidColors.mintStrong : NavidColors.mint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Icon(
        Symbols.medication_rounded,
        fill: 1,
        size: 22,
        color: Color(0xFF2F6B1C),
      ),
    );
  }
}

TextStyle get _itemTitle =>
    jakarta(15, FontWeight.w800, color: NavidColors.night);
TextStyle get _itemSub =>
    jakarta(12, FontWeight.w500, color: const Color(0xFF4B5B4F));

ButtonStyle _darkPill() => FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(48),
  backgroundColor: NavidColors.forest,
  foregroundColor: Colors.white,
  textStyle: jakarta(14, FontWeight.w800),
  shape: const StadiumBorder(),
);

class _Prescriptions extends StatelessWidget {
  const _Prescriptions();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _HCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _MedIcon(strong: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Amlodipine 5 mg', style: _itemTitle),
                        const SizedBox(height: 2),
                        Text(
                          '1 tablet daily, morning · Dr. T. Bello',
                          style: _itemSub,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Supply left',
                      style: jakarta(
                        12,
                        FontWeight.w700,
                        color: const Color(0xFF4B5B4F),
                      ),
                    ),
                  ),
                  Text(
                    '6 of 30 days',
                    style: jakarta(
                      12,
                      FontWeight.w700,
                      color: NavidColors.night,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const _SupplyBar(value: 6 / 30),
              const SizedBox(height: 12),
              FilledButton(
                style: _darkPill(),
                onPressed: () => showDemoNote(
                  context,
                  'Refill request sent to Dr. Bello (demo).',
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Request refill'),
                    SizedBox(width: 8),
                    Icon(
                      Symbols.arrow_forward_rounded,
                      size: 18,
                      color: NavidColors.lime,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _HCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          onTap: () {},
          child: Row(
            children: [
              const _MedIcon(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Atorvastatin 20 mg', style: _itemTitle),
                    const SizedBox(height: 2),
                    Text('1 tablet at night · 22 days left', style: _itemSub),
                  ],
                ),
              ),
              const Icon(
                Symbols.chevron_right_rounded,
                color: Color(0xFF4B5B4F),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SupplyBar extends StatelessWidget {
  const _SupplyBar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 8,
      decoration: BoxDecoration(
        color: NavidColors.mint,
        borderRadius: BorderRadius.circular(4),
      ),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: value.clamp(0.0, 1.0),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: const LinearGradient(
              colors: [Color(0xFF5FA82B), NavidColors.lime],
            ),
          ),
        ),
      ),
    );
  }
}

class _Labs extends StatelessWidget {
  const _Labs();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: NavidColors.heroGradient,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: NavidColors.lime,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Action needed',
                  style: jakarta(11, FontWeight.w800, color: NavidColors.night),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'ECG + lipid panel',
                style: display(20, FontWeight.w700, color: Colors.white),
              ),
              const SizedBox(height: 2),
              Text(
                'Requested by Dr. T. Bello today · fasting 10 hrs',
                style: jakarta(
                  12,
                  FontWeight.w500,
                  color: NavidColors.limeSoft,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: NavidColors.lime,
                  foregroundColor: NavidColors.night,
                  textStyle: jakarta(14, FontWeight.w800),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => showDemoNote(
                  context,
                  'Lab booking is not connected in the demo.',
                ),
                child: const Text('Book a lab near me'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _HCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Full blood count', style: _itemTitle),
                    const SizedBox(height: 2),
                    Text('12 Oct · all in range', style: _itemSub),
                  ],
                ),
              ),
              const Tag('Normal'),
            ],
          ),
        ),
      ],
    );
  }
}

class _Visits extends StatelessWidget {
  const _Visits();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        for (final (date, who, note, summary) in const [
          (
            'Today · Video · 18 min',
            'Dr. Tunde Bello · Cardiology',
            'Suspected stable angina. ECG and lipids ordered; review in 1 week.',
            true,
          ),
          (
            '12 Oct · Chat',
            'Dr. Kemi Adeyemi · General practice',
            'Routine check. Blood pressure follow-up advised.',
            false,
          ),
        ]) ...[
          _HCard(
            onTap: summary
                ? () => context.push('/summary')
                : () => context.push('/chat'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  date,
                  style: jakarta(
                    12,
                    FontWeight.w700,
                    color: const Color(0xFF2F6B1C),
                  ),
                ),
                const SizedBox(height: 4),
                Text(who, style: _itemTitle),
                const SizedBox(height: 4),
                Text(
                  note,
                  style: jakarta(
                    13,
                    FontWeight.w500,
                    color: const Color(0xFF4B5B4F),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

// ---------- live ----------

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

const _vitalOrder = [
  'blood_pressure',
  'heart_rate',
  'weight',
  'glucose',
  'temperature',
  'spo2',
];

_Reading _reading(Vital v) {
  final (icon, label) = switch (v.kind) {
    'blood_pressure' => (Symbols.blood_pressure_rounded, 'Blood pressure'),
    'heart_rate' => (Symbols.favorite_rounded, 'Heart rate'),
    'weight' => (Symbols.monitor_weight_rounded, 'Weight'),
    'glucose' => (Symbols.water_drop_rounded, 'Blood sugar'),
    'temperature' => (Symbols.thermostat_rounded, 'Temperature'),
    'spo2' => (Symbols.spo2_rounded, 'Oxygen'),
    _ => (Symbols.monitor_heart_rounded, v.kind),
  };
  final value2 = v.value2;
  final value = value2 == null
      ? _num(v.value)
      : '${_num(v.value)}/${_num(value2)}';
  return (icon, label, value, v.unit, dayOrToday(v.measuredAt));
}

class _LiveVitals extends StatelessWidget {
  const _LiveVitals();

  @override
  Widget build(BuildContext context) {
    final latest = [...?AppScope.of(context).chart?.latest]
      ..sort((a, b) {
        int rank(Vital v) {
          final i = _vitalOrder.indexOf(v.kind);
          return i < 0 ? 99 : i;
        }

        return rank(a).compareTo(rank(b));
      });
    if (latest.isEmpty) {
      return const NoteBox(
        tone: NoteTone.plain,
        icon: Symbols.monitor_heart_rounded,
        text: 'No readings yet. Your doctor adds them during a consult.',
      );
    }
    return _Vitals([for (final v in latest.take(3)) _reading(v)]);
  }
}

/// Spinner, error or [child], for one live tab.
class _LiveTab extends StatelessWidget {
  const _LiveTab({required this.ready, required this.children});
  final bool ready;
  final List<Widget> Function() children;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (!ready) {
      final error = app.healthError;
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          if (error != null && !app.healthLoading)
            NoteBox(
              tone: NoteTone.warn,
              icon: Symbols.wifi_off_rounded,
              text: error,
              action: TextButton(
                onPressed: app.loadHealth,
                child: const Text('Try again'),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.only(top: 32),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: children(),
    );
  }
}

Widget _empty(BuildContext context, IconData icon, String title, String body) {
  final text = Theme.of(context).textTheme;
  return Padding(
    padding: const EdgeInsets.only(top: 32),
    child: Column(
      children: [
        Icon(icon, size: 40, color: NavidColors.faint),
        const SizedBox(height: 12),
        Text(title, style: text.titleMedium),
        const SizedBox(height: 4),
        Text(body, textAlign: TextAlign.center, style: text.bodySmall),
      ],
    ),
  );
}

class _LivePrescriptions extends StatelessWidget {
  const _LivePrescriptions();

  Future<void> _toggle(BuildContext context, TodayMed m, bool taken) async {
    try {
      await AppScope.read(context).setMedTaken(m, taken);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final meds = AppScope.of(context).meds;
    final text = Theme.of(context).textTheme;
    return _LiveTab(
      ready: meds != null,
      children: () => [
        if (meds!.isEmpty)
          _empty(
            context,
            Symbols.pill_rounded,
            'No medicines right now',
            'When a doctor prescribes something, it shows here.',
          ),
        for (final m in meds) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const IconBadge(Symbols.pill_rounded),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.drugName, style: text.titleMedium),
                            Text(
                              [
                                m.dose,
                                m.frequency,
                                m.doctorName,
                              ].where((p) => p.isNotEmpty).join(' · '),
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Supply left',
                          style: jakarta(
                            13,
                            FontWeight.w600,
                            color: NavidColors.muted,
                          ),
                        ),
                      ),
                      Text(
                        '${m.daysLeft} of ${m.days} days',
                        style: jakarta(
                          13,
                          FontWeight.w600,
                          color: m.daysLeft <= 7
                              ? NavidColors.warn
                              : NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: m.days == 0 ? 0 : m.daysLeft / m.days,
                      minHeight: 8,
                      color: m.daysLeft <= 7
                          ? NavidColors.warn
                          : NavidColors.green,
                      backgroundColor: NavidColors.surfaceAlt,
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: m.taken,
                    activeColor: NavidColors.green,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (v) => _toggle(context, m, v ?? false),
                    title: Text(
                      'Taken today',
                      style: jakarta(
                        14,
                        FontWeight.w600,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _LiveLabs extends StatelessWidget {
  const _LiveLabs();

  @override
  Widget build(BuildContext context) {
    final orders = AppScope.of(context).labOrders;
    final text = Theme.of(context).textTheme;
    return _LiveTab(
      ready: orders != null,
      children: () => [
        if (orders!.isEmpty)
          _empty(
            context,
            Symbols.labs_rounded,
            'No lab tests',
            'Tests your doctor orders and their results show here.',
          ),
        for (final o in orders) ...[
          if (o.status == 'ordered')
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: NavidColors.warnSoft,
                borderRadius: BorderRadius.circular(NavidRadius.card),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tag(
                    o.urgent ? 'Urgent' : 'Action needed',
                    icon: Symbols.priority_high_rounded,
                    tone: TagTone.warn,
                  ),
                  const SizedBox(height: 10),
                  Text(o.tests.join(' + '), style: text.titleMedium),
                  Text(
                    [
                      'Requested by ${o.doctorName} ${dayOrToday(o.createdAt)}',
                      if (o.fasting) 'fasting needed',
                    ].join(' · '),
                    style: text.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Show code ${o.code} at ${o.labName}'
                    '${o.labArea.isEmpty ? '' : ', ${o.labArea}'}.',
                    style: jakarta(
                      14,
                      FontWeight.w600,
                      color: NavidColors.forest,
                    ),
                  ),
                ],
              ),
            )
          else
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                leading: const IconBadge(Symbols.labs_rounded),
                title: Text(o.tests.join(', '), style: text.titleMedium),
                subtitle: Text(
                  o.isReady
                      ? [
                          shortDay(o.releasedAt ?? o.createdAt),
                          ?o.summary,
                          ?o.doctorComment,
                        ].join(' · ')
                      : 'Results are in. ${o.doctorName} is reading them.',
                  style: text.bodySmall,
                ),
                trailing: !o.isReady
                    ? const Tag('With doctor')
                    : o.abnormal || o.critical
                    ? const Tag('Check', tone: TagTone.warn)
                    : const Tag('Normal'),
              ),
            ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _LiveVisits extends StatelessWidget {
  const _LiveVisits();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final visits = app.pastVisits;
    final text = Theme.of(context).textTheme;
    return _LiveTab(
      ready: visits != null,
      children: () => [
        if (visits!.isEmpty)
          _empty(
            context,
            Symbols.history_rounded,
            'No visits yet',
            'Your past consults and their notes show here.',
          ),
        for (final c in visits) ...[
          Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: c.status == 'completed' || c.status == 'note_to_sign'
                  ? () {
                      app.viewVisit(c);
                      context.push('/summary');
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${shortDay(c.start)} · '
                      '${modeFromApi(c.mode)?.label ?? c.mode}',
                      style: jakarta(
                        12,
                        FontWeight.w600,
                        color: NavidColors.green,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${c.doctor.title} ${c.doctor.fullName} · '
                      '${c.doctor.specialty}',
                      style: text.titleMedium,
                    ),
                    if (c.reason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        c.reason,
                        style: jakarta(
                          14,
                          FontWeight.w500,
                          color: NavidColors.ink,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
