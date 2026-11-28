import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';

/// The doctor's home: who is next, what needs signing, and today's list.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  /// Demo: pretend nothing is booked today.
  bool _demoEmpty = false;

  Timer? _poll;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (app.isDemo) return;
    Future.microtask(app.loadToday);
    // The inbox badge and lab alert live here too.
    Future.microtask(app.loadInbox);
    // Patients join the waiting room on their own: keep the list fresh.
    _poll = Timer.periodic(app.pollEvery, (_) {
      app.loadToday();
      app.loadInbox();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final next = app.next;
    final notes = app.notesToSign;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: NavidColors.bg,
        body: Column(
          children: [
            // Keeps the status bar forest-coloured while the list scrolls under it.
            Container(
              color: NavidColors.forest,
              height: MediaQuery.paddingOf(context).top,
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: _body(context, app, next, notes),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    DoctorState app,
    Consult? next,
    List<Consult> notes,
  ) {
    final waiting = app.consults
        .where((c) => c.status == ConsultStatus.waiting)
        .length;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(
          online: app.online,
          day: app.dayLabel,
          name: app.doctorFullName,
          stats: [
            _Stat(value: '$waiting', label: 'Waiting now', accent: true),
            _Stat(value: '${app.consults.length}', label: 'Booked today'),
            _Stat(value: '${notes.length}', label: 'Notes to sign'),
          ],
        ),
        if (!app.online) const _OfflineBanner(),
        if (app.saveError case final e?) _ErrorBanner(text: e),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (MediaQuery.sizeOf(context).width >= 1024) ...[
                OutlinedButton.icon(
                  onPressed: () => context.push('/d/console'),
                  icon: const Icon(Symbols.desktop_windows_rounded),
                  label: const Text('Open consult console'),
                ),
                const SizedBox(height: 14),
              ],
              for (final c in notes) ...[
                _Alert(
                  icon: Symbols.edit_note_rounded,
                  warn: true,
                  title: 'Sign the note for ${c.patient.firstName}',
                  body: '${c.time} consult · ${c.reason}',
                  action: 'Sign note',
                  onTap: () => context.push('/d/consult/${c.id}/note'),
                ),
                const SizedBox(height: 10),
              ],
              if (app.labsToReview > 0) ...[
                _Alert(
                  icon: Symbols.lab_profile_rounded,
                  title: app.labsToReview == 1
                      ? '1 lab result to review'
                      : '${app.labsToReview} lab results to review',
                  body: 'New results came in for your patients.',
                  action: 'Open inbox',
                  onTap: () => context.go('/d/inbox?tab=requests'),
                ),
                const SizedBox(height: 10),
              ],
              if (next != null) ...[
                const SizedBox(height: 4),
                const _Title('Next up'),
                const SizedBox(height: 10),
                _NextCard(consult: next),
                const SizedBox(height: 14),
              ],
              const SizedBox(height: 4),
              const _Title("Today's list"),
              const SizedBox(height: 10),
              if (!app.isDemo && !app.todayLoaded)
                app.todayError == null
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : _LoadError(text: app.todayError!, onRetry: app.loadToday)
              else if (app.consults.isEmpty || _demoEmpty)
                _EmptyDay(
                  online: app.online,
                  onOnline: () => AppScope.read(context).setOnline(true),
                  onAvailability: () => context.go('/d/profile'),
                )
              else
                _TodayList(consults: app.consults),
              if (app.isDemo && app.consults.isNotEmpty)
                Align(
                  child: TextButton(
                    onPressed: () => setState(() => _demoEmpty = !_demoEmpty),
                    child: Text(
                      _demoEmpty
                          ? 'Demo: show my consults'
                          : 'Demo: show an empty day',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: display(20, FontWeight.w700, color: NavidColors.night),
      ),
    ),
  );
}

const _cardShadow = [
  BoxShadow(color: Color(0x0D0C2016), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(color: Color(0x0F0C2016), blurRadius: 20, offset: Offset(0, 8)),
];

/// Soft two-tone gradients for patient initials, picked by patient id.
const _tints = [
  [Color(0xFFCFE9F2), Color(0xFF7DB9CF)],
  [Color(0xFFF7E3C4), Color(0xFFE5B67A)],
  [Color(0xFFD6F5A3), Color(0xFF8ED04A)],
  [Color(0xFFF2D4E0), Color(0xFFD38BA8)],
  [Color(0xFFE0DBF5), Color(0xFFA79BD8)],
];

List<Color> _tintFor(Patient p) =>
    _tints[p.id.codeUnits.fold(0, (a, b) => a + b) % _tints.length];

class _Header extends StatelessWidget {
  const _Header({
    required this.online,
    required this.day,
    required this.name,
    required this.stats,
  });
  final bool online;
  final String day;
  final String name;
  final List<Widget> stats;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .replaceFirst(RegExp(r'^(Dr\.?|Prof\.?)\s+'), '')
        .split(' ')
        .where((p) => p.isNotEmpty)
        .map((p) => p[0])
        .take(2)
        .join();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: NavidColors.heroGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
        boxShadow: [
          BoxShadow(
            color: Color(0x380C2016),
            blurRadius: 36,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(right: -90, top: -90, child: _ring(260, 0.2)),
          Positioned(right: -50, top: -50, child: _ring(180, 0.28)),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ExcludeSemantics(
                        child: Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFD6F5A3), Color(0xFF8ED04A)],
                            ),
                          ),
                          child: Text(
                            initials,
                            style: display(
                              18,
                              FontWeight.w800,
                              color: NavidColors.night,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              day,
                              style: jakarta(
                                13,
                                FontWeight.w500,
                                color: NavidColors.limeSoft,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Semantics(
                              header: true,
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: display(
                                  22,
                                  FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      for (var i = 0; i < stats.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: stats[i]),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: online
                        ? NavidColors.lime
                        : Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(22),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      value: online,
                      onChanged: AppScope.read(context).setOnline,
                      activeThumbColor: NavidColors.lime,
                      activeTrackColor: NavidColors.night,
                      inactiveThumbColor: NavidColors.limeSoft,
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                      contentPadding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
                      title: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: online
                                  ? NavidColors.night
                                  : NavidColors.limeSoft,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              online
                                  ? 'Taking consults'
                                  : 'Not taking consults',
                              style: jakarta(
                                15,
                                FontWeight.w800,
                                color: online
                                    ? NavidColors.night
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: Text(
                          online
                              ? 'Patients can book you for today.'
                              : 'Booked consults still go ahead.',
                          style: jakarta(
                            12,
                            FontWeight.w600,
                            color: online
                                ? const Color(0xFF2F5A1C)
                                : NavidColors.limeSoft,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ring(double size, double alpha) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: NavidColors.lime.withValues(alpha: alpha)),
      ),
    ),
  );
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: NavidColors.warnSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const Icon(Symbols.pause_circle_rounded, color: NavidColors.warn),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "You're hidden from new same-day bookings.",
              style: jakarta(13, FontWeight.w600, color: NavidColors.warn),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: NavidColors.dangerSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            const Icon(Symbols.error_rounded, color: NavidColors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                "Didn't save. $text",
                style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Couldn't load today's list. $text",
          style: jakarta(14, FontWeight.w500, color: NavidColors.muted),
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.accent = false});
  final String value;
  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$value $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: display(
                32,
                FontWeight.w800,
                color: accent ? NavidColors.lime : Colors.white,
              ).copyWith(height: 1),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jakarta(12, FontWeight.w600, color: NavidColors.limeSoft),
            ),
          ],
        ),
      ),
    );
  }
}

class _Alert extends StatelessWidget {
  const _Alert({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.onTap,
    this.warn = false,
  });

  final IconData icon;
  final bool warn;
  final String title;
  final String body;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = warn ? NavidColors.warnSoft : NavidColors.mint;
    final fg = warn ? NavidColors.warn : NavidColors.greenDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: _cardShadow,
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(icon, color: fg, fill: 1),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: jakarta(
                          14,
                          FontWeight.w800,
                          color: NavidColors.night,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: const Color(0xFF4B5B4F),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    action,
                    textAlign: TextAlign.end,
                    style: jakarta(12, FontWeight.w800, color: fg),
                  ),
                ),
                Icon(Symbols.chevron_right_rounded, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NextCard extends StatelessWidget {
  const _NextCard({required this.consult});
  final Consult consult;

  @override
  Widget build(BuildContext context) {
    final p = consult.patient;
    final waiting = consult.status == ConsultStatus.waiting;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFF5FA82B), width: 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A0C2016),
            blurRadius: 30,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: NavidColors.mintStrong,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (waiting)
                        const PulseDot(color: Color(0xFF5FA82B), size: 7)
                      else
                        const Icon(
                          Symbols.schedule_rounded,
                          size: 14,
                          fill: 1,
                          color: NavidColors.greenDark,
                        ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          waiting ? 'In waiting room' : 'At ${consult.time}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(
                            12,
                            FontWeight.w800,
                            color: NavidColors.greenDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              _ModeLabel(mode: consult.mode),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _Initials(patient: p, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: jakarta(
                        17,
                        FontWeight.w800,
                        color: NavidColors.night,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (p.ageSex.isNotEmpty) p.ageSex,
                        consult.time,
                      ].join(' · '),
                      style: jakarta(
                        13,
                        FontWeight.w600,
                        color: const Color(0xFF4B5B4F),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '"${consult.reason}"',
            style: jakarta(14, FontWeight.w500, color: NavidColors.night),
          ),
          if (p.allergies.isNotEmpty) ...[
            const SizedBox(height: 10),
            _InfoRow(
              icon: Symbols.warning_rounded,
              color: NavidColors.danger,
              bg: NavidColors.dangerSoft,
              text: 'Allergy: ${p.allergies.join(', ')}',
            ),
          ],
          if (consult.flag != null) ...[
            const SizedBox(height: 8),
            _InfoRow(
              icon: Symbols.flag_rounded,
              color: NavidColors.warn,
              bg: NavidColors.warnSoft,
              text: 'Safety check: ${consult.flag}',
            ),
          ],
          const SizedBox(height: 16),
          Flex(
            // Big text: stack the two buttons instead of squeezing them.
            direction: MediaQuery.textScalerOf(context).scale(10) > 14
                ? Axis.vertical
                : Axis.horizontal,
            crossAxisAlignment: MediaQuery.textScalerOf(context).scale(10) > 14
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
            children: [
              Flexible(
                fit: FlexFit.tight,
                flex: MediaQuery.textScalerOf(context).scale(10) > 14 ? 0 : 1,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: NavidColors.forest,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: jakarta(15, FontWeight.w800),
                  ),
                  // Wide screens open the three-pane console.
                  onPressed: () => context.push(
                    MediaQuery.sizeOf(context).width >= 1024
                        ? '/d/consult/${consult.id}'
                        : '/d/consult/${consult.id}/call',
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _modeIcon(consult.mode),
                        size: 20,
                        fill: 1,
                        color: NavidColors.lime,
                      ),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          'Start consult',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10, height: 10),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  backgroundColor: NavidColors.mint,
                  foregroundColor: NavidColors.night,
                  shape: const StadiumBorder(),
                  textStyle: jakarta(15, FontWeight.w800),
                ),
                onPressed: () => context.push('/d/patient/${p.id}'),
                child: const Text('Open chart'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.color,
    required this.bg,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final Color bg;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color, fill: 1),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: jakarta(13, FontWeight.w600, color: NavidColors.night),
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayList extends StatelessWidget {
  const _TodayList({required this.consults});
  final List<Consult> consults;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < consults.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _ListRow(consult: consults[i]),
        ],
      ],
    );
  }
}

