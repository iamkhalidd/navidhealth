import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../admin_shell.dart';

/// Page frame for the live admin screens: the sidebar on wide screens, a
/// back button on narrow ones.
class LivePage extends StatelessWidget {
  const LivePage({
    super.key,
    required this.page,
    required this.title,
    required this.subtitle,
    required this.children,
    this.actions = const [],
  });

  final AdminPage page;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        final roomy = box.maxWidth >= 720;
        final main = ListView(
          padding: roomy
              ? const EdgeInsets.all(24)
              : const EdgeInsets.fromLTRB(12, 8, 16, 32),
          children: [
            AdminHeader(
              title: title,
              subtitle: subtitle,
              backLabel: 'Back',
              actions: actions,
              onBack: wide
                  ? null
                  : () =>
                        context.canPop() ? context.pop() : context.go('/admin'),
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        );
        return Scaffold(
          body: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminSidebar(current: page),
                    Expanded(child: SafeArea(child: main)),
                  ],
                )
              : SafeArea(child: main),
        );
      },
    ),
  );
}

/// A row of choice chips in the admin style.
class LiveChips<T> extends StatelessWidget {
  const LiveChips({
    super.key,
    required this.values,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final List<T> values;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final v in values)
        ChoiceChip(
          label: Text(label(v)),
          selected: v == value,
          onSelected: (_) => onChanged(v),
          showCheckmark: false,
          backgroundColor: Colors.white,
          selectedColor: NavidColors.forest,
          side: BorderSide(
            color: v == value ? NavidColors.forest : NavidColors.line,
          ),
          labelStyle: jakarta(
            13,
            FontWeight.w600,
            color: v == value ? Colors.white : NavidColors.ink,
          ),
        ),
    ],
  );
}

class LivePill extends StatelessWidget {
  const LivePill(this.text, this.bg, this.fg, {super.key});
  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(text, style: jakarta(11, FontWeight.w600, color: fg)),
  );
}

/// A white card with the admin border.
class LiveCard extends StatelessWidget {
  const LiveCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: NavidColors.line),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// Loading, an error with Try again, or a quiet empty note.
class LiveStatus extends StatelessWidget {
  const LiveStatus({
    super.key,
    this.loading = false,
    this.error,
    this.empty,
    this.onRetry,
  });

  final bool loading;
  final String? error;
  final String? empty;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return LiveCard(
      child: Row(
        children: [
          Expanded(
            child: Text(
              error ?? empty ?? '',
              style: jakarta(
                13,
                FontWeight.w600,
                color: error == null ? NavidColors.muted : NavidColors.danger,
              ),
            ),
          ),
          if (error != null && onRetry != null)
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

/// Shows [text] in a snack bar, replacing any that is up.
void liveSnack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

/// Runs [job], showing an API error in a snack bar. True when it worked.
Future<bool> liveTry(BuildContext context, Future<void> Function() job) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await job();
    return true;
  } on n.ApiException catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

/// Asks for a short reason. Null when cancelled.
Future<String?> askReason(
  BuildContext context, {
  required String title,
  required String label,
  required String action,
}) => showDialog<String>(
  context: context,
  builder: (_) => _ReasonDialog(title: title, label: label, action: action),
);

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.label,
    required this.action,
  });
  final String title;
  final String label;
  final String action;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _c,
      autofocus: true,
      minLines: 1,
      maxLines: 3,
      textCapitalization: TextCapitalization.sentences,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(labelText: widget.label),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _c.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _c.text.trim()),
        child: Text(widget.action),
      ),
    ],
  );
}

/// A label and value line on a detail card.
class LiveRow extends StatelessWidget {
  const LiveRow(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
          ),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? '—' : value,
            style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
          ),
        ),
      ],
    ),
  );
}

/// A card heading.
class LiveHeading extends StatelessWidget {
  const LiveHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
  );
}

/// Colours for an account status pill.
LivePill liveStatusPill(String status, String label) {
  final (bg, fg) = switch (status) {
    'approved' || 'active' => (NavidColors.mint, NavidColors.greenDark),
    'suspended' || 'rejected' => (NavidColors.dangerSoft, NavidColors.danger),
    'deletion_pending' ||
    'more_info' ||
    'applied' => (NavidColors.warnSoft, NavidColors.warn),
    _ => (const Color(0xFFEFF3F0), NavidColors.muted),
  };
  return LivePill(label, bg, fg);
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// A short local date and time, like "3 Dec, 14:05".
String liveWhen(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.day} ${_months[l.month - 1]}, ${two(l.hour)}:${two(l.minute)}';
}
