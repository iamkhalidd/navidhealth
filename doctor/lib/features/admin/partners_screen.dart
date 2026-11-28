import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/partners_data.dart';
import 'admin_shell.dart';

/// Admin: partner pharmacies and labs. Pause, resume, and review new ones.
/// Roomy screens show a table; phones show one card per partner.
class PartnersScreen extends StatefulWidget {
  const PartnersScreen({super.key});

  @override
  State<PartnersScreen> createState() => _PartnersScreenState();
}

class _PartnersScreenState extends State<PartnersScreen> {
  PartnerType _type = PartnerType.pharmacy;
  bool _adding = false;

  static const _subtitle =
      'Partners scan the prescription code before giving medicine. '
      'Paused partners are hidden from patients.';

  @override
  Widget build(BuildContext context) {
    final rows = demoPartners.where((p) => p.type == _type).toList();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 1000;
          final roomy = box.maxWidth >= 720;
          final tabs = Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in PartnerType.values)
                ChoiceChip(
                  label: Text(t.label),
                  selected: t == _type,
                  onSelected: (_) => setState(() => _type = t),
                  showCheckmark: false,
                  backgroundColor: Colors.white,
                  selectedColor: NavidColors.forest,
                  side: BorderSide(
                    color: t == _type ? NavidColors.forest : NavidColors.line,
                  ),
                  labelStyle: jakarta(
                    13,
                    FontWeight.w600,
                    color: t == _type ? Colors.white : NavidColors.ink,
                  ),
                ),
            ],
          );
          final add = FilledButton.icon(
            onPressed: () => setState(() => _adding = !_adding),
            icon: Icon(
              _adding ? Symbols.close_rounded : Symbols.add_rounded,
              size: 20,
            ),
            label: Text(_adding ? 'Close' : 'Add partner'),
            style: FilledButton.styleFrom(
              backgroundColor: NavidColors.lime,
              foregroundColor: NavidColors.forest,
              minimumSize: const Size(0, 44),
              textStyle: jakarta(14, FontWeight.w600),
            ),
          );
          final body = <Widget>[
            AdminHeader(
              title: 'Pharmacies & labs',
              subtitle: _subtitle,
              backLabel: 'Back',
              onBack: wide
                  ? null
                  : () =>
                        context.canPop() ? context.pop() : context.go('/admin'),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [tabs, add],
            ),
            if (_adding) ...[
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: NavidColors.mint,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    'New partners need: PCN premises licence (pharmacy) or '
                    'MLSCN licence (lab), a named superintendent, bank '
                    'details for payouts, and a test scan of a sample code. '
                    'They stay Pending until all four are in.',
                    style: jakarta(
                      13,
                      FontWeight.w600,
                      color: NavidColors.greenDark,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (roomy)
              _Table(type: _type, rows: rows)
            else
              for (final p in rows) ...[
                _PartnerCard(partner: p),
                const SizedBox(height: 10),
              ],
            if (!wide) ...[
              const SizedBox(height: 14),
              const AdminCard(dark: false),
            ],
          ];
          final main = ListView(
            padding: roomy
                ? const EdgeInsets.all(24)
                : const EdgeInsets.fromLTRB(12, 8, 16, 32),
            children: body,
          );
          return Scaffold(
            body: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AdminSidebar(current: AdminPage.partners),
                      Expanded(child: SafeArea(child: main)),
                    ],
                  )
                : SafeArea(child: main),
          );
        },
      ),
    );
  }
}

(String, Color, Color) _statusLook(PartnerStatus s) => switch (s) {
  PartnerStatus.active => ('Active', NavidColors.mint, NavidColors.greenDark),
  PartnerStatus.paused => (
    'Paused',
    NavidColors.dangerSoft,
    NavidColors.danger,
  ),
  PartnerStatus.pending => ('Pending', NavidColors.warnSoft, NavidColors.warn),
};

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);
  final PartnerStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = _statusLook(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label, style: jakarta(12, FontWeight.w600, color: fg)),
    );
  }
}

