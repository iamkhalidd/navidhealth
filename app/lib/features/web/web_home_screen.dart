import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart' show showDemoNote;

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../data/messages_data.dart';
import 'patient_web_frame.dart';

/// Patient home on desktop (W-P-Home).
class WebHomeScreen extends StatelessWidget {
  const WebHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => PatientWebFrame(
    page: PatientWebPage.home,
    showSearch: true,
    builder: (context, wide) => LayoutBuilder(
      builder: (context, box) {
        final twoCol = box.maxWidth >= 1100;
        final pad = wide ? 40.0 : 16.0;
        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: const [
            _Greeting(),
            SizedBox(height: 24),
            _NextConsult(),
            SizedBox(height: 24),
            _Actions(),
            SizedBox(height: 24),
            _OnlineDoctors(),
          ],
        );
        const side = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Vitals(),
            SizedBox(height: 16),
            _Meds(),
            SizedBox(height: 16),
            _LabDue(),
          ],
        );
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: pad, vertical: 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1360),
              child: twoCol
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: main),
                        const SizedBox(width: 24),
                        const SizedBox(width: 340, child: side),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [main, const SizedBox(height: 24), side],
                    ),
            ),
          ),
        );
      },
    ),
  );
}

class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Wednesday, 25 November',
        style: jakarta(14, FontWeight.w600, color: NavidColors.muted),
      ),
      const SizedBox(height: 4),
      Semantics(
        header: true,
        child: Text(
          AppScope.of(context).patientFullName,
          style: jakarta(30, FontWeight.w600, color: NavidColors.forest),
        ),
      ),
    ],
  );
}

class _NextConsult extends StatelessWidget {
  const _NextConsult();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final booking = app.booking;
    final last = app.lastConsult;

    // After a consult with nothing new booked, show the last one instead.
    if (booking == null && last != null) {
      return _DarkCard(
        initials: last.doctor.initials,
        eyebrow: 'Last consult · ${last.when}',
        title: '${last.doctor.name} · ${last.doctor.role}',
        sub: '${last.mode.label} · Notes and prescriptions are ready',
        buttons: [
          ('View summary', true, () => context.push('/summary')),
          ('Book again', false, () => context.push('/book/${last.doctor.id}')),
        ],
      );
    }

    // Same demo consult as the phone Home when nothing is booked.
    final doctor = booking?.doctor ?? demoDoctors.first;
    final mode = booking?.mode ?? ConsultMode.video;
    final when = booking?.when ?? 'Today, 2:30 PM';
    final reason = booking?.reason ?? 'Follow-up on chest tightness';
    final today = booking == null || booking.isToday;
    final unpaid = booking != null && booking.payment == null;
    return _DarkCard(
      initials: doctor.initials,
      eyebrow: today ? 'NEXT CONSULT · STARTS IN 25 MIN' : 'NEXT CONSULT',
      title: '${doctor.name} · ${doctor.role}',
      sub: '$when WAT · ${mode.label} · $reason',
      buttons: [
        if (unpaid)
          ('Finish paying', true, () => context.push('/pay'))
        else if (today)
          (
            'Join waiting room',
            true,
            () => context.push(AppScope.read(context).joinRoute),
          )
        else
          (
            'Add to calendar',
            true,
            () => showDemoNote(context, 'Calendar export is not in the demo.'),
          ),
        ('Reschedule', false, () => context.push('/manage')),
      ],
    );
  }
}

class _DarkCard extends StatelessWidget {
  const _DarkCard({
    required this.initials,
    required this.eyebrow,
    required this.title,
    required this.sub,
    required this.buttons,
  });

  final String initials;
  final String eyebrow;
  final String title;
  final String sub;
  final List<(String, bool, VoidCallback)> buttons;

  @override
  Widget build(BuildContext context) => WebCard(
    color: NavidColors.forest,
    bordered: false,
    padding: const EdgeInsets.all(24),
    child: Wrap(
      spacing: 20,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        InitialsBox(initials, size: 64, color: NavidColors.lime),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 240, maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: jakarta(12, FontWeight.w600, color: NavidColors.lime),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                style: jakarta(20, FontWeight.w600, color: Colors.white),
              ),
              const SizedBox(height: 4),
              Text(
                sub,
                style: jakarta(
                  14,
                  FontWeight.w500,
                  color: NavidColors.limeSoft,
                ),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (label, primary, onTap) in buttons)
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: primary
                      ? NavidColors.lime
                      : NavidColors.forest2,
                  foregroundColor: primary ? NavidColors.forest : Colors.white,
                ),
                onPressed: onTap,
                child: Text(label),
              ),
          ],
        ),
      ],
    ),
  );
}

class _Actions extends StatelessWidget {
  const _Actions();

