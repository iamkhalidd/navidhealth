import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/admin_data.dart';
import '../../data/overview_data.dart';
import 'admin_shell.dart';

/// Admin home: key numbers against targets, the booking funnel and the
/// queues that need a person.
class AdminOverviewScreen extends StatefulWidget {
  const AdminOverviewScreen({super.key});

  @override
  State<AdminOverviewScreen> createState() => _AdminOverviewScreenState();
}

class _AdminOverviewScreenState extends State<AdminOverviewScreen> {
  Period _period = Period.today;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        final roomy = box.maxWidth >= 720;
        final body = ListView(
          padding: roomy
              ? const EdgeInsets.all(24)
              : const EdgeInsets.fromLTRB(12, 8, 16, 32),
          children: [
            AdminHeader(
              title: 'Overview',
              subtitle:
                  'Numbers match the success metrics board. Targets in grey.',
              backLabel: 'Back',
              onBack: !wide && context.canPop() ? () => context.pop() : null,
              actions: [
                if (!wide)
                  IconButton(
                    onPressed: () => context.push('/admin/audit'),
                    tooltip: 'Audit log',
                    icon: const Icon(Symbols.history_rounded),
                    color: NavidColors.forest,
                  ),
              ],
            ),
            Padding(
              padding: EdgeInsets.only(left: roomy ? 0 : 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  _PeriodPicker(
                    value: _period,
                    onPick: (p) => setState(() => _period = p),
                  ),
                  const SizedBox(height: 16),
                  _KpiGrid(period: _period),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, inner) {
                      const funnelMin = 480.0, queuesMin = 320.0;
                      final funnel = _Funnel(period: _period);
                      const queues = _Queues();
                      if (inner.maxWidth < funnelMin + queuesMin + 20) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            funnel,
                            const SizedBox(height: 20),
                            queues,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: funnel),
                          const SizedBox(width: 20),
                          const Expanded(flex: 2, child: queues),
                        ],
                      );
                    },
                  ),
                  if (!wide) ...[
                    const SizedBox(height: 20),
                    const AdminCard(dark: false),
                  ],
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
                    const AdminSidebar(current: AdminPage.overview),
                    Expanded(child: SafeArea(child: body)),
                  ],
                )
              : SafeArea(child: body),
        );
      },
    ),
  );
}

class _PeriodPicker extends StatelessWidget {
  const _PeriodPicker({required this.value, required this.onPick});
  final Period value;
  final ValueChanged<Period> onPick;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Period',
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final p in Period.values)
          ChoiceChip(
            label: Text(p.label),
            selected: value == p,
            showCheckmark: false,
            selectedColor: NavidColors.forest,
            backgroundColor: Colors.white,
            side: BorderSide(
              color: value == p ? NavidColors.forest : NavidColors.line,
            ),
            labelStyle: jakarta(
              13,
              FontWeight.w600,
              color: value == p ? Colors.white : NavidColors.forest,
            ),
            onSelected: (_) => onPick(p),
          ),
      ],
    ),
  );
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.period});
  final Period period;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 12.0;
      final min = box.maxWidth < 600 ? 150.0 : 200.0;
      final cols = ((box.maxWidth + gap) / (min + gap)).floor().clamp(
        1,
        kpis.length,
      );
      // Balance the rows, then let short rows stretch: 5 cards on room
      // for 4 become 3 + 2, never 4 + 1.
      final rows = (kpis.length / cols).ceil();
      final per = (kpis.length / rows).ceil();
      final values = kpiValues[period]!;
      final cards = [
        for (final (i, k) in kpis.indexed)
          _KpiCard(kpi: k, value: values[i], onTrack: k.onTrack[period.index]),
      ];
      return Column(
        children: [
          for (var r = 0; r < rows; r++) ...[
            if (r > 0) const SizedBox(height: gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (j, c)
                      in cards.skip(r * per).take(per).indexed) ...[
                    if (j > 0) const SizedBox(width: gap),
                    Expanded(child: c),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.kpi,
    required this.value,
    required this.onTrack,
  });
  final Kpi kpi;
  final String value;
  final bool onTrack;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      constraints: const BoxConstraints(minHeight: 128),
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
              Icon(kpi.icon, size: 18, color: NavidColors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  kpi.label,
                  style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: jakarta(28, FontWeight.w600, color: NavidColors.forest),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                kpi.target,
                style: jakarta(12, FontWeight.w600, color: NavidColors.muted),
              ),
              Text(
                onTrack ? 'On track' : 'Off target',
                style: jakarta(
                  12,
                  FontWeight.w600,
                  color: onTrack ? NavidColors.greenDark : NavidColors.danger,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: NavidColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: jakarta(17, FontWeight.w600, color: NavidColors.forest),
          ),
        ),
        const SizedBox(height: 14),
        child,
      ],
    ),
  );
}

