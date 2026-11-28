import 'dart:async';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// The big icon, title and line of help used by every empty or problem
/// state (S- boards). [tone] picks the icon tile colours.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.tone = EmptyTone.calm,
    this.children = const [],
  });

  final IconData icon;
  final String title;

  /// Plain text, or a [TextSpan] list for a bold part.
  final Object body;
  final EmptyTone tone;

  /// Shown under the text, centred (chips, a status pill).
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      EmptyTone.calm => (NavidColors.mint, NavidColors.forest),
      EmptyTone.warn => (NavidColors.warnSoft, NavidColors.warn),
      EmptyTone.danger => (NavidColors.dangerSoft, NavidColors.danger),
    };
    final bodyStyle = jakarta(
      15,
      FontWeight.w500,
      color: NavidColors.muted,
      height: 1.55,
    );
    final body = this.body;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(32),
              ),
              child: Icon(icon, size: 44, color: fg),
            ),
          ),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: display(
                22,
                FontWeight.w800,
                color: NavidColors.forest,
              ).copyWith(height: 1.25, letterSpacing: -0.7),
            ),
          ),
          const SizedBox(height: 14),
          if (body is List<InlineSpan>)
            Text.rich(
              TextSpan(children: body),
              textAlign: TextAlign.center,
              style: bodyStyle,
            )
          else
            Text('$body', textAlign: TextAlign.center, style: bodyStyle),
          if (children.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: children,
            ),
          ],
        ],
      ),
    );
  }
}

enum EmptyTone { calm, warn, danger }

/// A small rounded status pill: amber "Running late", green "Calling back".
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.icon,
    required this.label,
    this.tone = EmptyTone.warn,
  });

  final IconData icon;
  final String label;
  final EmptyTone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      EmptyTone.calm => (NavidColors.mint, NavidColors.green),
      EmptyTone.warn => (NavidColors.warnSoft, NavidColors.warn),
      EmptyTone.danger => (NavidColors.dangerSoft, NavidColors.danger),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label, style: jakarta(13, FontWeight.w700, color: fg)),
          ),
        ],
      ),
    );
  }
}

/// A white card of icon rows with hairlines between them (trust signals,
/// device checks, other options).
class InfoRows extends StatelessWidget {
  const InfoRows({super.key, required this.rows});
  final List<InfoRow> rows;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      boxShadow: NavidColors.cardShadow,
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, color: NavidColors.line),
            r,
          ],
        ],
      ),
    ),
  );
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 24, color: NavidColors.forest),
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
                  subtitle,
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
          if (trailing != null)
            trailing!
          else if (onTap != null)
            const Icon(
              Symbols.chevron_right_rounded,
              size: 22,
              color: NavidColors.muted,
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

/// A grey block standing in for content that's still loading.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: NavidColors.line,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Shows [child] only after [delay], so fast loads never flash a skeleton.
class DelayedShow extends StatefulWidget {
  const DelayedShow({
    super.key,
    required this.child,
    this.delay = const Duration(milliseconds: 300),
  });

  final Widget child;
  final Duration delay;

  @override
  State<DelayedShow> createState() => _DelayedShowState();
}

class _DelayedShowState extends State<DelayedShow> {
  bool _show = false;
  late final Timer _timer = Timer(widget.delay, () {
    if (mounted) setState(() => _show = true);
  });

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _show ? widget.child : const SizedBox.shrink();
}

/// The amber "You're offline" strip shown at the top of screens.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({
    super.key,
    this.label = 'You’re offline · showing saved info',
    this.icon = Symbols.wifi_off_rounded,
  });

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: NavidColors.warnSoft,
      child: Row(
        children: [
          Icon(icon, size: 18, color: NavidColors.warn),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: jakarta(13, FontWeight.w700, color: NavidColors.warn),
            ),
          ),
        ],
      ),
    ),
  );
}
