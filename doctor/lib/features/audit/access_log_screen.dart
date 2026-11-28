import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/audit_data.dart';

/// Who opened or changed this patient's chart. Read only.
class AccessLogScreen extends StatefulWidget {
  const AccessLogScreen({super.key, required this.patientId});
  final String patientId;

  @override
  State<AccessLogScreen> createState() => _AccessLogScreenState();
}

class _AccessLogScreenState extends State<AccessLogScreen> {
  AccessKind? _filter;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (!app.isDemo) app.loadAudit();
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/d/patient/${widget.patientId}');
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: _content(context),
  );

  Widget _content(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.findPatient(widget.patientId);
    if (p == null && !app.auditLoaded && app.auditError == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (p == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(
            'We couldn’t find that patient.',
            style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
          ),
        ),
      );
    }
    final all = app.accessFor(p.id);
    final navidId = app.chartOf(p.id).navidId;
    final shown = all.where((e) => _filter == null || e.kind == _filter);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Row(
              children: [
                SquareIconButton(
                  onPressed: _back,
                  tooltip: 'Back to chart',
                  icon: Symbols.arrow_back_rounded,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [p.name, if (navidId.isNotEmpty) navidId].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          12,
                          FontWeight.w700,
                          color: NavidColors.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Semantics(
                        header: true,
                        child: Text(
                          'Who opened this chart',
                          style: display(
                            20,
                            FontWeight.w800,
                            color: NavidColors.forest,
                          ).copyWith(letterSpacing: -0.6),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SquareIconButton(
                  onPressed: () => showDemoNote(
                    context,
                    'Only admins can export the log as CSV.',
                  ),
                  tooltip: 'Export log',
                  icon: Symbols.download_rounded,
                ),
              ],
            ),
            Padding(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: NavidColors.forest,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Symbols.shield_lock_rounded,
                          size: 20,
                          color: NavidColors.lime,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            app.isDemo
                                ? 'Every view and change is logged. Nobody can '
                                      'edit or delete these entries. '
                                      '${p.firstName} can see this list in '
                                      'the Navid app.'
                                : 'Every view and change is logged. Nobody can '
                                      'edit or delete these entries. This list '
                                      'shows your own entries. '
                                      '${p.firstName} sees everyone’s in the '
                                      'Navid app.',
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: NavidColors.limeSoft,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (label, kind) in [
                          ('All', null),
                          for (final k in AccessKind.values) (k.label, k),
                        ]) ...[
                          ChoiceChip(
                            label: Text(label),
                            selected: _filter == kind,
                            showCheckmark: false,
                            selectedColor: NavidColors.forest,
                            backgroundColor: Colors.white,
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: _filter == kind
                                    ? NavidColors.forest
                                    : NavidColors.lineStrong,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            ),
                            labelStyle: jakarta(
                              13,
                              FontWeight.w700,
                              color: _filter == kind
                                  ? Colors.white
                                  : NavidColors.forest,
                            ),
                            onSelected: (_) => setState(() => _filter = kind),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (app.auditError case final error?) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            error,
                            style: jakarta(
                              13,
                              FontWeight.w600,
                              color: NavidColors.danger,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: app.loadAudit,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (!app.auditLoaded && app.auditError == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: NavidColors.cardShadow,
                      ),
                      child: shown.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _filter == null
                                    ? 'No one has opened this chart yet.'
                                    : 'No ${_filter!.label.toLowerCase()} '
                                          'entries.',
                                textAlign: TextAlign.center,
                                style: jakarta(
                                  13,
                                  FontWeight.w600,
                                  color: NavidColors.muted,
                                ),
                              ),
                            )
                          : Column(
                              children: [
                                for (final (i, e) in shown.indexed) ...[
                                  if (i > 0)
                                    const Divider(
                                      height: 1,
                                      indent: 14,
                                      endIndent: 14,
                                      color: NavidColors.line,
                                    ),
                                  _EntryRow(entry: e),
                                ],
                              ],
                            ),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    'Logs are kept as Nigeria’s data protection law '
                    '(NDPA 2023) requires.',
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
        ),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry});
  final AccessEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final em = e.kind == AccessKind.emergency;
    final (bg, fg) = switch (e.kind) {
      AccessKind.emergency => (NavidColors.warnSoft, NavidColors.warn),
      AccessKind.change => (NavidColors.mint, NavidColors.greenDark),
      AccessKind.view => (NavidColors.bg, NavidColors.forest),
    };
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(e.icon, size: 20, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.who,
                    style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    e.what,
                    style: jakarta(
                      13,
                      FontWeight.w500,
                      color: NavidColors.ink,
                      height: 1.4,
                    ),
                  ),
                  if (e.note != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      e.note!,
                      style: jakarta(
                        12,
                        em ? FontWeight.w700 : FontWeight.w500,
                        color: em ? NavidColors.warn : NavidColors.muted,
                      ),
                    ),
                  ],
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
