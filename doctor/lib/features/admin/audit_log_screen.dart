import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/audit_data.dart';
import 'admin_shell.dart';

/// Filters on the admin log.
enum _Filter {
  all('All'),
  view('Viewed'),
  change('Changed'),
  emergency('Emergency'),
  admin('Admin actions');

  const _Filter(this.label);
  final String label;

  bool keeps(AuditItem i) => switch (this) {
    _Filter.all => true,
    _Filter.view => i.entry.kind == AccessKind.view,
    _Filter.change => i.entry.kind == AccessKind.change,
    _Filter.emergency => i.entry.kind == AccessKind.emergency,
    _Filter.admin => i.isAdmin,
  };
}

/// Admin: every chart view, change and admin decision on the platform.
/// Read only. Wide screens show a table; phones show a list.
class AuditLogScreen extends StatefulWidget {
  const AuditLogScreen({super.key});

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  _Filter _filter = _Filter.all;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(AuditItem i) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    final e = i.entry;
    return [
      e.who,
      e.what,
      e.note ?? '',
      i.record,
    ].any((s) => s.toLowerCase().contains(q));
  }

  Future<void> _export(List<AuditItem> shown) async {
    final state = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: auditCsv(shown)));
    state.logAuditExport(shown.length);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Copied ${shown.length} '
            '${shown.length == 1 ? 'entry' : 'entries'} as CSV. '
            'The export is in the log too.',
          ),
        ),
      );
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/admin');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = AppScope.of(context).auditTrail;
    final shown = all.where((i) => _filter.keeps(i) && _matches(i)).toList();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 1000;
          final table = box.maxWidth >= 720;
          const subtitle =
              'Every chart view, change and admin decision. Nobody can edit '
              'or delete entries.';

          final body = ListView(
            padding: table
                ? const EdgeInsets.all(24)
                : const EdgeInsets.fromLTRB(12, 8, 16, 32),
            children: [
              AdminHeader(
                title: 'Audit log',
                subtitle: subtitle,
                backLabel: 'Back',
                onBack: wide ? null : _back,
                actions: [
                  if (table)
                    OutlinedButton.icon(
                      onPressed: shown.isEmpty ? null : () => _export(shown),
                      icon: const Icon(Symbols.download_rounded, size: 18),
                      label: const Text('Export CSV'),
                    )
                  else
                    IconButton(
                      onPressed: shown.isEmpty ? null : () => _export(shown),
                      tooltip: 'Export CSV',
                      icon: const Icon(Symbols.download_rounded),
                      color: NavidColors.forest,
                    ),
                ],
              ),
              Padding(
                padding: EdgeInsets.only(left: table ? 0 : 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    _controls(table),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        shown.length == all.length
                            ? '${all.length} entries'
                            : 'Showing ${shown.length} of ${all.length}',
                        style: jakarta(
                          12,
                          FontWeight.w600,
                          color: NavidColors.muted,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (shown.isEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Nothing matches. Try another filter or search.',
                            textAlign: TextAlign.center,
                            style: jakarta(
                              13,
                              FontWeight.w600,
                              color: NavidColors.muted,
                            ),
                          ),
                        ),
                      )
                    else if (table)
                      _Table(items: shown)
                    else
                      Card(
                        child: Column(
                          children: [
                            for (final (i, item) in shown.indexed) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  indent: 14,
                                  endIndent: 14,
                                ),
                              _PhoneRow(item: item),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: 14),
                    Text(
                      'Logs are kept as Nigeria’s data protection law '
                      '(NDPA 2023) requires. Consult note text never appears here.',
                      textAlign: TextAlign.center,
                      style: jakarta(
                        12,
                        FontWeight.w500,
                        color: NavidColors.muted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          return Scaffold(
            body: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AdminSidebar(current: AdminPage.audit),
                      Expanded(child: SafeArea(child: body)),
                    ],
                  )
                : SafeArea(child: body),
          );
        },
      ),
    );
  }

  Widget _controls(bool table) {
    final search = TextField(
      controller: _search,
      onChanged: (_) => setState(() {}),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search people, patients or actions',
        prefixIcon: const Icon(Symbols.search_rounded),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Symbols.close_rounded),
                onPressed: () => setState(_search.clear),
              ),
      ),
    );
    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final f in _Filter.values)
          ChoiceChip(
            label: Text(f.label),
            selected: _filter == f,
            showCheckmark: false,
            selectedColor: NavidColors.forest,
            backgroundColor: Colors.white,
            side: BorderSide(
              color: _filter == f ? NavidColors.forest : NavidColors.line,
            ),
            labelStyle: jakarta(
              13,
              FontWeight.w600,
              color: _filter == f ? Colors.white : NavidColors.forest,
            ),
            onSelected: (_) => setState(() => _filter = f),
          ),
      ],
    );
    if (!table) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [search, const SizedBox(height: 12), chips],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 320, child: search),
        const SizedBox(width: 16),
        Expanded(child: chips),
      ],
    );
  }
}

