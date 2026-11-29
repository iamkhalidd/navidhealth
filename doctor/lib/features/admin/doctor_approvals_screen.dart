import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/admin_data.dart';
import 'admin_shell.dart';

/// Admin: approve, reject or ask for documents from doctor applicants.
/// Wide screens show the sidebar, list and detail side by side.
/// Phones show the list, then the detail on its own.
class DoctorApprovalsScreen extends StatefulWidget {
  const DoctorApprovalsScreen({super.key});

  @override
  State<DoctorApprovalsScreen> createState() => _DoctorApprovalsScreenState();
}

class _DoctorApprovalsScreenState extends State<DoctorApprovalsScreen> {
  String? _sel;

  /// On phones: whether the detail is showing instead of the list.
  bool _detail = false;

  void _pick(String id) => setState(() {
    _sel = id;
    _detail = true;
  });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).loadApplicants();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final apps = state.applicants;
    if (apps.isEmpty) return _empty(context, state);
    final cur = apps.firstWhere((a) => a.id == _sel, orElse: () => apps.first);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 1000;
          final twoPane = box.maxWidth >= 720;
          final list = _AppList(
            apps: apps,
            selected: twoPane ? cur.id : null,
            onPick: _pick,
          );
          final detail = _Detail(applicant: cur);
          final subtitle =
              '${state.openApplications} waiting · target: decide within '
              '48 hours · the doctor sees the reason you pick';

          if (!twoPane) {
            return PopScope(
              canPop: !_detail,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) setState(() => _detail = false);
              },
              child: Scaffold(
                body: SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 16, 32),
                    children: [
                      AdminHeader(
                        title: _detail ? cur.name : 'Doctor approvals',
                        subtitle: _detail
                            ? '${cur.specialty} · waiting ${cur.waiting}'
                            : subtitle,
                        backLabel: _detail ? 'Back to applications' : 'Back',
                        onBack: _detail
                            ? () => setState(() => _detail = false)
                            : (context.canPop() ? () => context.pop() : null),
                        actions: [if (!_detail) const _AuditButton()],
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: _detail
                            ? detail
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  list,
                                  const SizedBox(height: 14),
                                  const AdminCard(dark: false),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final main = ListView(
            padding: const EdgeInsets.all(24),
            children: [
              AdminHeader(
                title: 'Doctor approvals',
                subtitle: subtitle,
                backLabel: 'Back',
                onBack: !wide && context.canPop() ? () => context.pop() : null,
                actions: [if (!wide) const _AuditButton()],
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: wide ? 340 : 280, child: list),
                  const SizedBox(width: 20),
                  Expanded(child: detail),
                ],
              ),
            ],
          );
          return Scaffold(
            body: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AdminSidebar(current: AdminPage.approvals),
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

extension on _DoctorApprovalsScreenState {
  /// Live with nobody to show: still loading, an error, or all caught up.
  Widget _empty(BuildContext context, DoctorState state) {
    final error = state.applicantsError;
    final Widget note = !state.applicantsLoaded && error == null
        ? const Center(child: CircularProgressIndicator())
        : Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NavidColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  error ?? 'No doctors waiting',
                  style: jakarta(
                    17,
                    FontWeight.w600,
                    color: error == null
                        ? NavidColors.forest
                        : NavidColors.danger,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  error == null
                      ? 'New applications show up here as soon as a doctor '
                            'applies.'
                      : 'Check your connection and try again.',
                  style: jakarta(14, FontWeight.w500, color: NavidColors.muted),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: state.loadApplicants,
                  child: Text(error == null ? 'Refresh' : 'Try again'),
                ),
              ],
            ),
          );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        final body = ListView(
          padding: const EdgeInsets.all(24),
          children: [
            AdminHeader(
              title: 'Doctor approvals',
              subtitle: 'Target: decide within 48 hours',
              backLabel: 'Back',
              onBack: !wide && context.canPop() ? () => context.pop() : null,
              actions: [if (!wide) const _AuditButton()],
            ),
            const SizedBox(height: 20),
            note,
          ],
        );
        return Scaffold(
          body: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AdminSidebar(current: AdminPage.approvals),
                    Expanded(child: SafeArea(child: body)),
                  ],
                )
              : SafeArea(child: body),
        );
      },
    );
  }
}

class _AppList extends StatelessWidget {
  const _AppList({
    required this.apps,
    required this.selected,
    required this.onPick,
  });