/// Pause, Resume or Review, depending on status.
class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.partner});
  final Partner partner;

  Future<void> _pause(BuildContext context) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _PauseDialog(name: partner.name),
    );
    if (reason == null || !context.mounted) return;
    AppScope.read(context).pausePartner(partner.id, reason);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${partner.name} is hidden from patients now.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = AppScope.of(context).partnerStatus(partner.id);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
      textStyle: WidgetStatePropertyAll(jakarta(13, FontWeight.w600)),
    );
    return switch (status) {
      PartnerStatus.paused => FilledButton(
        onPressed: () => AppScope.read(context).resumePartner(partner.id),
        style: style.merge(
          FilledButton.styleFrom(
            backgroundColor: NavidColors.forest,
            foregroundColor: Colors.white,
          ),
        ),
        child: Semantics(
          label: 'Resume ${partner.name}',
          excludeSemantics: true,
          child: const Text('Resume'),
        ),
      ),
      PartnerStatus.active => OutlinedButton(
        onPressed: () => _pause(context),
        style: style.merge(
          OutlinedButton.styleFrom(
            foregroundColor: NavidColors.forest,
            side: const BorderSide(color: NavidColors.lineStrong),
          ),
        ),
        child: Semantics(
          label: 'Pause ${partner.name}',
          excludeSemantics: true,
          child: const Text('Pause'),
        ),
      ),
      PartnerStatus.pending => OutlinedButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _ReviewDialog(partner: partner),
        ),
        style: style.merge(
          OutlinedButton.styleFrom(
            foregroundColor: NavidColors.forest,
            side: const BorderSide(color: NavidColors.lineStrong),
          ),
        ),
        child: Semantics(
          label: 'Review ${partner.name}',
          excludeSemantics: true,
          child: const Text('Review'),
        ),
      ),
    };
  }
}

class _Table extends StatelessWidget {
  const _Table({required this.type, required this.rows});
  final PartnerType type;
  final List<Partner> rows;

  static const _flex = [20, 12, 10, 10, 10];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    Widget cell(int i, Widget child) => Expanded(flex: _flex[i], child: child);
    final head = jakarta(12, FontWeight.w600, color: NavidColors.muted);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NavidColors.line),
      ),
      child: Column(
        children: [
          Container(
            color: const Color(0xFFF3F5EF),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                cell(0, Text('Name', style: head)),
                cell(1, Text('Area', style: head)),
                cell(2, Text(type.countLabel, style: head)),
                cell(3, Text(type.timeLabel, style: head)),
                cell(4, Text('Status', style: head)),
                SizedBox(width: 110, child: Text('Action', style: head)),
              ],
            ),
          ),
          for (final p in rows)
            Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: NavidColors.line)),
              ),
              child: Row(
                children: [
                  cell(
                    0,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: jakarta(
                            14,
                            FontWeight.w600,
                            color: NavidColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          p.note,
                          style: jakarta(
                            12,
                            FontWeight.w500,
                            color: p.late
                                ? NavidColors.danger
                                : NavidColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  cell(
                    1,
                    Text(
                      p.area,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.ink,
                      ),
                    ),
                  ),
                  cell(
                    2,
                    Text(
                      p.count,
                      style: jakarta(
                        13,
                        FontWeight.w600,
                        color: NavidColors.ink,
                      ),
                    ),
                  ),
                  cell(
                    3,
                    Text(
                      p.time,
                      style: jakarta(
                        13,
                        p.late ? FontWeight.w600 : FontWeight.w500,
                        color: p.late ? NavidColors.danger : NavidColors.ink,
                      ),
                    ),
                  ),
                  cell(
                    4,
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _StatusPill(state.partnerStatus(p.id)),
                    ),
                  ),
                  SizedBox(
                    width: 110,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _ActionButton(partner: p),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PartnerCard extends StatelessWidget {
  const _PartnerCard({required this.partner});
  final Partner partner;

  @override
  Widget build(BuildContext context) {
    final p = partner;
    final state = AppScope.of(context);
    final muted = jakarta(12, FontWeight.w500, color: NavidColors.muted);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NavidColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  p.name,
                  style: jakarta(15, FontWeight.w600, color: NavidColors.ink),
                ),
              ),
              const SizedBox(width: 8),
              _StatusPill(state.partnerStatus(p.id)),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${p.area} · ${p.note}',
            style: jakarta(
              12,
              FontWeight.w500,
              color: p.late ? NavidColors.danger : NavidColors.muted,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.type.countLabel, style: muted),
                    Text(
                      p.count,
                      style: jakarta(
                        14,
                        FontWeight.w600,
                        color: NavidColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.type.timeLabel, style: muted),
                    Text(
                      p.time,
                      style: jakarta(
                        14,
                        FontWeight.w600,
                        color: p.late ? NavidColors.danger : NavidColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              _ActionButton(partner: p),
            ],
          ),
        ],
      ),
    );
  }
}

