import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/common.dart';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Like "Thursday, 27 November".
String dayLabel(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

String _greeting(DateTime d) => d.hour < 12
    ? 'Good morning'
    : d.hour < 17
    ? 'Good afternoon'
    : 'Good evening';

const _limeAvatar = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFD6F5A3), Color(0xFF8ED04A)],
);

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final booking = app.booking;
    final last = app.lastConsult;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: NavidColors.bg,
        body: Stack(
          children: [
            // Soft lime glow in the top-left corner.
            Positioned(
              left: -120,
              top: -140,
              child: IgnorePointer(
                child: Container(
                  width: 360,
                  height: 360,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [Color(0x40B5EA6B), Color(0x00B5EA6B)],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              bottom: false,
              child: app.homeLoading
                  ? const DelayedShow(child: _HomeSkeleton())
                  : Column(
                      children: [
                        if (app.offline) const OfflineBanner(),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                            children: [
                              const _Header(),
                              const SizedBox(height: 22),
                              if (MediaQuery.sizeOf(context).width >= 840) ...[
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    onPressed: () => context.go('/web/home'),
                                    icon: const Icon(
                                      Symbols.desktop_windows_rounded,
                                    ),
                                    label: const Text('Open desktop view'),
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              if (booking == null && last != null) ...[
                                _LastConsultCard(consult: last),
                                const SizedBox(height: 22),
                              ] else if (booking != null || app.isDemo) ...[
                                _NextConsultCard(booking: booking),
                                const SizedBox(height: 22),
                              ] else ...[
                                const _FirstConsult(),
                                const SizedBox(height: 22),
                              ],
                              const _QuickActions(),
                              const SizedBox(height: 14),
                              const _SeeDoctorNow(),
                              const SizedBox(height: 14),
                              const _SearchPill(),
                            ],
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

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          padding: const EdgeInsets.all(2.5),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [NavidColors.lime, Color(0xFF2F6B1C)],
            ),
          ),
          child: Container(
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
            child: Text(
              app.patientInitials,
              style: jakarta(15, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _greeting(DateTime.now()),
                style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
              ),
              Text(
                app.patientFullName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: display(22, FontWeight.w600, color: NavidColors.forest),
              ),
            ],
          ),
        ),
        _RoundButton(
          tooltip: 'Emergency help',
          icon: Symbols.emergency_rounded,
          background: const Color(0xFFFFE3E8),
          foreground: const Color(0xFFA3162F),
          onTap: () => context.push('/emergency'),
        ),
        const SizedBox(width: 8),
        _RoundButton(
          tooltip: 'Notifications',
          icon: Symbols.notifications_rounded,
          background: Colors.white,
          foreground: NavidColors.forest,
          dot: app.unreadCount > 0,
          onTap: () => context.push('/notifications'),
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.dot = false,
  });
  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        elevation: 0,
        shadowColor: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, color: foreground, size: 22),
                if (dot)
                  Positioned(
                    top: 10,
                    right: 11,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: const Color(0xFF5FA82B),
                        shape: BoxShape.circle,
                        border: Border.all(color: background, width: 2),
                      ),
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

/// The dark gradient card used for the next and last consult.
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: NavidColors.heroGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x470C2016),
            blurRadius: 36,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(right: -60, top: -70, child: _ring(200, 0.14)),
          Positioned(right: -20, top: -30, child: _ring(120, 0.1)),
          Padding(padding: const EdgeInsets.all(20), child: child),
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

class _HeroPill extends StatelessWidget {
  const _HeroPill(this.label, {this.pulse = false});
  final String label;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: NavidColors.lime.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) ...[
            const PulseDot(color: NavidColors.lime, size: 7),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jakarta(12, FontWeight.w700, color: NavidColors.lime),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroAvatar extends StatelessWidget {
  const _HeroAvatar(this.initials);
  final String initials;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 60,
      height: 60,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: _limeAvatar,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Text(
        initials,
        style: display(20, FontWeight.w600, color: NavidColors.night),
      ),
    );
  }
}

ButtonStyle _limeButton() => FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(52),
  padding: const EdgeInsets.symmetric(horizontal: 14),
  backgroundColor: NavidColors.lime,
  foregroundColor: NavidColors.night,
  textStyle: jakarta(15, FontWeight.w800),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
);

class _NextConsultCard extends StatelessWidget {
  const _NextConsultCard({required this.booking});
  final Booking? booking;

