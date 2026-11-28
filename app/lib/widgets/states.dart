import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../app/tokens.dart';
import 'common.dart';

/// The red "call 112" card shown on problem screens, so an emergency is
/// never stuck behind a bad connection or a busy queue.
class EmergencyLine extends StatelessWidget {
  const EmergencyLine({
    super.key,
    this.title = 'Emergency? Call 112',
    this.subtitle = 'Works without data or airtime',
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Material(
    color: NavidColors.dangerSoft,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => showDemoNote(
        context,
        'Calling is not connected in the demo. Dial 112 on your phone.',
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            const Icon(
              Symbols.emergency_rounded,
              size: 24,
              color: NavidColors.danger,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: jakarta(
                      14,
                      FontWeight.w800,
                      color: NavidColors.danger,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: jakarta(12, FontWeight.w500, color: NavidColors.ink),
                  ),
                ],
              ),
            ),
            const Icon(
              Symbols.call_rounded,
              size: 22,
              color: NavidColors.danger,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Full-screen "No internet connection" state with a retry and a way into
/// the records saved on the phone.
class NoInternet extends StatelessWidget {
  const NoInternet({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EmptyState(
          icon: Symbols.wifi_off_rounded,
          tone: EmptyTone.warn,
          title: 'No internet connection',
          body:
              'Navid needs a connection to find doctors and start consults. '
              'Your saved records still open without one.',
        ),
        const SizedBox(height: 20),
        const EmergencyLine(),
        const SizedBox(height: 20),
        FilledButton(onPressed: onRetry, child: const Text('Try again')),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => context.go('/health'),
          child: const Text('Open saved records'),
        ),
      ],
    ),
  );
}
