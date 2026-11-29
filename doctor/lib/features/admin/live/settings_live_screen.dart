import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'live_common.dart';

/// Live admin: pause new bookings and set the fee range doctors may charge.
class SettingsLiveScreen extends StatefulWidget {
  const SettingsLiveScreen({super.key});

  @override
  State<SettingsLiveScreen> createState() => _SettingsLiveScreenState();
}

class _SettingsLiveScreenState extends State<SettingsLiveScreen> {
  final _message = TextEditingController();
  final _min = TextEditingController();
  final _max = TextEditingController();
  n.AdminSettings? _s;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _message.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _show(n.AdminSettings s) {
    _s = s;
    _message.text = s.pauseMessage;
    _min.text = '${s.feeMinKobo ~/ 100}';
    _max.text = '${s.feeMaxKobo ~/ 100}';
  }

  Future<void> _load() async {
    setState(() {
      _s = null;
      _error = null;
    });
    try {
      final s = await AppScope.read(context).api!.adminSettings();
      if (mounted) setState(() => _show(s));
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save({bool? paused}) async {
    final api = AppScope.read(context).api!;
    final lo = int.tryParse(_min.text.trim());
    final hi = int.tryParse(_max.text.trim());
    if (paused == null && (lo == null || hi == null)) {
      liveSnack(context, 'Enter the fees in whole naira.');
      return;
    }
    if (paused == true && _message.text.trim().isEmpty) {
      liveSnack(context, 'Write the message patients see first.');
      return;
    }
    setState(() => _saving = true);
    n.AdminSettings? out;
    final ok = await liveTry(context, () async {
      out = await api.updateAdminSettings(
        bookingsPaused: paused,
        pauseMessage: _message.text.trim(),
        feeMinKobo: paused == null ? lo! * 100 : null,
        feeMaxKobo: paused == null ? hi! * 100 : null,
      );
    });
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok && out != null) _show(out!);
    });
    if (ok) {
      liveSnack(context, switch (paused) {
        true => 'New bookings are paused.',
        false => 'Bookings are open again.',
        null => 'Saved.',
      });
    }
  }

  Future<void> _togglePause(bool pause) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(pause ? 'Pause new bookings?' : 'Open bookings again?'),
        content: Text(
          pause
              ? 'Patients won\'t be able to book until you open bookings '
                    'again. Visits already booked still go ahead.'
              : 'Patients can book visits again straight away.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(pause ? 'Pause bookings' : 'Open bookings'),
          ),
        ],
      ),
    );
    if (yes == true) await _save(paused: pause);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final muted = jakarta(13, FontWeight.w500, color: NavidColors.muted);
    return LivePage(
      page: AdminPage.settings,
      title: 'Settings',
      subtitle:
          'Rules for the whole platform. Every change is in the access log.',
      children: [
        if (s == null)
          LiveStatus(loading: _error == null, error: _error, onRetry: _load)
        else ...[
          LiveCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: LiveHeading('New bookings')),
                    s.bookingsPaused
                        ? const LivePill(
                            'Paused',
                            NavidColors.warnSoft,
                            NavidColors.warn,
                          )
                        : const LivePill(
                            'Open',
                            NavidColors.mint,
                            NavidColors.greenDark,
                          ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Pause during an outage or a holiday. Visits already booked '
                  'still go ahead.',
                  style: muted,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _message,
                  maxLength: 200,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Message patients see while paused',
                    hintText: 'We\'re back at 6pm. Sorry for the wait.',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (s.bookingsPaused) ...[
                      FilledButton(
                        onPressed: _saving ? null : () => _togglePause(false),
                        child: const Text('Open bookings'),
                      ),
                      OutlinedButton(
                        onPressed: _saving ? null : () => _save(paused: true),
                        child: const Text('Update message'),
                      ),
                    ] else
                      FilledButton(
                        onPressed: _saving ? null : () => _togglePause(true),
                        child: const Text('Pause bookings'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LiveCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LiveHeading('Consult fees'),
                const SizedBox(height: 6),
                Text(
                  'Doctors set their own fee inside this range. Now '
                  '${s.feeMin} to ${s.feeMax}. Fees already set stay as '
                  'they are.',
                  style: muted,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(width: 180, child: _naira(_min, 'Lowest fee')),
                    SizedBox(width: 180, child: _naira(_max, 'Highest fee')),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _saving ? null : () => _save(),
                  child: const Text('Save fees'),
                ),
              ],
            ),
          ),
          if (s.updatedBy != null && s.updatedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Last changed by ${s.updatedBy}, ${liveWhen(s.updatedAt!)}.',
                style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
              ),
            ),
        ],
      ],
    );
  }

  Widget _naira(TextEditingController c, String label) => TextField(
    controller: c,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label, prefixText: '₦ '),
  );
}
