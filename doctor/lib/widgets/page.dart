import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:navid_ui/navid_ui.dart';

/// Header used by the full-screen pages: a white square back button, a
/// small grey line and the title.
PreferredSizeWidget pageBar(
  BuildContext context, {
  required String title,
  String? eyebrow,
  List<Widget>? actions,
  Widget? leading,
  String fallback = '/d/today',
}) {
  return AppBar(
    backgroundColor: NavidColors.bg,
    surfaceTintColor: Colors.transparent,
    automaticallyImplyLeading: false,
    toolbarHeight: 76,
    leadingWidth: 72,
    titleSpacing: 12,
    leading: Padding(
      padding: const EdgeInsets.only(left: 20),
      child: Center(
        child:
            leading ??
            SquareIconButton(
              tooltip: 'Back',
              icon: Symbols.arrow_back_rounded,
              onPressed: () => leavePage(context, fallback: fallback),
            ),
      ),
    ),
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (eyebrow != null)
          Text(
            eyebrow,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
          ),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: display(20, FontWeight.w800, color: NavidColors.forest),
        ),
      ],
    ),
    actions: [...?actions, const SizedBox(width: 16)],
  );
}

/// Leaves a page: back if there is somewhere to go, else to [fallback].
void leavePage(BuildContext context, {String fallback = '/d/today'}) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}

/// Sticky white bar at the bottom of a page for the main action(s).
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, c) in children.indexed) ...[
                if (i > 0) const SizedBox(height: 10),
                c,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

enum NoteTone { mint, warn, danger, plain }

/// A tinted box with an icon and a short message.
class NoteBox extends StatelessWidget {
  const NoteBox({
    super.key,
    required this.text,
    this.title,
    this.icon = Symbols.info_rounded,
    this.tone = NoteTone.mint,
    this.action,
  });

  final String text;
  final String? title;
  final IconData icon;
  final NoteTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      NoteTone.mint => (NavidColors.mint, NavidColors.green),
      NoteTone.warn => (NavidColors.warnSoft, NavidColors.warn),
      NoteTone.danger => (NavidColors.dangerSoft, NavidColors.danger),
      NoteTone.plain => (NavidColors.surfaceAlt, NavidColors.muted),
    };
    final body = tone == NoteTone.danger ? NavidColors.danger : NavidColors.ink;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: jakarta(
                      14,
                      FontWeight.w600,
                      color: tone == NoteTone.danger
                          ? NavidColors.danger
                          : NavidColors.forest,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  text,
                  style: jakarta(13, FontWeight.w500, color: body, height: 1.4),
                ),
                ?action,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A switch with a title and a line of detail, for use inside a [Card].
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    value: value,
    onChanged: onChanged,
    activeTrackColor: NavidColors.forest,
    title: Text(
      title,
      style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
    ),
    subtitle: Text(
      detail,
      style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
    ),
  );
}

/// Card holding rows with thin dividers between them, with an optional
/// header line.
class RowsCard extends StatelessWidget {
  const RowsCard({
    super.key,
    required this.children,
    this.title,
    this.trailing,
    this.radius = 26,
  });
  final List<Widget> children;
  final String? title;
  final String? trailing;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title!,
                          style: jakarta(
                            14,
                            FontWeight.w800,
                            color: NavidColors.forest,
                          ),
                        ),
                      ),
                    ),
                    if (trailing != null)
                      Text(
                        trailing!,
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: NavidColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
            for (final (i, c) in children.indexed) ...[
              if (i > 0 || title != null)
                const Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: NavidColors.line,
                ),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

/// A selectable tile: white, or mint with a green border when picked.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.child,
    this.radio = true,
    this.danger = false,
    this.padding = const EdgeInsets.all(14),
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// What to draw. Defaults to the label.
  final Widget? child;

  /// One of a group (radio) or on its own (checkbox).
  final bool radio;

  /// Picked tiles turn red instead of green.
  final bool danger;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final on = danger ? NavidColors.dangerBright : NavidColors.forest;
    return Semantics(
      inMutuallyExclusiveGroup: radio,
      checked: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? (danger ? NavidColors.dangerSoft : NavidColors.mint)
            : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: selected ? on : NavidColors.line, width: 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: padding,
              child:
                  child ??
                  Text(
                    label,
                    style: jakarta(
                      14,
                      FontWeight.w600,
                      color: NavidColors.forest,
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Square icon badge used at the start of rows.
class IconBadge extends StatelessWidget {
  const IconBadge(
    this.icon, {
    super.key,
    this.size = 40,
    this.color = NavidColors.mint,
    this.iconColor = NavidColors.green,
  });

  final IconData icon;
  final double size;
  final Color color;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: iconColor, size: size * 0.55),
    );
  }
}

/// Label on the left, value on the right.
class KeyValueLine extends StatelessWidget {
  const KeyValueLine(this.label, this.value, {super.key, this.strong = false});
  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = strong
        ? jakarta(16, FontWeight.w800, color: NavidColors.forest)
        : jakarta(14, FontWeight.w500, color: NavidColors.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: strong
                  ? style
                  : jakarta(14, FontWeight.w700, color: NavidColors.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// Big round tick (or other icon) for "done" states.
class DoneMark extends StatelessWidget {
  const DoneMark({
    super.key,
    this.icon = Symbols.check_rounded,
    this.color = NavidColors.lime,
    this.iconColor = NavidColors.forest,
  });

  final IconData icon;
  final Color color;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Icon(icon, size: 48, weight: 700, color: iconColor),
      ),
    );
  }
}

/// Centered done state: mark, title, message.
class DoneView extends StatelessWidget {
  const DoneView({
    super.key,
    required this.title,
    required this.message,
    this.mark = const DoneMark(),
    this.extra = const [],
  });

  final String title;
  final String message;
  final Widget mark;
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      children: [
        mark,
        const SizedBox(height: 20),
        Text(title, textAlign: TextAlign.center, style: text.headlineSmall),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: NavidColors.muted),
        ),
        ...extra,
      ],
    );
  }
}

/// The round tick on the right of a picked option.
class RadioDot extends StatelessWidget {
  const RadioDot({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? NavidColors.forest : null,
      border: on ? null : Border.all(color: NavidColors.faint, width: 2),
    ),
    child: on
        ? const Icon(Symbols.check_rounded, size: 16, color: Colors.white)
        : null,
  );
}