  final List<Applicant> apps;
  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NavidColors.line),
      ),
      child: Column(
        children: [
          for (final (i, a) in apps.indexed) ...[
            if (i > 0) const Divider(height: 1),
            _AppRow(
              applicant: a,
              on: a.id == selected,
              decision: state.decisionFor(a.id)?.decision,
              onTap: () => onPick(a.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _AppRow extends StatelessWidget {
  const _AppRow({
    required this.applicant,
    required this.on,
    required this.decision,
    required this.onTap,
  });

  final Applicant applicant;
  final bool on;
  final Decision? decision;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = applicant;
    final (pill, bg, fg) = switch (decision) {
      final d? => (d.label, d.colors.$1, d.colors.$2),
      null when a.youApproved => (
        'You approved · ${a.approvals} of ${a.needs}',
        NavidColors.mint,
        NavidColors.greenDark,
      ),
      null when a.askedMore => (
        'Asked for more',
        NavidColors.warnSoft,
        NavidColors.warn,
      ),
      null when a.live => (
        'To review',
        NavidColors.mint,
        NavidColors.greenDark,
      ),
      null when a.blocked => (
        'Check failed',
        NavidColors.dangerSoft,
        NavidColors.danger,
      ),
      null => ('Ready', NavidColors.mint, NavidColors.greenDark),
    };
    return Semantics(
      selected: on,
      child: Material(
        color: on ? NavidColors.mint : Colors.white,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: on ? NavidColors.forest : NavidColors.limeSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    a.initials,
                    style: jakarta(
                      14,
                      FontWeight.w600,
                      color: on ? Colors.white : NavidColors.forest,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${a.specialty} · ${a.waiting}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    pill,
                    style: jakarta(11, FontWeight.w600, color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Detail extends StatefulWidget {
  const _Detail({required this.applicant});
  final Applicant applicant;

  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  Applicant get applicant => widget.applicant;
  bool _busy = false;

  /// Demo decides at once; live asks the server and shows its words.
  Future<void> _decide(Decision decision, [String? reason]) async {
    final state = AppScope.read(context);
    if (!applicant.live) {
      state.decideApplication(applicant.id, decision, reason);
      return;
    }
    setState(() => _busy = true);
    try {
      await state.reviewApplicant(applicant.id, decision, reason);
    } on n.ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askReason(
    BuildContext context,
    Decision decision,
    List<String> reasons,
    String initial,
  ) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ReasonDialog(
        title: decision == Decision.rejected
            ? 'Why are you rejecting?'
            : 'Which document do you need?',
        action: decision == Decision.rejected ? 'Reject' : 'Send request',
        reasons: reasons,
        initial: initial,
        danger: decision == Decision.rejected,
      ),
    );
    if (reason == null || !context.mounted) return;
    await _decide(decision, reason);
  }

  @override
  Widget build(BuildContext context) {
    final a = applicant;
    final state = AppScope.of(context);
    final decided = state.decisionFor(a.id);
    final blocked = a.live ? !state.allPassed(a.id) : a.blocked;
    final docs = [
      (
        Symbols.badge_rounded,
        'Practising licence',
        a.waiting == 'Just now'
            ? 'PDF · uploaded just now'
            : 'PDF · uploaded ${a.waiting} ago',
      ),
      (Symbols.id_card_rounded, 'National ID (NIN)', 'Photo · matched'),
      (Symbols.videocam_rounded, 'Selfie video', '6 s · face match 98%'),
    ];
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NavidColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: NavidColors.forest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  a.initials,
                  style: jakarta(18, FontWeight.w600, color: Colors.white),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.name,
                      style: jakarta(
                        19,
                        FontWeight.w600,
                        color: NavidColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${a.specialty} · ${a.meta}',
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (a.live && a.lastReason != null) ...[
            const SizedBox(height: 14),
            Text(
              'Last time: ${a.lastReason}',
              style: jakarta(13, FontWeight.w600, color: NavidColors.warn),
            ),
          ],
          if (!a.live) const SizedBox(height: 18),
          if (!a.live)
            LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 600 ? 3 : 1;
                final w = (box.maxWidth - 12 * (cols - 1)) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final (icon, label, sub) in docs)
                      SizedBox(
                        width: w,
                        child: _DocTile(
                          icon: icon,
                          label: label,
                          sub: sub,
                          compact: cols == 1,
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 18),
          Text(
            'Checks',
            style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
          ),
          const SizedBox(height: 6),
          if (a.live) ...[
            Text(
              'Check each one against the documents the doctor sent.',
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
            for (final c in state.liveChecks)
              _MarkRow(
                label: c.label,
                value: state.markFor(a.id, c.key),
                onPick: decided == null
                    ? (v) => state.setMark(a.id, c.key, v)
                    : null,
              ),
          ] else
            for (final (i, label) in adminChecks.indexed)
              _CheckRow(
                label: label,
                failed: a.fails.contains(i),
                result: a.fails.contains(i) ? a.failResult(i) : 'Passed',
              ),
          const SizedBox(height: 12),
          if (decided == null) ...[
            const Divider(height: 1),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton(
                  onPressed: blocked || _busy || a.youApproved
                      ? null
                      : () => _decide(Decision.approved),
                  style: FilledButton.styleFrom(
                    backgroundColor: NavidColors.lime,
                    foregroundColor: NavidColors.forest,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    textStyle: jakarta(14, FontWeight.w600),
                  ),
                  child: const Text('Approve'),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _askReason(
                          context,
                          Decision.askedMore,
                          askReasons,
                          suggestedAsk(a),
                        ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  child: const Text('Ask for a new document'),
                ),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _askReason(
                          context,
                          Decision.rejected,
                          rejectReasons,
                          rejectReasons.first,
                        ),
                  style: FilledButton.styleFrom(
                    backgroundColor: NavidColors.dangerSoft,
                    foregroundColor: NavidColors.danger,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  child: const Text('Reject'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(
                a.youApproved
                    ? 'You approved. A second admin must approve too.'
                    : blocked
                    ? (a.live
                          ? 'Approve turns on once every check is marked '
                                'passed.'
                          : 'Approve is off until every check passes. Ask '
                                'for a new document instead.')
                    : 'Two people must approve doctors in their first month. '
                          'The second check is done by the medical director.',
                style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
              ),
            ),
          ] else
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: decided.decision.colors.$1,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  decided.text,
                  style: jakarta(
                    13,
                    FontWeight.w600,
                    color: decided.decision.colors.$2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DocTile extends StatelessWidget {
  const _DocTile({
    required this.icon,
    required this.label,
    required this.sub,
    this.compact = false,
  });
  final IconData icon;
  final String label;
  final String sub;

  /// One row with the icon on the left, for narrow screens.
  final bool compact;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      padding: EdgeInsets.all(compact ? 10 : 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F5EF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NavidColors.line),
      ),
      child: compact
          ? Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: NavidColors.line,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 22, color: NavidColors.muted),
                ),
                const SizedBox(width: 12),
                Expanded(child: _texts()),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 52,
                  decoration: BoxDecoration(
                    color: NavidColors.line,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 26, color: NavidColors.muted),
                ),
                const SizedBox(height: 8),
                _texts(),
              ],
            ),
    ),
  );

  Widget _texts() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: jakarta(13, FontWeight.w600, color: NavidColors.ink)),
      const SizedBox(height: 2),
      Text(sub, style: jakarta(12, FontWeight.w500, color: NavidColors.muted)),
    ],
  );
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.failed,
    required this.result,
  });

  final String label;
  final bool failed;
  final String result;

  @override
  Widget build(BuildContext context) {
    final fg = failed ? NavidColors.danger : NavidColors.greenDark;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              failed ? Symbols.error_rounded : Symbols.check_circle_rounded,
              size: 20,
              color: failed ? NavidColors.danger : NavidColors.green,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: jakarta(13, FontWeight.w500, color: NavidColors.ink),
              ),
            ),
            const SizedBox(width: 8),
            Text(result, style: jakarta(12, FontWeight.w600, color: fg)),
          ],
        ),
      ),
    );
  }
}

