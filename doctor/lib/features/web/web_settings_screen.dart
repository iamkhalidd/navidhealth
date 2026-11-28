import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';
import '../profile/profile_screen.dart' show FeeDialog;
import 'doctor_web_shell.dart';

const _dayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];

const _notifs = [
  ('New consult requests', 'Push and SMS'),
  ('Patient in waiting room', 'Push, 2 minutes before'),
  ('Lab results ready', 'Push'),
  ('Daily email summary', 'Every morning at 7 AM'),
];

String _hm(TimeOfDay t) {
  final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.period == DayPeriod.am ? 'AM' : 'PM'}';
}

int _mins(TimeOfDay t) => t.hour * 60 + t.minute;

/// Wide-screen settings: profile, hours, fees, payouts, notifications.
/// Changes stay a draft until Save changes.
class WebSettingsScreen extends StatefulWidget {
  const WebSettingsScreen({super.key});

  @override
  State<WebSettingsScreen> createState() => _WebSettingsScreenState();
}

class _WebSettingsScreenState extends State<WebSettingsScreen> {
  late List<bool> _days;
  late TimeOfDay _from;
  late TimeOfDay _to;
  late bool _video;
  late bool _chat;
  late bool _urgent;
  late int _videoFee;
  late int _chatFee;
  bool _weekly = true;
  final _notifOn = [true, true, true, false];
  bool _dirty = false;
  bool _savedOnce = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final p = AppScope.read(context).profile;
    _days = [...p.days];
    _from = p.from;
    _to = p.to;
    _video = p.video;
    _chat = p.chat;
    _urgent = p.urgent;
    _videoFee = p.videoFee;
    _chatFee = p.chatFee;
  }

  void _edit(VoidCallback change) => setState(() {
    change();
    _dirty = true;
  });

  double get _hours {
    final per = _mins(_to) - _mins(_from);
    return (_days.where((d) => d).length * per / 30).round() / 2;
  }

  void _save() {
    AppScope.read(context).updateProfile((p) {
      for (var i = 0; i < 7; i++) {
        p.days[i] = _days[i];
      }
      p.from = _from;
      p.to = _to;
      p.video = _video;
      p.chat = _chat;
      p.urgent = _urgent;
      p.videoFee = _videoFee;
      p.chatFee = _chatFee;
    });
    setState(() {
      _dirty = false;
      _savedOnce = true;
    });
  }

  Future<void> _pickTime({required bool start}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _from : _to,
      helpText: start ? 'Start time' : 'End time',
    );
    if (picked == null || !mounted) return;
    final from = start ? picked : _from;
    final to = start ? _to : picked;
    if (_mins(to) <= _mins(from)) {
      showDemoNote(context, 'End time must be after the start time.');
      return;
    }
    _edit(() {
      _from = from;
      _to = to;
    });
  }

  Future<void> _editFee(String type, int current, ValueChanged<int> set) async {
    final fee = await showDialog<int>(
      context: context,
      builder: (_) => FeeDialog(type: type, current: current),
    );
    if (fee != null) _edit(() => set(fee));
  }

  @override
  Widget build(BuildContext context) {
    final status = Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: _dirty ? NavidColors.warnSoft : NavidColors.limeSoft,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          _dirty
              ? 'Unsaved changes'
              : _savedOnce
              ? 'All changes saved'
              : 'Up to date',
          style: jakarta(
            12,
            FontWeight.w600,
            color: _dirty ? NavidColors.warn : NavidColors.forest,
          ),
        ),
      ),
    );

    return WebFrame(
      page: WebPage.settings,
      title: 'Settings',
      subtitle: 'Your profile, hours, fees and payouts',
      actions: [
        status,
        const SizedBox(width: 12),
        FilledButton(
          onPressed: _dirty ? _save : null,
          child: const Text('Save changes'),
        ),
      ],
      builder: (context, wide) {
        final left = [
          _profile(),
          const SizedBox(height: 16),
          _hoursCard(),
          const SizedBox(height: 16),
          _fees(),
        ];
        final right = [
          _payouts(),
          const SizedBox(height: 16),
          _notifications(),
          const SizedBox(height: 16),
          _links(),
        ];
        if (!wide) {
          return ListView(
            children: [...left, const SizedBox(height: 16), ...right],
          );
        }
        return SingleChildScrollView(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: left,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: right,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _title(String text, [String? side]) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
            ),
          ),
        ),
        if (side != null)
          Text(
            side,
            style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
          ),
      ],
    ),
  );

  Widget _field(String label, String value) => SizedBox(
    width: 260,
    child: TextFormField(
      initialValue: value,
      onChanged: (_) => setState(() => _dirty = true),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );

  Widget _profile() => WebPane(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Profile'),
        Row(
          children: [
            const InitialsAvatar('TB', size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    doctorName,
                    style: jakarta(16, FontWeight.w600, color: NavidColors.ink),
                  ),
                  Text(
                    'Cardiology · 14 years · English, Yoruba',
                    style: jakarta(
                      13,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(
                        Symbols.verified_rounded,
                        size: 16,
                        color: NavidColors.green,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'MDCN licence verified · renews Mar 2027',
                          style: jakarta(
                            12,
                            FontWeight.w600,
                            color: NavidColors.green,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: () =>
                  showDemoNote(context, 'Photo upload isn’t in the demo.'),
              child: const Text('Change photo'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _field('Full name', doctorName),
            _field('Work email', 't.bello@navidclinic.ng'),
            _field('Phone', '+234 802 555 0177'),
            _field('MDCN number', 'MDCN/R/48213'),
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue:
              'Consultant cardiologist. I help with chest pain, high blood '
              'pressure, palpitations and heart-failure follow-up.',
          minLines: 3,
          maxLines: 5,
          onChanged: (_) => setState(() => _dirty = true),
          decoration: InputDecoration(
            labelText: 'Bio patients see',
            alignLabelWithHint: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    ),
  );

  Widget _hoursCard() {
    final h = _hours;
    final hs = h == h.roundToDouble() ? '${h.toInt()}' : '$h';
    return WebPane(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title('Weekly hours', '$hs hours a week · WAT'),
          Row(
            children: [
              Text(
                'Every working day',
                style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
              ),
              const Spacer(),
              OutlinedButton(
                onPressed: () => _pickTime(start: true),
                child: Text(_hm(_from)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'to',
                  style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
                ),
              ),
              OutlinedButton(
                onPressed: () => _pickTime(start: false),
                child: Text(_hm(_to)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < 7; i++)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _days[i],
              onChanged: (v) => _edit(() => _days[i] = v),
              title: Text(
                _dayNames[i],
                style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
              ),
              subtitle: Text(
                _days[i] ? '${_hm(_from)} – ${_hm(_to)}' : 'Unavailable',
                style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
              ),
            ),
          if (!_days.contains(true))
            Text(
              'Patients can’t book you with no days on.',
              style: jakarta(12, FontWeight.w600, color: NavidColors.danger),
            ),
        ],
      ),
    );
  }

  Widget _feeRow({
    required String name,
    required String length,
    required int fee,
    required bool on,
    required ValueChanged<bool> onToggle,
    required VoidCallback onFee,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
              ),
              Text(
                length,
                style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
              ),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: onFee,
          icon: const Icon(Symbols.edit_rounded, size: 16),
          label: Text(naira(fee)),
        ),
        const SizedBox(width: 8),
        Semantics(
          label: 'Offer $name',
          child: Switch(value: on, onChanged: onToggle),
        ),
      ],
    ),
  );

  Widget _fees() => WebPane(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Consult types and fees'),
        _feeRow(
          name: 'Video consult',
          length: '30 minutes',
          fee: _videoFee,
          on: _video,
          onToggle: (v) => _edit(() => _video = v),
          onFee: () => _editFee('video', _videoFee, (f) => _videoFee = f),
        ),
        _feeRow(
          name: 'Chat consult',
          length: 'Reply within 2 hours',
          fee: _chatFee,
          on: _chat,
          onToggle: (v) => _edit(() => _chat = v),
          onFee: () => _editFee('chat', _chatFee, (f) => _chatFee = f),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _urgent,
          onChanged: (v) => _edit(() => _urgent = v),
          title: Text(
            'Urgent queue',
            style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
          ),
          subtitle: Text(
            'Take walk-in patients when online',
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ),
        if (!_video && !_chat)
          Text(
            'Turn on at least one consult type so patients can book you.',
            style: jakarta(12, FontWeight.w600, color: NavidColors.danger),
          ),
        const SizedBox(height: 4),
        Text(
          'Navid keeps a platform fee from each paid consult. Patients on an '
          'HMO plan pay through their plan.',
          style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
        ),
      ],
    ),
  );

  Widget _payouts() => Material(
    color: NavidColors.forest,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Payouts',
              style: jakarta(16, FontWeight.w600, color: Colors.white),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Next payout · ${_weekly ? 'Friday 27 Nov' : 'Monday 30 Nov'}',
            style: jakarta(12, FontWeight.w600, color: NavidColors.limeSoft),
          ),
          Text(
            _weekly ? '₦184,500' : '₦612,000',
            style: jakarta(28, FontWeight.w600, color: Colors.white),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Paid to',
                      style: jakarta(
                        12,
                        FontWeight.w600,
                        color: NavidColors.limeSoft,
                      ),
                    ),
                    Text(
                      payoutAccount,
                      style: jakarta(14, FontWeight.w600, color: Colors.white),
                    ),
                  ],
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: NavidColors.lime),
                onPressed: () => showDemoNote(
                  context,
                  'Changing the bank account needs a check by Navid. '
                  'Not in the demo.',
                ),
                child: const Text('Change'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Payout schedule',
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                backgroundColor: NavidColors.forest2,
                foregroundColor: NavidColors.limeSoft,
                selectedBackgroundColor: Colors.white,
                selectedForegroundColor: NavidColors.forest,
                side: const BorderSide(color: NavidColors.forestLine),
              ),
              segments: const [
                ButtonSegment(value: true, label: Text('Weekly')),
                ButtonSegment(value: false, label: Text('Monthly')),
              ],
              selected: {_weekly},
              onSelectionChanged: (s) => _edit(() => _weekly = s.first),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _notifications() => WebPane(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Notifications'),
        for (var i = 0; i < _notifs.length; i++)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _notifOn[i],
            onChanged: (v) => _edit(() => _notifOn[i] = v),
            title: Text(
              _notifs[i].$1,
              style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
            ),
            subtitle: Text(
              _notifs[i].$2,
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
          ),
      ],
    ),
  );

  Widget _links() => WebPane(
    padding: const EdgeInsets.all(8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton.icon(
          style: TextButton.styleFrom(alignment: Alignment.centerLeft),
          onPressed: () => context.go('/d/profile'),
          icon: const Icon(Symbols.smartphone_rounded, size: 18),
          label: const Text('Open phone app settings'),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            foregroundColor: NavidColors.danger,
          ),
          onPressed: () {
            final router = GoRouter.of(context);
            AppScope.read(context).signOut();
            router.go('/web/login');
          },
          icon: const Icon(Symbols.logout_rounded, size: 18),
          label: const Text('Sign out'),
        ),
      ],
    ),
  );
}
