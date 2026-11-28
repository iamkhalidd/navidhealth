import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart' show showDemoNote;
import '../../widgets/states.dart';

class FindDoctorScreen extends StatefulWidget {
  const FindDoctorScreen({
    super.key,
    this.initialSpecialty,
    this.initialAvailableNow = false,
    this.focusSearch = false,
  });

  final String? initialSpecialty;
  final bool initialAvailableNow;
  final bool focusSearch;

  @override
  State<FindDoctorScreen> createState() => _FindDoctorScreenState();
}

class _FindDoctorScreenState extends State<FindDoctorScreen> {
  final _search = TextEditingController();
  late bool _availableNow = widget.initialAvailableNow;
  late String? _specialty = specialties.contains(widget.initialSpecialty)
      ? widget.initialSpecialty
      : null;
  bool _videoOnly = false;

  @override
  void initState() {
    super.initState();
    // Live mode: fetch the directory the first time (no-op in demo mode).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).loadDoctors();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The specialty a symptom in the search box points to, e.g. "chest" → Cardiology.
  String? get _suggested {
    final q = _search.text.toLowerCase();
    for (final e in symptomHints.entries) {
      if (q.contains(e.key)) return e.value;
    }
    return null;
  }

  List<Doctor> get _results {
    final q = _search.text.trim().toLowerCase();
    final suggested = _suggested;
    return AppScope.of(context).doctors.where((d) {
      if (_availableNow && !d.availableNow) return false;
      if (_specialty != null && d.specialty != _specialty) return false;
      if (_videoOnly && !d.modes.contains(ConsultMode.video)) return false;
      if (q.isEmpty) return true;
      if (suggested != null) return d.specialty == suggested;
      return d.name.toLowerCase().contains(q) ||
          d.role.toLowerCase().contains(q) ||
          d.specialty.toLowerCase().contains(q);
    }).toList()..sort((a, b) {
      if (a.availableNow != b.availableNow) return a.availableNow ? -1 : 1;
      return b.rating.compareTo(a.rating);
    });
  }

  void _clearAll() => setState(() {
    _search.clear();
    _availableNow = false;
    _specialty = null;
    _videoOnly = false;
  });

  @override
  Widget build(BuildContext context) {
    final results = _results;
    final app = AppScope.of(context);
    // Live mode, before the first list arrives.
    final waiting =
        app.offline ||
        app.doctors.isEmpty && (app.doctorsLoading || app.doctorsError != null);
    final suggested = _suggested;
    final mentionsChest = _search.text.toLowerCase().contains('chest');
    final canPop = context.canPop();
    return Scaffold(
      backgroundColor: NavidColors.bg,
      body: Stack(
        children: [
          Positioned(
            right: -120,
            top: -150,
            child: IgnorePointer(
              child: Container(
                width: 340,
                height: 340,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x57B5EA6B), Color(0x00B5EA6B)],
                    stops: [0, 0.7],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Row(
                    children: [
                      if (canPop) ...[
                        _CircleIcon(
                          tooltip: 'Back',
                          icon: Symbols.arrow_back_rounded,
                          onTap: () => context.pop(),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          'Find a doctor',
                          style: display(
                            28,
                            FontWeight.w700,
                            color: NavidColors.night,
                          ),
                        ),
                      ),
                      _CircleIcon(
                        tooltip: 'Clear filters',
                        icon: Symbols.tune_rounded,
                        dark: true,
                        onTap: _clearAll,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: _SearchField(
                    controller: _search,
                    autofocus: widget.focusSearch,
                    onChanged: () => setState(() {}),
                  ),
                ),
                SizedBox(
                  height: 62,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    children: [
                      _Pill(
                        label: 'Available now',
                        dot: true,
                        selected: _availableNow,
                        onSelected: (v) => setState(() => _availableNow = v),
                      ),
                      const SizedBox(width: 8),
                      _Pill(
                        label: 'Video',
                        icon: Symbols.videocam_rounded,
                        selected: _videoOnly,
                        onSelected: (v) => setState(() => _videoOnly = v),
                      ),
                      for (final s in specialties) ...[
                        const SizedBox(width: 8),
                        _Pill(
                          label: s,
                          icon: _specialtyIcons[s],
                          selected: _specialty == s,
                          onSelected: (v) =>
                              setState(() => _specialty = v ? s : null),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      if (suggested != null) ...[
                        _SuggestNote(
                          specialty: suggested,
                          urgent: mentionsChest,
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (!waiting) ...[
                        Text(
                          '${results.length} doctor${results.length == 1 ? '' : 's'}',
                          style: jakarta(
                            12,
                            FontWeight.w600,
                            color: NavidColors.muted,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (waiting && app.doctorsLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (app.offline && app.doctorsError == null)
                        NoInternet(
                          onRetry: () {
                            if (app.isDemo) {
                              app.setOffline(false);
                            } else {
                              app.loadDoctors(force: true);
                            }
                          },
                        )
                      else if (waiting)
                        _LoadError(
                          message: app.doctorsError!,
                          onRetry: () => app.loadDoctors(force: true),
                        )
                      else if (results.isEmpty &&
                          _availableNow &&
                          _search.text.trim().isEmpty)
                        _AllBusy(
                          specialty: _specialty,
                          onLater: () => setState(() => _availableNow = false),
                        )
                      else if (results.isEmpty)
                        _EmptyResults(
                          query: _search.text,
                          onClear: _clearAll,
                          onPick: (s) => setState(() {
                            _search.clear();
                            _videoOnly = false;
                            _specialty = s;
                          }),
                          onNextGp: () => setState(() {
                            _search.clear();
                            _videoOnly = false;
                            _specialty = 'General';
                            _availableNow = true;
                          }),
                        )
                      else
                        for (final (i, d) in results.indexed) ...[
                          _DoctorCard(doctor: d, tint: i),
                          const SizedBox(height: 12),
                        ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _specialtyIcons = {
  'General': Symbols.stethoscope_rounded,
  'Cardiology': Symbols.cardiology_rounded,
  'Dermatology': Symbols.dermatology_rounded,
  'Pediatrics': Symbols.pediatrics_rounded,
};

const _softShadow = [
  BoxShadow(color: Color(0x0F0C2016), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(color: Color(0x0F0C2016), blurRadius: 16, offset: Offset(0, 6)),
];

class _CircleIcon extends StatelessWidget {
  const _CircleIcon({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.dark = false,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: dark ? null : _softShadow,
        ),
        child: Material(
          color: dark ? NavidColors.forest : Colors.white,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(
                icon,
                size: dark ? 20 : 22,
                color: dark ? NavidColors.lime : NavidColors.night,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.autofocus,
    required this.onChanged,
  });
  final TextEditingController controller;
  final bool autofocus;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final active = controller.text.isNotEmpty;
    return Container(
      height: 54,
      padding: const EdgeInsets.only(left: 18, right: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(27),
        border: Border.all(
          color: active ? const Color(0xFF5FA82B) : NavidColors.line,
          width: active ? 2 : 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0C2016),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(
            Symbols.search_rounded,
            size: 22,
            color: active ? const Color(0xFF2F6B1C) : NavidColors.muted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: autofocus,
              textInputAction: TextInputAction.search,
              onChanged: (_) => onChanged(),
              style: jakarta(15, FontWeight.w700, color: NavidColors.night),
              decoration: InputDecoration(
                hintText: 'Search doctors or symptoms',
                hintStyle: jakarta(
                  15,
                  FontWeight.w500,
                  color: NavidColors.muted,
                ),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isCollapsed: true,
              ),
            ),
          ),
          if (active)
            IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Symbols.close_rounded, size: 20),
              onPressed: () {
                controller.clear();
                onChanged();
              },
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
    this.dot = false,
  });
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final IconData? icon;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : NavidColors.night;
    return FilterChip(
      showCheckmark: false,
      selected: selected,
      onSelected: onSelected,
      backgroundColor: Colors.white,
      selectedColor: NavidColors.forest,
      shape: StadiumBorder(
        side: selected
            ? BorderSide.none
            : const BorderSide(color: Color(0xFFDCE3D6)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      labelStyle: jakarta(
        13,
        selected ? FontWeight.w700 : FontWeight.w600,
        color: fg,
      ),
      avatar: dot
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? NavidColors.lime : const Color(0xFF5FA82B),
              ),
            )
          : icon == null
          ? null
          : Icon(icon, size: 16, color: selected ? NavidColors.lime : fg),
      label: Text(label),
    );
  }
}

class _SuggestNote extends StatelessWidget {
  const _SuggestNote({required this.specialty, required this.urgent});
  final String specialty;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          urgent ? Symbols.emergency_rounded : Symbols.lightbulb_rounded,
          fill: 1,
          color: urgent ? const Color(0xFFA3162F) : NavidColors.green,
          size: 16,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            urgent
                ? 'Suggested for chest pain: $specialty. If the pain is severe, call emergency services.'
                : 'Suggested: $specialty doctors for what you described.',
            style: jakarta(
              12,
              FontWeight.w500,
              color: const Color(0xFF4B5B4F),
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

const _avatarTints = [
  [Color(0xFFD6F5A3), Color(0xFF8ED04A)],
  [Color(0xFFCFE9F2), Color(0xFF7DB9CF)],
  [Color(0xFFF7E3C4), Color(0xFFE5B67A)],
];

class _DoctorCard extends StatelessWidget {
  const _DoctorCard({required this.doctor, required this.tint});
  final Doctor doctor;
  final int tint;

  @override
  Widget build(BuildContext context) {
    void open() => context.push('/triage?doctor=${doctor.id}');
    final colors = _avatarTints[tint % _avatarTints.length];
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
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 60,
                      height: 60,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: colors,
                              ),
                            ),
                            child: Text(
                              doctor.initials,
                              style: display(
                                20,
                                FontWeight.w700,
                                color: NavidColors.night,
                              ),
                            ),
                          ),
                          if (doctor.availableNow)
                            Positioned(
                              right: -3,
                              bottom: -3,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF5FA82B),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 3,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            doctor.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(
                              17,
                              FontWeight.w800,
                              color: NavidColors.night,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${doctor.role} · ${doctor.years} yrs',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(
                              13,
                              FontWeight.w500,
                              color: const Color(0xFF4B5B4F),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4D6),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Symbols.star_rounded,
                            fill: 1,
                            size: 16,
                            color: Color(0xFFE0A100),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            doctor.rating.toStringAsFixed(1),
                            semanticsLabel: 'Rated ${doctor.rating} of 5',
                            style: jakarta(
                              13,
                              FontWeight.w800,
                              color: const Color(0xFF6B4A00),
                            ),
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (doctor.availableNow)
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xFF5FA82B),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Available now',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: jakarta(
                                      13,
                                      FontWeight.w800,
                                      color: const Color(0xFF2F6B1C),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(
                              'Next: ${doctor.nextSlot}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: jakarta(
                                13,
                                FontWeight.w800,
                                color: NavidColors.night,
                              ),
                            ),
                          const SizedBox(height: 2),
                          Text(
                            '${doctor.reviews} reviews',
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: const Color(0xFF4B5B4F),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Flexible so the label wraps on small screens and big
                    // text instead of pushing the row off the card.
                    Flexible(
                      child: doctor.availableNow
                          ? FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(88, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                ),
                                backgroundColor: NavidColors.forest,
                                foregroundColor: Colors.white,
                                textStyle: jakarta(14, FontWeight.w800),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: open,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Book · ${naira(consultFee(doctor, ConsultMode.video))}',
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    Symbols.arrow_forward_rounded,
                                    size: 18,
                                    color: NavidColors.lime,
                                  ),
                                ],
                              ),
                            )
                          : FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(88, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                ),
                                backgroundColor: NavidColors.mint,
                                foregroundColor: NavidColors.night,
                                textStyle: jakarta(14, FontWeight.w800),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: open,
                              child: const Text('Schedule'),
                            ),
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
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          const Icon(
            Symbols.cloud_off_rounded,
            size: 48,
            color: NavidColors.faint,
          ),
          const SizedBox(height: 12),
          Text(
            "Couldn't load doctors",
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _EmptyResults extends StatelessWidget {
  const _EmptyResults({
    required this.query,
    required this.onClear,
    required this.onPick,
    required this.onNextGp,
  });
  final String query;
  final VoidCallback onClear;
  final ValueChanged<String> onPick;
  final VoidCallback onNextGp;

  @override
  Widget build(BuildContext context) {
    final q = query.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          EmptyState(
            icon: Symbols.search_off_rounded,
            title: 'No doctors match',
            body: q.isEmpty
                ? 'No one fits these filters right now. Try fewer filters '
                      'or a broader term.'
                : [
                    const TextSpan(text: 'Nobody matches “'),
                    TextSpan(
                      text: q,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: NavidColors.ink,
                      ),
                    ),
                    const TextSpan(
                      text:
                          '” right now. Try a broader term or let a GP '
                          'help first.',
                    ),
                  ],
            children: [
              for (final (label, value) in const [
                ('Dermatology', 'Dermatology'),
                ('Paediatrics', 'Pediatrics'),
                ('Any GP', 'General'),
              ])
                ActionChip(label: Text(label), onPressed: () => onPick(value)),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: onNextGp,
            child: const Text('See next available GP'),
          ),
          const SizedBox(height: 4),
          TextButton(onPressed: onClear, child: const Text('Clear filters')),
        ],
      ),
    );
  }
}

/// Nobody in the chosen specialty is free right now: offer the queue,
/// a text when someone frees up, or a later time.
class _AllBusy extends StatelessWidget {
  const _AllBusy({required this.specialty, required this.onLater});
  final String? specialty;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final who = switch (specialty) {
      null || 'General' => 'GPs',
      'Cardiology' => 'cardiologists',
      'Dermatology' => 'dermatologists',
      'Pediatrics' => 'paediatricians',
      final s => '$s doctors',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmptyState(
            icon: Symbols.hourglass_top_rounded,
            tone: EmptyTone.warn,
            title: 'All $who are busy right now',
            body:
                'The next one should be free in about 35 minutes. Join the '
                'queue and we’ll bring you in as soon as they are.',
            children: const [
              StatusPill(
                icon: Symbols.schedule_rounded,
                label: 'About 35 min wait',
              ),
            ],
          ),
          const SizedBox(height: 20),
          InfoRows(
            rows: [
              InfoRow(
                icon: Symbols.sms_rounded,
                title: 'Text me when a doctor is free',
                subtitle: 'Leave the app, we’ll send an SMS',
                onTap: () => showDemoNote(
                  context,
                  'We’ll text you when a doctor is free.',
                ),
              ),
              InfoRow(
                icon: Symbols.event_rounded,
                title: 'Book a time later today',
                subtitle: 'Pick a slot and skip the wait',
                onTap: onLater,
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => showDemoNote(
              context,
              'You’re in the queue. We’ll bring you in when a doctor is free.',
            ),
            child: const Text('Join the queue · about 35 min'),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: NavidColors.danger),
            onPressed: () => context.push('/emergency'),
            icon: const Icon(Symbols.emergency_rounded, size: 18),
            label: const Text('Can’t wait? Get emergency help'),
          ),
        ],
      ),
    );
  }
}
