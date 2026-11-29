import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/live.dart' as live;
import '../../../app/state.dart';
import '../admin_shell.dart';
import 'live_common.dart';

const _actions = {
  null: 'All',
  'view': 'Viewed',
  'change': 'Changed',
  'emergency': 'Emergency',
  'decision': 'Decisions',
  'export': 'Exports',
};

const _areas = {
  null: 'All areas',
  'chart': 'Charts',
  'application': 'Applications',
  'support': 'Support',
  'partner': 'Partners',
  'payment': 'Payments',
  'audit_log': 'This log',
};

String _role(String r) => switch (r) {
  'admin' => 'Admin',
  'doctor' => 'Doctor',
  'patient' => 'Patient',
  'pharmacy' => 'Pharmacy',
  'lab' => 'Lab',
  '' => '',
  _ => r[0].toUpperCase() + r.substring(1),
};

String _record(String t) => t.replaceAll('_', ' ');

(Color, Color, IconData) _look(String action) => switch (action) {
  'emergency' => (
    NavidColors.dangerSoft,
    NavidColors.danger,
    Symbols.emergency_rounded,
  ),
  'change' => (NavidColors.warnSoft, NavidColors.warn, Symbols.edit_rounded),
  'decision' => (
    NavidColors.mint,
    NavidColors.greenDark,
    Symbols.verified_user_rounded,
  ),
  'export' => (
    const Color(0xFFE6EEF7),
    const Color(0xFF1F4A7A),
    Symbols.download_rounded,
  ),
  _ => (NavidColors.surfaceAlt, NavidColors.muted, Symbols.visibility_rounded),
};

/// Live admin: the platform's access log, read only.
class AuditLiveScreen extends StatefulWidget {
  const AuditLiveScreen({super.key});

  @override
  State<AuditLiveScreen> createState() => _AuditLiveScreenState();
}

class _AuditLiveScreenState extends State<AuditLiveScreen> {
  String? _action;
  String? _area;
  List<n.AdminAuditEntry>? _rows;
  String? _next;
  String? _error;
  bool _more = false;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  n.NavidApi get _api => AppScope.read(context).api!;

  Future<void> _load({bool more = false}) async {
    final (action, area) = (_action, _area);
    if (more) setState(() => _more = true);
    try {
      final page = await _api.adminAudit(
        before: more ? _next : null,
        action: action,
        area: area,
      );
      if (!mounted || action != _action || area != _area) return;
      setState(() {
        _rows = [if (more) ...?_rows, ...page.entries];
        _next = page.next;
        _error = null;
      });
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _more = false);
    }
  }

  void _set({String? action, String? area}) {
    setState(() {
      _action = action;
      _area = area;
      _rows = null;
      _next = null;
    });
    _load();
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    String? csv;
    final ok = await liveTry(context, () async {
      csv = await _api.adminAuditCsv(action: _action, area: _area);
    });
    if (!mounted) return;
    setState(() => _exporting = false);
    if (!ok || csv == null) return;
    await Clipboard.setData(ClipboardData(text: csv!));
    if (!mounted) return;
    final lines = '\n'.allMatches(csv!.trimRight()).length;
    liveSnack(
      context,
      'Copied $lines ${lines == 1 ? 'entry' : 'entries'} as CSV. '
      'The export is in the log too.',
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return LivePage(
      page: AdminPage.audit,
      title: 'Audit log',
      subtitle:
          'Every chart view, change and admin decision. Read only. Viewing '
          'and exporting are logged too.',
      actions: [
        OutlinedButton.icon(
          onPressed: _exporting || (rows?.isEmpty ?? true) ? null : _export,
          icon: const Icon(Symbols.download_rounded, size: 18),
          label: Text(_exporting ? 'Exporting…' : 'Export CSV'),
        ),
      ],
      children: [
        LiveChips<String?>(
          values: _actions.keys.toList(),
          value: _action,
          label: (k) => _actions[k]!,
          onChanged: (k) => _set(action: k, area: _area),
        ),
        const SizedBox(height: 10),
        LiveChips<String?>(
          values: _areas.keys.toList(),
          value: _area,
          label: (k) => _areas[k]!,
          onChanged: (k) => _set(action: _action, area: k),
        ),
        const SizedBox(height: 16),
        if (rows == null || rows.isEmpty)
          LiveStatus(
            loading: rows == null && _error == null,
            error: _error,
            empty: 'Nothing in the log for this filter.',
            onRetry: _load,
          )
        else ...[
          LiveCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, e) in rows.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  _Row(entry: e),
                ],
              ],
            ),
          ),
          if (_next != null) ...[
            const SizedBox(height: 12),
            Center(
              child: OutlinedButton(
                onPressed: _more ? null : () => _load(more: true),
                child: Text(_more ? 'Loading…' : 'Show older'),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry});
  final n.AdminAuditEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final (bg, fg, icon) = _look(e.action);
    final who = [e.actor, _role(e.actorRole)].where((s) => s.isNotEmpty);
    final what = [
      '${_actions[e.action] ?? e.action} ${_record(e.recordType)}',
      if (e.navidId != null) e.navidId!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  who.join(' · '),
                  style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  what,
                  style: jakarta(13, FontWeight.w500, color: NavidColors.ink),
                ),
                if (e.reason?.isNotEmpty ?? false) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Reason: “${e.reason}”',
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            live.whenLabel(e.at),
            textAlign: TextAlign.right,
            style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
          ),
        ],
      ),
    );
  }
}
