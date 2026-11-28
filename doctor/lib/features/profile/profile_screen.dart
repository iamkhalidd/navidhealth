import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';

/// The doctor's availability, consult types, fees and payouts.
/// Changes apply to new bookings only.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (!app.isDemo) Future.microtask(app.loadProfile);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.profile;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: NavidColors.bg,
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            _Header(profile: p),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!app.isDemo && !app.profileLoaded) ...[
                    if (app.profileError case final e?)
                      _Problem(
                        text: "Couldn't load your profile. $e",
                        onRetry: app.loadProfile,
                      )
                    else
                      const LinearProgressIndicator(),
                    const SizedBox(height: 14),
                  ],
                  if (app.saveError case final e?) ...[
                    _Problem(text: "Didn't save. $e"),
                    const SizedBox(height: 14),
                  ],
                  if (!p.bookable) ...[
                    const _NotBookable(),
                    const SizedBox(height: 14),
                  ],
                  _Availability(profile: p),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Symbols.info_rounded,
                        size: 16,
                        color: NavidColors.muted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Changes apply to new bookings only. Consults '
                          'already booked stay as they are.',
                          style: jakarta(
                            12,
                            FontWeight.w500,
                            color: NavidColors.muted,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _Settings(profile: p),
                  const SizedBox(height: 20),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: NavidColors.dangerSoft,
                      foregroundColor: NavidColors.danger,
                      minimumSize: const Size.fromHeight(48),
                      textStyle: jakarta(15, FontWeight.w700),
                    ),
                    onPressed: () => AppScope.read(context).signOut(),
                    child: const Text('Sign out'),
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
  const _Header({required this.profile});
  final DoctorProfile profile;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final name = app.doctorFullName;
    final initials = name
        .replaceFirst(RegExp(r'^(Dr|Prof)\.?\s+'), '')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0])
        .join();
    final fee = profile.fromFee;
    final rating = app.isDemo
        ? doctorRating
        : app.rating?.toStringAsFixed(1) ?? 'New';
    final (count, countLabel) = app.isDemo
        ? (doctorConsultCount, 'Consults')
        : ('${app.ratingCount}', 'Ratings');
    return Container(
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
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.paddingOf(context).top + 16,
        20,
        18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: NavidColors.lime,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  initials,
                  style: jakarta(
                    18,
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
                    Semantics(
                      header: true,
                      child: Text(
                        name,
                        style: jakarta(
                          17,
                          FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${app.doctorSpecialty} · MDCN verified',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(
                              12,
                              FontWeight.w600,
                              color: NavidColors.limeSoft,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Symbols.verified_rounded,
                          size: 16,
                          color: NavidColors.lime,
                        ),
                      ],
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
                child: _Stat(value: rating, label: 'Rating'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Stat(value: count, label: countLabel),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Stat(
                  value: fee == null ? 'Off' : naira(fee),
                  label: 'From, per consult',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: jakarta(16, FontWeight.w800, color: Colors.white),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: jakarta(11, FontWeight.w600, color: NavidColors.limeSoft),
        ),
      ],
    ),
  );
}

class _Problem extends StatelessWidget {
  const _Problem({required this.text, this.onRetry});
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: NavidColors.dangerSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Symbols.error_rounded, color: NavidColors.danger),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
            ),
          ),
          if (onRetry case final retry?)
            TextButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