class _ListRow extends StatelessWidget {
  const _ListRow({required this.consult});
  final Consult consult;

  @override
  Widget build(BuildContext context) {
    final finished =
        consult.status == ConsultStatus.done ||
        consult.status == ConsultStatus.noteToSign ||
        consult.status == ConsultStatus.noShow;
    final pill = switch (consult.status) {
      ConsultStatus.done => _pill(
        'Done',
        const Color(0xFFEBEFE6),
        const Color(0xFF4B5B4F),
      ),
      ConsultStatus.noShow => _pill(
        'No-show',
        const Color(0xFFEBEFE6),
        const Color(0xFF4B5B4F),
      ),
      ConsultStatus.noteToSign => _pill(
        'Sign note',
        NavidColors.warnSoft,
        NavidColors.warn,
      ),
      ConsultStatus.waiting => _pill(
        'Waiting',
        NavidColors.mintStrong,
        NavidColors.greenDark,
      ),
      ConsultStatus.upcoming => null,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: _cardShadow,
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => context.push('/d/patient/${consult.patient.id}'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                _Initials(patient: consult.patient, size: 44, dim: finished),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        consult.patient.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          14,
                          FontWeight.w800,
                          color: finished
                              ? NavidColors.muted
                              : NavidColors.night,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${consult.reason} · ${consult.mode.label.toLowerCase()} · ${consult.time}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: const Color(0xFF4B5B4F),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (pill != null)
                  Flexible(child: pill)
                else
                  Tooltip(
                    message: consult.mode.label,
                    child: Icon(
                      _modeIcon(consult.mode),
                      size: 20,
                      color: NavidColors.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) => Container(
    constraints: const BoxConstraints(minHeight: 26),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(13),
    ),
    child: Text(text, style: jakarta(12, FontWeight.w800, color: fg)),
  );
}

class _ModeLabel extends StatelessWidget {
  const _ModeLabel({required this.mode});
  final ConsultMode mode;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(_modeIcon(mode), size: 18, color: NavidColors.night),
        const SizedBox(width: 4),
        Text(
          mode.label,
          style: jakarta(12, FontWeight.w800, color: NavidColors.night),
        ),
      ],
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({
    required this.patient,
    required this.size,
    this.dim = false,
  });
  final Patient patient;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final tint = _tintFor(patient);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.38),
          color: dim ? NavidColors.surfaceAlt : null,
          gradient: dim
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: tint,
                ),
        ),
        child: Text(
          patient.initials,
          style: display(
            size * 0.33,
            FontWeight.w800,
            color: dim ? NavidColors.muted : NavidColors.night,
          ),
        ),
      ),
    );
  }
}

IconData _modeIcon(ConsultMode mode) => switch (mode) {
  ConsultMode.video => Symbols.videocam_rounded,
  ConsultMode.audio => Symbols.call_rounded,
  ConsultMode.chat => Symbols.chat_rounded,
};

/// Nothing booked today: point at the queue and the doctor's hours.
class _EmptyDay extends StatelessWidget {
  const _EmptyDay({
    required this.online,
    required this.onOnline,
    required this.onAvailability,
  });

  final bool online;
  final VoidCallback onOnline;
  final VoidCallback onAvailability;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EmptyState(
          icon: Symbols.event_available_rounded,
          title: 'No consults booked today',
          body: online
              ? 'You’re online. New patients from the queue come to you '
                    'as they arrive.'
              : 'Patients are waiting for a GP right now. Go online to '
                    'take them from the queue.',
        ),
        const SizedBox(height: 16),
        if (!online) ...[
          FilledButton(onPressed: onOnline, child: const Text('Go online')),
          const SizedBox(height: 4),
        ],
        TextButton(
          onPressed: onAvailability,
          child: const Text('Edit availability'),
        ),
      ],
    ),
  );
}