(Color, Color) _badgeColors(AuditItem i) => i.isAdmin
    ? (const Color(0xFFE6EEF7), const Color(0xFF1F4A7A))
    : switch (i.entry.kind) {
        AccessKind.emergency => (NavidColors.warnSoft, NavidColors.warn),
        AccessKind.change => (NavidColors.mint, NavidColors.greenDark),
        AccessKind.view => (NavidColors.bg, NavidColors.forest),
      };

class _Badge extends StatelessWidget {
  const _Badge({required this.item});
  final AuditItem item;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _badgeColors(item);
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(item.entry.icon, size: 20, color: fg),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.item});
  final AuditItem item;

  @override
  Widget build(BuildContext context) {
    final em = item.entry.kind == AccessKind.emergency;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        item.entry.note!,
        style: jakarta(
          12,
          em ? FontWeight.w600 : FontWeight.w500,
          color: em ? NavidColors.warn : NavidColors.muted,
          height: 1.4,
        ),
      ),
    );
  }
}

class _Table extends StatelessWidget {
  const _Table({required this.items});
  final List<AuditItem> items;

  @override
  Widget build(BuildContext context) {
    Widget head(String t) =>
        Text(t, style: jakarta(12, FontWeight.w600, color: NavidColors.muted));
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  SizedBox(width: 96, child: head('When')),
                  Expanded(flex: 3, child: head('Who')),
                  Expanded(flex: 4, child: head('What')),
                  Expanded(flex: 2, child: head('Record')),
                ],
              ),
            ),
          ),
          for (final item in items) ...[
            const Divider(height: 1),
            _TableRow(item: item),
          ],
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.item});
  final AuditItem item;

  @override
  Widget build(BuildContext context) {
    final e = item.entry;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 96,
              child: Text(
                e.when,
                style: jakarta(
                  12,
                  FontWeight.w500,
                  color: NavidColors.muted,
                  height: 1.4,
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Badge(item: item),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      e.who,
                      style: jakarta(
                        13,
                        FontWeight.w600,
                        color: NavidColors.ink,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.what,
                    style: jakarta(
                      13,
                      FontWeight.w500,
                      color: NavidColors.ink,
                      height: 1.4,
                    ),
                  ),
                  if (e.note != null) _Note(item: item),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.record,
                    style: jakarta(
                      13,
                      FontWeight.w600,
                      color: NavidColors.forest,
                      height: 1.4,
                    ),
                  ),
                  Text(
                    item.area.label,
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
    );
  }
}

class _PhoneRow extends StatelessWidget {
  const _PhoneRow({required this.item});
  final AuditItem item;

  @override
  Widget build(BuildContext context) {
    final e = item.entry;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Badge(item: item),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.who,
                    style: jakarta(14, FontWeight.w600, color: NavidColors.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    e.what,
                    style: jakarta(13, FontWeight.w500, color: NavidColors.ink),
                  ),
                  if (e.note != null) _Note(item: item),
                  const SizedBox(height: 6),
                  Text(
                    '${item.record} · ${item.area.label}',
                    style: jakarta(
                      12,
                      FontWeight.w600,
                      color: NavidColors.forest,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              e.when,
              textAlign: TextAlign.right,
              style: jakarta(
                11,
                FontWeight.w500,
                color: NavidColors.muted,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