/// Live: the admin marks one check as passed or failed.
class _MarkRow extends StatelessWidget {
  const _MarkRow({
    required this.label,
    required this.value,
    required this.onPick,
  });

  final String label;
  final bool? value;
  final ValueChanged<bool>? onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(
          switch (value) {
            true => Symbols.check_circle_rounded,
            false => Symbols.error_rounded,
            null => Symbols.radio_button_unchecked_rounded,
          },
          size: 20,
          color: switch (value) {
            true => NavidColors.green,
            false => NavidColors.danger,
            null => NavidColors.faint,
          },
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: jakarta(13, FontWeight.w500, color: NavidColors.ink),
          ),
        ),
        const SizedBox(width: 8),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [
            ButtonSegment(
              value: true,
              label: const Text('Pass'),
              tooltip: '$label: passed',
            ),
            ButtonSegment(
              value: false,
              label: const Text('Fail'),
              tooltip: '$label: failed',
            ),
          ],
          selected: {?value},
          onSelectionChanged: onPick == null
              ? null
              : (v) {
                  if (v.isNotEmpty) onPick!(v.first);
                },
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
        ),
      ],
    ),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.action,
    required this.reasons,
    required this.initial,
    required this.danger,
  });

  final String title;
  final String action;
  final List<String> reasons;
  final String initial;
  final bool danger;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  late String _reason = widget.initial;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'The doctor sees this reason in their SMS and app.',
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
          ),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v ?? _reason),
            child: Column(
              children: [
                for (final r in widget.reasons)
                  RadioListTile<String>(value: r, title: Text(r)),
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
        onPressed: () => Navigator.pop(context, _reason),
        style: widget.danger
            ? FilledButton.styleFrom(
                backgroundColor: NavidColors.danger,
                foregroundColor: Colors.white,
              )
            : null,
        child: Text(widget.action),
      ),
    ],
  );
}

/// Phones and tablets have no sidebar, so the log gets a button.
class _AuditButton extends StatelessWidget {
  const _AuditButton();

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: () => context.push('/admin/audit'),
    tooltip: 'Audit log',
    icon: const Icon(Symbols.history_rounded),
    color: NavidColors.forest,
  );
}
