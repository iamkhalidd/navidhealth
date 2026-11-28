import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// Text size, light or dark, motion and vibration.
class DisplayScreen extends StatelessWidget {
  const DisplayScreen({super.key});

  static const _sizes = <(double?, String)>[
    (null, 'Phone'),
    (1.3, '130%'),
    (1.6, '160%'),
    (2.0, '200%'),
  ];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: pageBar(
        context,
        title: 'Display & accessibility',
        fallback: '/profile',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          _Section(
            label: 'Preview',
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: NavidColors.mint,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'TB',
                      style: jakarta(
                        15,
                        FontWeight.w800,
                        color: NavidColors.forest,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Follow-up with Dr. Tunde Bello',
                          style: jakarta(
                            16,
                            FontWeight.w700,
                            color: NavidColors.ink,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tue 9 Dec · 10:30 AM · video call',
                          style: jakarta(
                            13,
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
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: NavidColors.forest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  'Join call',
                  style: jakarta(15, FontWeight.w700, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _Section(
            title: 'Text size',
            children: [
              Row(
                children: [
                  for (final (i, (v, label)) in _sizes.indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: _Pick(
                        label: label,
                        on: app.textScale == v,
                        onTap: () => app.change(() => app.textScale = v),
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                app.textScale == null
                    ? 'Follows your phone. Screens grow up to 200% without '
                          'cutting off text.'
                    : 'Only for Navid. The preview above shows the new size.',
                style: text.bodySmall?.copyWith(
                  color: NavidColors.muted,
                  height: 1.45,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _Section(
            title: 'Appearance',
            children: [
              for (final (mode, icon, label) in const [
                (
                  ThemeMode.system,
                  Symbols.smartphone_rounded,
                  'Match my phone',
                ),
                (ThemeMode.light, Symbols.light_mode_rounded, 'Light'),
                (ThemeMode.dark, Symbols.dark_mode_rounded, 'Dark'),
              ])
                ChoiceTile(
                  label: label,
                  selected: app.themeMode == mode,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onTap: () {
                    app.change(() => app.themeMode = mode);
                    if (mode == ThemeMode.dark) {
                      showDemoNote(
                        context,
                        'Dark mode is saved but not built in the demo yet.',
                      );
                    }
                  },
                  child: SizedBox(
                    height: 52,
                    child: Row(
                      children: [
                        Icon(
                          icon,
                          size: 22,
                          color: app.themeMode == mode
                              ? NavidColors.forest
                              : NavidColors.muted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: jakarta(
                              14,
                              FontWeight.w700,
                              color: NavidColors.ink,
                            ),
                          ),
                        ),
                        RadioDot(on: app.themeMode == mode),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          RowsCard(
            children: [
              SwitchRow(
                title: 'Reduce motion',
                detail: 'Fewer moving parts. Also follows your phone setting.',
                value: app.reduceMotion,
                onChanged: (v) => app.change(() => app.reduceMotion = v),
              ),
              SwitchRow(
                title: 'Vibrate on important alerts',
                detail: 'For call starts and urgent messages',
                value: app.vibrateAlerts,
                onChanged: (v) => app.change(() => app.vibrateAlerts = v),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const NoteBox(
            icon: Symbols.record_voice_over_rounded,
            text:
                'Navid works with TalkBack and VoiceOver. Every button '
                'says what it does.',
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({this.title, this.label, required this.children});
  final String? title;
  final String? label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: NavidColors.cardShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Semantics(
            header: true,
            child: Text(
              title!,
              style: jakarta(14, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
        if (label != null)
          Text(
            label!,
            style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
          ),
        for (final c in children) ...[const SizedBox(height: 10), c],
      ],
    ),
  );
}

class _Pick extends StatelessWidget {
  const _Pick({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    inMutuallyExclusiveGroup: true,
    checked: on,
    button: true,
    child: Material(
      color: on ? NavidColors.forest : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: on ? BorderSide.none : const BorderSide(color: NavidColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              label,
              style: jakarta(
                13,
                FontWeight.w700,
                color: on ? Colors.white : NavidColors.ink,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
