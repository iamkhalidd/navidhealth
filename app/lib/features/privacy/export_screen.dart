import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

enum _Step { choose, busy, ready }

/// Put together a copy of the patient's data as a PDF or FHIR file.
class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key});

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  final _parts = <String>{'records', 'rx', 'messages'};
  String _format = 'pdf';
  _Step _step = _Step.choose;
  late final NavidApi? _api = AppScope.read(context).api;
  DataExport? _export;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_api != null) _check(quiet: true);
  }

  /// Picks up a file being made or ready from an earlier visit.
  Future<void> _check({bool quiet = false}) async {
    setState(() => _busy = true);
    try {
      final all = await _api!.exports();
      if (!mounted) return;
      final latest = all.where((x) => x.isWorking || x.isReady).firstOrNull;
      setState(() {
        if (latest != null) {
          _export = latest;
          _format = latest.format;
          _step = latest.isReady ? _Step.ready : _Step.busy;
        } else if (!quiet && _step == _Step.busy) {
          _step = _Step.choose;
        }
      });
    } on ApiException catch (e) {
      if (mounted && !quiet) _say(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request() async {
    setState(() => _busy = true);
    try {
      final x = await _api!.requestExport(_format);
      if (!mounted) return;
      setState(() {
        _export = x;
        _step = x.isReady ? _Step.ready : _Step.busy;
      });
    } on ApiException catch (e) {
      if (mounted) _say(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  String get _size {
    final b = _export?.sizeBytes;
    if (b == null) return '';
    if (b < 1024 * 1024) return ' · ${(b / 1024).ceil()} KB';
    return ' · ${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final live = _api != null;
    final owner = live
        ? AppScope.of(context).patientFullName.trim().replaceAll(' ', '-')
        : 'Amara-Okafor';
    final file = '$owner-records.${_format == 'pdf' ? 'pdf' : 'json'}';
    return Scaffold(
      appBar: pageBar(context, title: 'Download my data', fallback: '/privacy'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          if (_step == _Step.choose) ...[
            Text(
              'What to include',
              style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
            ),
            const SizedBox(height: 10),
            if (live)
              Text(
                'Everything in your account: health records, prescriptions, '
                'messages and payments.',
                style: text.bodyMedium,
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: NavidColors.cardShadow,
                ),
                child: Column(
                  children: [
                    for (final (i, (id, title, detail)) in const [
                      (
                        'records',
                        'Health records',
                        'Visit notes, tests, readings, allergies',
                      ),
                      (
                        'rx',
                        'Prescriptions',
                        'All medicines and pharmacy codes',
                      ),
                      ('messages', 'Messages', 'Chats with your doctors'),
                      ('payments', 'Payments', 'Receipts and HMO claims'),
                    ].indexed)
                      _CheckRow(
                        first: i == 0,
                        title: title,
                        detail: detail,
                        value: _parts.contains(id),
                        onChanged: (v) => setState(
                          () => v ? _parts.add(id) : _parts.remove(id),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            Text(
              'Format',
              style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
            ),
            const SizedBox(height: 10),
            for (final (id, title, detail) in const [
              (
                'pdf',
                'Easy to read (PDF)',
                'Print it or show it to any doctor',
              ),
              (
                'fhir',
                'For another health app (FHIR)',
                'A standard file other clinics and apps can import',
              ),
            ]) ...[
              ChoiceTile(
                label: title,
                selected: _format == id,
                onTap: () => setState(() => _format = id),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    _Dot(on: _format == id),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: jakarta(
                              14,
                              FontWeight.w700,
                              color: NavidColors.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            detail,
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: NavidColors.muted,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ] else if (_step == _Step.busy) ...[
            const SizedBox(height: 32),
            const DoneMark(
              icon: Symbols.hourglass_top_rounded,
              color: NavidColors.mint,
              iconColor: NavidColors.green,
            ),
            const SizedBox(height: 12),
            Text(
              'We’re putting it together',
              textAlign: TextAlign.center,
              style: display(20, FontWeight.w800, color: NavidColors.forest),
            ),
            const SizedBox(height: 12),
            Text(
              'Usually under an hour. We’ll text '
              '${AppScope.of(context).phoneMasked} when it’s ready. You can '
              'close the app.',
              textAlign: TextAlign.center,
              style: jakarta(
                14,
                FontWeight.w500,
                color: NavidColors.muted,
                height: 1.55,
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: NavidColors.forest, width: 1.5),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: NavidColors.limeSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Symbols.folder_zip_rounded,
                      size: 26,
                      color: NavidColors.green,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file,
                          style: jakarta(
                            15,
                            FontWeight.w800,
                            color: NavidColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          live
                              ? 'Ready$_size'
                              : '${_parts.length} sections · 2.4 MB · ready today',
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
            const SizedBox(height: 14),
            const NoteBox(
              tone: NoteTone.warn,
              icon: Symbols.lock_rounded,
              text:
                  'This file has your health details. Only share it with '
                  'people you trust. The link stops working after 7 days.',
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          switch (_step) {
            _Step.choose => FilledButton(
              onPressed: _busy || (!live && _parts.isEmpty)
                  ? null
                  : live
                  ? _request
                  : () => setState(() => _step = _Step.busy),
              child: Text(
                !live && _parts.isEmpty
                    ? 'Pick at least one'
                    : 'Prepare my file',
              ),
            ),
            _Step.busy => OutlinedButton(
              onPressed: _busy
                  ? null
                  : live
                  ? _check
                  : () => setState(() => _step = _Step.ready),
              child: Text(live ? 'Check again' : 'Show when ready (demo)'),
            ),
            _Step.ready => FilledButton.icon(
              onPressed: () => showDemoNote(
                context,
                live
                    ? 'Saving to your phone is coming soon. Use the link '
                          'in the SMS for now.'
                    : 'Downloads are not in the demo.',
              ),
              icon: const Icon(Symbols.download_rounded),
              label: const Text('Download'),
            ),
          },
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.first,
    required this.title,
    required this.detail,
    required this.value,
    required this.onChanged,
  });
  final bool first;
  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: value,
    child: InkWell(
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: first
              ? null
              : const Border(top: BorderSide(color: NavidColors.line)),
        ),
        child: Row(
          children: [
            Icon(
              value
                  ? Symbols.check_box_rounded
                  : Symbols.check_box_outline_blank_rounded,
              size: 24,
              fill: value ? 1 : 0,
              color: value ? NavidColors.forest : NavidColors.faint,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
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
    ),
  );
}

/// A ring with a dot in it, for single choices.
class _Dot extends StatelessWidget {
  const _Dot({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: on ? NavidColors.forest : NavidColors.faint,
        width: 2,
      ),
    ),
    child: Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? NavidColors.forest : Colors.transparent,
      ),
    ),
  );
}