  @override
  Widget build(BuildContext context) {
    final unread = AppScope.of(context).unreadMessages;
    final items = [
      (
        Symbols.videocam_rounded,
        NavidColors.lime,
        NavidColors.forest,
        'Video visit',
        'See a doctor now',
        '/doctors?now=1',
      ),
      (
        Symbols.chat_rounded,
        NavidColors.mintStrong,
        NavidColors.green,
        'Chat',
        unread == 0
            ? 'No unread messages'
            : '$unread unread message${unread == 1 ? '' : 's'}',
        '/web/messages',
      ),
      (
        Symbols.medication_rounded,
        NavidColors.mint,
        NavidColors.greenDark,
        'Refills',
        '1 due this week',
        '/health?tab=prescriptions',
      ),
      (
        Symbols.science_rounded,
        NavidColors.mint,
        NavidColors.forest,
        'Lab results',
        'Full blood count ready',
        '/health?tab=labs',
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final cols = (box.maxWidth / 194).floor().clamp(1, 4);
        final w = (box.maxWidth - 14 * (cols - 1)) / cols;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            for (final (icon, bg, fg, label, sub, route) in items)
              SizedBox(
                width: w,
                child: Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: NavidColors.line),
                  ),
                  child: InkWell(
                    customBorder: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    onTap: () => context.go(route),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(icon, color: fg, size: 22),
                          ),
                          const SizedBox(height: 12),
                          Text(label, style: jakarta(15, FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                            sub,
                            style: jakarta(
                              13,
                              FontWeight.w500,
                              color: NavidColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _OnlineDoctors extends StatelessWidget {
  const _OnlineDoctors();

  @override
  Widget build(BuildContext context) {
    final online = AppScope.of(context).doctors
        .where((d) => d.availableNow)
        .take(3)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Doctors online now',
                  style: jakarta(
                    18,
                    FontWeight.w600,
                    color: NavidColors.forest,
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () => context.go('/doctors?now=1'),
              child: const Text('See all'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final cols = (box.maxWidth / 254).floor().clamp(1, 3);
            final w = (box.maxWidth - 14 * (cols - 1)) / cols;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (final d in online)
                  SizedBox(
                    width: w,
                    child: WebCard(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          InitialsBox(d.initials, online: true),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  d.name,
                                  style: jakarta(14, FontWeight.w600),
                                ),
                                Text(
                                  '${d.role} · ${d.rating}',
                                  style: jakarta(
                                    12,
                                    FontWeight.w500,
                                    color: NavidColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Semantics(
                            label: 'Book ${d.name}',
                            button: true,
                            excludeSemantics: true,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                              ),
                              onPressed: () =>
                                  context.push('/triage?doctor=${d.id}'),
                              child: const Text('Book'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Vitals extends StatelessWidget {
  const _Vitals();

  @override
  Widget build(BuildContext context) => WebCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Latest vitals',
                style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
            Text(
              '18 Nov',
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final (i, (value, label, color)) in const [
              ('128/84', 'BP mmHg', NavidColors.forest),
              ('76', 'Pulse bpm', NavidColors.greenDark),
              ('68', 'Weight kg', NavidColors.forest),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: NavidColors.mint,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          style: jakarta(18, FontWeight.w600, color: color),
                        ),
                      ),
                      Text(
                        label,
                        style: jakarta(
                          11,
                          FontWeight.w600,
                          color: NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

class _Meds extends StatelessWidget {
  const _Meds();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return WebCard(
      padding: const EdgeInsets.fromLTRB(8, 20, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 4),
            child: Text(
              'Today’s medicines',
              style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
            ),
          ),
          for (final (id, name, time) in todaysMeds)
            Builder(
              builder: (context) {
                final taken = app.medsTaken.contains(id);
                return CheckboxListTile(
                  value: taken,
                  onChanged: (_) => AppScope.read(context).toggleMed(id),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: const EdgeInsets.only(left: 4),
                  title: Text(
                    name,
                    style:
                        jakarta(
                          14,
                          FontWeight.w600,
                          color: taken ? NavidColors.muted : NavidColors.ink,
                        ).copyWith(
                          decoration: taken ? TextDecoration.lineThrough : null,
                        ),
                  ),
                  subtitle: Text(
                    time,
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                backgroundColor: NavidColors.mint,
                foregroundColor: NavidColors.forest,
              ),
              onPressed: () => context.go('/health?tab=prescriptions'),
              child: const Text('Request a refill'),
            ),
          ),
        ],
      ),
    );
  }
}

class _LabDue extends StatelessWidget {
  const _LabDue();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: NavidColors.mint,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Symbols.science_rounded, color: NavidColors.greenDark),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Lipid panel due by Thursday',
                style: jakarta(
                  14,
                  FontWeight.w600,
                  color: NavidColors.greenDark,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Requested by Dr. Adeyemi. Fasting 10 hours before.',
                style: jakarta(
                  13,
                  FontWeight.w500,
                  color: NavidColors.greenDark,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