class _Funnel extends StatelessWidget {
  const _Funnel({required this.period});
  final Period period;

  @override
  Widget build(BuildContext context) {
    final counts = funnelCounts[period]!;
    final drop = biggestDrop(counts);
    final top = counts.first;
    return _Panel(
      title: 'Booking funnel',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, label) in funnelSteps.indexed) ...[
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: jakarta(
                            13,
                            FontWeight.w600,
                            color: NavidColors.ink,
                          ),
                        ),
                      ),
                      Text(
                        '${withCommas(counts[i])} · '
                        '${(counts[i] / top * 100).round()}%',
                        style: jakarta(
                          13,
                          FontWeight.w500,
                          color: NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: counts[i] / top,
                        minHeight: 14,
                        backgroundColor: NavidColors.mint,
                        color: i == drop
                            ? const Color(0xFFE0A030)
                            : NavidColors.lime,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: NavidColors.warnSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              drop == 2
                  ? 'Biggest drop is at payment. Check which method failed '
                        'in Support before changing the screen.'
                  : 'Biggest drop is at “${funnelSteps[drop]}”.',
              style: jakarta(
                12,
                FontWeight.w600,
                color: NavidColors.warn,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Queues extends StatelessWidget {
  const _Queues();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final open = state.applicants
        .where((a) => state.decisionFor(a.id) == null)
        .toList();
    final demoOpen = open.where((a) => demoApplicants.contains(a));
    final oldest = demoOpen.isNotEmpty ? demoOpen.first : open.lastOrNull;
    final n = open.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Needs a person',
            style: jakarta(17, FontWeight.w600, color: NavidColors.forest),
          ),
        ),
        const SizedBox(height: 12),
        _QueueCard(
          icon: Symbols.verified_user_rounded,
          title: n == 0
              ? 'No doctors to review'
              : '$n ${n == 1 ? 'doctor' : 'doctors'} to review',
          sub: oldest == null
              ? 'All caught up · target 48 h'
              : 'Oldest waiting ${oldest.waiting} · target 48 h',
          onTap: () => context.push('/admin/doctors'),
        ),
        const SizedBox(height: 12),
        _QueueCard(
          icon: Symbols.support_agent_rounded,
          title: '${state.openTickets} open tickets',
          sub:
              '${state.urgentTickets} urgent · '
              '${state.refundRequests} refund requests',
          onTap: () => context.push('/admin/support'),
        ),
        const SizedBox(height: 12),
        _QueueCard(
          icon: Symbols.local_pharmacy_rounded,
          title: switch (state.partnerIssues) {
            0 => 'No partner issues',
            1 => '1 partner issue',
            final n => '$n partner issues',
          },
          sub:
              '${state.pausedPartners} paused · '
              '${state.latePartners} running late',
          onTap: () => context.push('/admin/partners'),
        ),
      ],
    );
  }
}

class _QueueCard extends StatelessWidget {
  const _QueueCard({
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: NavidColors.line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: NavidColors.mint,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: NavidColors.forest),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: jakarta(15, FontWeight.w600, color: NavidColors.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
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
              size: 22,
              color: NavidColors.muted,
            ),
          ],
        ),
      ),
    ),
  );
}