class _PauseDialog extends StatefulWidget {
  const _PauseDialog({required this.name});
  final String name;

  @override
  State<_PauseDialog> createState() => _PauseDialogState();
}

class _PauseDialogState extends State<_PauseDialog> {
  String? _reason;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Pause ${widget.name}?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Patients stop seeing this partner at once. Open orders are '
            'moved to the nearest active partner.',
            style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
          ),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (r) => setState(() => _reason = r),
            child: Column(
              children: [
                for (final r in pauseReasons)
                  RadioListTile<String>(
                    value: r,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeColor: NavidColors.green,
                    title: Text(
                      r,
                      style: jakarta(
                        14,
                        FontWeight.w600,
                        color: NavidColors.ink,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _reason == null
            ? null
            : () => Navigator.pop(context, _reason),
        style: FilledButton.styleFrom(backgroundColor: NavidColors.danger),
        child: const Text('Pause partner'),
      ),
    ],
  );
}

class _ReviewDialog extends StatelessWidget {
  const _ReviewDialog({required this.partner});
  final Partner partner;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final got = state.receivedFor(partner.id);
    final live = state.partnerStatus(partner.id) != PartnerStatus.pending;
    final ready = got.length == Requirement.values.length;
    return AlertDialog(
      title: Text('Review ${partner.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Goes live only when all four are in.',
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
            const SizedBox(height: 8),
            for (final r in Requirement.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      got.contains(r)
                          ? Symbols.check_circle_rounded
                          : Symbols.radio_button_unchecked_rounded,
                      fill: got.contains(r) ? 1 : 0,
                      size: 22,
                      color: got.contains(r)
                          ? NavidColors.greenDark
                          : NavidColors.warn,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.label,
                            style: jakarta(
                              14,
                              FontWeight.w600,
                              color: NavidColors.ink,
                            ),
                          ),
                          Text(
                            got.contains(r) ? r.hint : 'Missing · ${r.hint}',
                            style: jakarta(
                              12,
                              FontWeight.w500,
                              color: NavidColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!got.contains(r) && !live)
                      TextButton(
                        onPressed: () =>
                            AppScope.read(context).markReceived(partner.id, r),
                        child: Semantics(
                          label: 'Mark ${r.label} received',
                          excludeSemantics: true,
                          child: const Text('Mark received'),
                        ),
                      ),
                  ],
                ),
              ),
            if (live) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  '${partner.name} is live. Patients can see it now.',
                  style: jakarta(
                    13,
                    FontWeight.w600,
                    color: NavidColors.greenDark,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(live ? 'Done' : 'Close'),
        ),
        if (!live)
          FilledButton(
            onPressed: ready
                ? () => AppScope.read(context).activatePartner(partner.id)
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: NavidColors.lime,
              foregroundColor: NavidColors.forest,
            ),
            child: const Text('Make live'),
          ),
      ],
    );
  }
}