  @override
  Widget build(BuildContext context) {
    final doctor = booking?.doctor ?? demoDoctors.first;
    final mode = booking?.mode ?? ConsultMode.video;
    final when = booking?.when ?? 'Today · 2:30 PM';
    final startsSoon = booking == null || booking!.isToday;
    final unpaid = booking != null && booking!.payment == null;
    final (
      String primary,
      IconData primaryIcon,
      VoidCallback onPrimary,
    ) = unpaid
        ? (
            'Finish paying',
            Symbols.payments_rounded,
            () => context.push('/pay'),
          )
        : startsSoon
        ? (
            'Join waiting room',
            switch (mode) {
              ConsultMode.video => Symbols.videocam_rounded,
              ConsultMode.audio => Symbols.call_rounded,
              ConsultMode.chat => Symbols.chat_rounded,
            },
            () => context.push(AppScope.read(context).joinRoute),
          )
        : (
            'Add to calendar',
            Symbols.calendar_add_on_rounded,
            () => showDemoNote(context, 'Calendar export is not in the demo.'),
          );
    return _HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: _HeroPill('${mode.label} consult', pulse: startsSoon),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  startsSoon ? 'Starting soon' : 'Upcoming',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(
                    13,
                    FontWeight.w600,
                    color: const Color(0xFFCFE7B5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _HeroAvatar(doctor.initials),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doctor.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: display(21, FontWeight.w600, color: Colors.white),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${doctor.role} · $when',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: const Color(0xFFA9BFAE),
                      ),
                    ),
                  ],
                ),
              ),
              if (booking == null) ...[
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '25',
                      style: display(
                        44,
                        FontWeight.w600,
                        color: NavidColors.lime,
                        height: 1,
                      ),
                    ),
                    Text(
                      'min to go',
                      style: jakarta(
                        12,
                        FontWeight.w600,
                        color: const Color(0xFFA9BFAE),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (!startsSoon && !unpaid) ...[
            const SizedBox(height: 6),
            Text(
              'The waiting room opens 15 minutes before.',
              style: jakarta(
                13,
                FontWeight.w500,
                color: const Color(0xFFCFE7B5),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: _limeButton(),
                  onPressed: onPrimary,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(primaryIcon, size: 20),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          primary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Tooltip(
                message: 'Reschedule',
                child: Material(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => context.push('/manage'),
                    child: const SizedBox(
                      width: 52,
                      height: 52,
                      child: Icon(
                        Symbols.event_repeat_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LastConsultCard extends StatelessWidget {
  const _LastConsultCard({required this.consult});
  final CompletedConsult consult;

  @override
  Widget build(BuildContext context) {
    final doctor = consult.doctor;
    final minutes = (consult.duration.inSeconds / 60).ceil();
    return _HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _HeroPill('Ended'),
              const SizedBox(width: 10),
              Text(
                'Last consult',
                style: jakarta(
                  13,
                  FontWeight.w600,
                  color: const Color(0xFFCFE7B5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _HeroAvatar(doctor.initials),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doctor.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: display(21, FontWeight.w600, color: Colors.white),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${consult.mode.label} · $minutes min',
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: const Color(0xFFA9BFAE),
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
              Expanded(
                flex: 3,
                child: FilledButton(
                  style: _limeButton(),
                  onPressed: () => context.push('/summary'),
                  child: const Text(
                    'View summary',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: Colors.white.withValues(alpha: 0.1),
                    foregroundColor: Colors.white,
                    textStyle: jakarta(15, FontWeight.w700),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  onPressed: () => context.push('/book/${doctor.id}'),
                  child: const Text(
                    'Book again',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final online = AppScope.of(context).doctors
        .where((d) => d.availableNow)
        .length;
    final tiles = [
      _Tile(
        icon: Symbols.videocam_rounded,
        label: 'Video visit',
        sub: '$online doctor${online == 1 ? '' : 's'} online',
        background: NavidColors.forest,
        iconBox: NavidColors.lime,
        iconColor: NavidColors.night,
        labelColor: Colors.white,
        subColor: const Color(0xFFA9BFAE),
        onTap: () => context.go('/doctors?now=1'),
      ),
      _Tile(
        icon: Symbols.chat_rounded,
        label: 'Chat',
        sub: 'Replies in 5 min',
        background: Colors.white,
        iconBox: NavidColors.mint,
        iconColor: const Color(0xFF2F6B1C),
        onTap: () => context.push('/chat'),
      ),
      _Tile(
        icon: Symbols.prescriptions_rounded,
        label: 'Refills',
        sub: '2 due this week',
        background: const Color(0xFFE0F5BE),
        iconBox: Colors.white,
        iconColor: const Color(0xFF2F6B1C),
        subColor: const Color(0xFF35561F),
        onTap: () => context.go('/health?tab=prescriptions'),
      ),
      _Tile(
        icon: Symbols.labs_rounded,
        label: 'Lab results',
        sub: '1 new result',
        background: Colors.white,
        iconBox: NavidColors.mint,
        iconColor: const Color(0xFF2F6B1C),
        dot: true,
        onTap: () => context.go('/health?tab=labs'),
      ),
    ];
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: tiles[0]),
            const SizedBox(width: 12),
            Expanded(child: tiles[1]),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: tiles[2]),
            const SizedBox(width: 12),
            Expanded(child: tiles[3]),
          ],
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.label,
    required this.sub,
    required this.background,
    required this.iconBox,
    required this.iconColor,
    required this.onTap,
    this.labelColor = NavidColors.forest,
    this.subColor = NavidColors.muted,
    this.dot = false,
  });
  final IconData icon;
  final String label;
  final String sub;
  final Color background;
  final Color iconBox;
  final Color iconColor;
  final Color labelColor;
  final Color subColor;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final white = background == Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: white ? NavidColors.cardShadow : null,
      ),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            height: 76,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: iconBox,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(icon, color: iconColor, size: 22),
                    ),
                    if (dot)
                      Positioned(
                        top: -2,
                        right: -2,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: const Color(0xFF5FA82B),
                            shape: BoxShape.circle,
                            border: Border.all(color: background, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(14, FontWeight.w700, color: labelColor),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(11.5, FontWeight.w600, color: subColor),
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
  }
}

class _SeeDoctorNow extends StatelessWidget {
  const _SeeDoctorNow();

  @override
  Widget build(BuildContext context) {
    final online = AppScope.of(context).doctors
        .where((d) => d.availableNow && d.specialty == 'General')
        .length;
    void go() => context.go('/doctors?now=1&specialty=General');
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: go,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  height: 40,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _stackAvatar(
                        0,
                        'KA',
                        _limeAvatar,
                        NavidColors.night,
                        online: true,
                      ),
                      _stackAvatar(
                        26,
                        'SL',
                        const LinearGradient(
                          colors: [Color(0xFFCFE3FF), Color(0xFF7FA8E8)],
                        ),
                        const Color(0xFF15305A),
                      ),
                      _stackAvatar(
                        52,
                        '+8',
                        const LinearGradient(
                          colors: [NavidColors.forest, NavidColors.forest],
                        ),
                        NavidColors.lime,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'See a doctor now',
                        style: display(
                          17,
                          FontWeight.w600,
                          color: NavidColors.forest,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        online > 0
                            ? '$online GP${online == 1 ? '' : 's'} online · avg wait 4 min'
                            : 'No appointment needed',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          12,
                          FontWeight.w600,
                          color: NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Start',
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: NavidColors.forest,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Symbols.arrow_forward_rounded,
                      color: NavidColors.lime,
                      size: 22,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stackAvatar(
    double left,
    String text,
    Gradient gradient,
    Color ink, {
    bool online = false,
  }) => Positioned(
    left: left,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: gradient,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
          ),
          child: Text(text, style: jakarta(12, FontWeight.w800, color: ink)),
        ),
        if (online)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: const Color(0xFF5FA82B),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
      ],
    ),
  );
}

class _SearchPill extends StatelessWidget {
  const _SearchPill();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: () => context.go('/doctors?focus=1'),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: NavidColors.line),
          ),
          child: Row(
            children: [
              const Icon(Symbols.search_rounded, color: NavidColors.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Search doctors or symptoms',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(14, FontWeight.w500, color: NavidColors.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Home while the first consult check is running: grey blocks in the same
/// shape as the real page, so nothing jumps when data lands.
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading your home',
    container: true,
    child: ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        const Row(
          children: [
            SkeletonBox(width: 48, height: 48, radius: 28),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.4,
                    child: SkeletonBox(height: 12),
                  ),
                  SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: 0.65,
                    child: SkeletonBox(height: 18),
                  ),
                ],
              ),
            ),
            SkeletonBox(width: 48, height: 48, radius: 16),
          ],
        ),
        const SizedBox(height: 24),
        const SkeletonBox(height: 188, radius: 28),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 4; i++)
              const Column(
                children: [
                  SkeletonBox(width: 64, height: 64, radius: 26),
                  SizedBox(height: 8),
                  SkeletonBox(width: 48, height: 10),
                ],
              ),
          ],
        ),
        const SizedBox(height: 24),
        const FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: 0.45,
          child: SkeletonBox(height: 16),
        ),
        for (var i = 0; i < 2; i++) ...[
          const SizedBox(height: 24),
          const Row(
            children: [
              SkeletonBox(width: 52, height: 52, radius: 16),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: 0.7,
                      child: SkeletonBox(height: 14),
                    ),
                    SizedBox(height: 8),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: 0.45,
                      child: SkeletonBox(height: 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

/// First-time patient with no consults: what Navid is, why to trust it,
/// and one next step.
class _FirstConsult extends StatelessWidget {
  const _FirstConsult();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const EmptyState(
        icon: Symbols.event_upcoming_rounded,
        title: 'No consults booked yet',
        body:
            'Talk to a licensed doctor by video, audio or chat. Most patients '
            'are seen within 15 minutes.',
      ),
      const SizedBox(height: 20),
      const InfoRows(
        rows: [
          InfoRow(
            icon: Symbols.verified_user_rounded,
            title: 'MDCN-verified doctors',
            subtitle: 'Every doctor is licence-checked',
          ),
          InfoRow(
            icon: Symbols.lock_rounded,
            title: 'Private and encrypted',
            subtitle: 'Only your care team sees your records',
          ),
        ],
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () => context.push('/triage'),
        child: const Text('Find a doctor'),
      ),
      TextButton(
        onPressed: () => context.push('/soon/How Navid works'),
        child: const Text('How Navid works'),
      ),
    ],
  );
}