class _NotBookable extends StatelessWidget {
  const _NotBookable();

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NavidColors.warnSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Symbols.warning_rounded, color: NavidColors.warn),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Patients can’t book you right now. Turn on at least one day '
              'and one consult type.',
              style: jakarta(
                13,
                FontWeight.w600,
                color: NavidColors.warn,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

const _dayNames = [
  ('M', 'Monday'),
  ('T', 'Tuesday'),
  ('W', 'Wednesday'),
  ('T', 'Thursday'),
  ('F', 'Friday'),
  ('S', 'Saturday'),
  ('S', 'Sunday'),
];

class _Availability extends StatelessWidget {
  const _Availability({required this.profile});
  final DoctorProfile profile;

  String get _hours {
    final h = profile.weeklyHours;
    final hs = h == h.roundToDouble() ? h.toInt().toString() : '$h';
    final d = profile.dayCount;
    return '$d ${d == 1 ? 'day' : 'days'} · $hs h/week';
  }

  Future<void> _pickTime(BuildContext context, {required bool start}) async {
    final app = AppScope.read(context);
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? profile.from : profile.to,
      helpText: start ? 'Start time' : 'End time',
    );
    if (picked == null || !context.mounted) return;
    final from = start ? picked : profile.from;
    final to = start ? profile.to : picked;
    if (to.hour * 60 + to.minute <= from.hour * 60 + from.minute) {
      showDemoNote(context, 'End time must be after the start time.');
      return;
    }
    app.updateProfile((p) {
      p.from = from;
      p.to = to;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.read(context);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  'Weekly availability',
                  style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _hours,
                    style: jakarta(
                      12,
                      FontWeight.w700,
                      color: NavidColors.green,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final (i, (short, full)) in _dayNames.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: Semantics(
                      toggled: profile.days[i],
                      label: full,
                      button: true,
                      excludeSemantics: true,
                      child: Material(
                        color: profile.days[i]
                            ? NavidColors.forest
                            : NavidColors.mint,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () =>
                              app.updateProfile((p) => p.days[i] = !p.days[i]),
                          child: SizedBox(
                            height: 40,
                            child: Center(
                              child: Text(
                                short,
                                style: jakarta(
                                  13,
                                  FontWeight.w800,
                                  color: profile.days[i]
                                      ? Colors.white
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
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _TimeTile(
                    label: 'From',
                    time: profile.from.format(context),
                    onTap: () => _pickTime(context, start: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _TimeTile(
                    label: 'To',
                    time: profile.to.format(context),
                    onTap: () => _pickTime(context, start: false),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({
    required this.label,
    required this.time,
    required this.onTap,
  });

  final String label;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$label $time. Change',
    excludeSemantics: true,
    child: Material(
      color: NavidColors.mint,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Text(
                label,
                style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    time,
                    style: jakarta(
                      13,
                      FontWeight.w800,
                      color: NavidColors.forest,
                    ),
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

class _Settings extends StatelessWidget {
  const _Settings({required this.profile});
  final DoctorProfile profile;

  Future<void> _editFee(
    BuildContext context, {
    required String type,
    required int current,
    required void Function(DoctorProfile p, int fee) apply,
  }) async {
    final app = AppScope.read(context);
    final fee = await showDialog<int>(
      context: context,
      builder: (_) => FeeDialog(type: type, current: current),
    );
    if (fee != null) app.updateProfile((p) => apply(p, fee));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.read(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Column(
        children: [
          _ToggleRow(
            title: 'Video consults',
            subtitle: '30 min · ${naira(profile.videoFee)}',
            value: profile.video,
            onChanged: (v) => app.updateProfile((p) => p.video = v),
            onEdit: () => _editFee(
              context,
              type: 'video',
              current: profile.videoFee,
              apply: (p, f) => p.videoFee = f,
            ),
          ),
          const Divider(height: 1, color: NavidColors.line),
          _ToggleRow(
            title: 'Chat consults',
            // Live: chat is priced from the video fee, so it has no editor.
            subtitle: app.isDemo
                ? 'Reply within 2 hours · ${naira(profile.chatFee)}'
                : 'Reply within 2 hours · ${naira(profile.chatFee)} '
                      '(60% of video)',
            value: profile.chat,
            onChanged: (v) => app.updateProfile((p) => p.chat = v),
            onEdit: !app.isDemo
                ? null
                : () => _editFee(
                    context,
                    type: 'chat',
                    current: profile.chatFee,
                    apply: (p, f) => p.chatFee = f,
                  ),
          ),
          const Divider(height: 1, color: NavidColors.line),
          _ToggleRow(
            title: 'Urgent queue',
            subtitle: 'Take walk-in patients when online',
            value: profile.urgent,
            onChanged: (v) => app.updateProfile((p) => p.urgent = v),
          ),
          const Divider(height: 1, color: NavidColors.line),
          InkWell(
            onTap: () =>
                showDemoNote(context, 'Payout details are not in the demo.'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 58),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Payouts',
                            style: jakarta(
                              14,
                              FontWeight.w700,
                              color: NavidColors.ink,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            '$payoutAccount · paid every Friday',
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: NavidColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Symbols.chevron_right_rounded,
                      size: 18,
                      color: NavidColors.muted,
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

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.onEdit,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Opens the fee editor. Null for rows without a fee.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final edit = onEdit;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 58),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (edit != null)
              IconButton(
                tooltip: 'Change ${title.toLowerCase()} fee',
                onPressed: edit,
                icon: const Icon(Symbols.edit_rounded, size: 20),
                color: NavidColors.green,
              ),
            Semantics(
              label: title,
              child: Switch(
                value: value,
                onChanged: onChanged,
                activeTrackColor: NavidColors.green,
                inactiveTrackColor: NavidColors.lineStrong,
                inactiveThumbColor: Colors.white,
                trackOutlineColor: const WidgetStatePropertyAll(
                  Colors.transparent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FeeDialog extends StatefulWidget {
  const FeeDialog({super.key, required this.type, required this.current});
  final String type;
  final int current;

  @override
  State<FeeDialog> createState() => _FeeDialogState();
}

class _FeeDialogState extends State<FeeDialog> {
  static const _min = 2000;
  static const _max = 100000;
  late final _ctrl = TextEditingController(text: '${widget.current}');
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final v = int.tryParse(_ctrl.text.trim());
    if (v == null || v < _min || v > _max) {
      setState(
        () => _error = 'Enter between ${naira(_min)} and ${naira(_max)}',
      );
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Fee for ${widget.type} consults'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Fee in naira',
              prefixText: '₦ ',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'New bookings pay this. Booked consults keep their price.',
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save fee')),
      ],
    );
  }
}
