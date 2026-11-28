import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';

/// Clearly marked stand-in for screens that are designed but not built yet.
class ComingNextScreen extends StatelessWidget {
  const ComingNextScreen({
    super.key,
    required this.title,
    required this.note,
    this.showBack = true,
    this.showSignOut = false,
    this.backTo = '/d/today',
  });

  final String title;
  final String note;
  final bool showBack;
  final bool showSignOut;
  final String backTo;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: NavidColors.surfaceAlt,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: showBack,
        title: Text(title),
        titleTextStyle: text.titleLarge,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: NavidColors.mint,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Icon(
                  Symbols.construction_rounded,
                  size: 36,
                  color: NavidColors.green,
                ),
              ),
              const SizedBox(height: 16),
              Text('Coming next', style: text.headlineSmall),
              const SizedBox(height: 6),
              Text(
                note,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: NavidColors.muted),
              ),
              if (showBack) ...[
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go(backTo),
                  child: const Text('Go back'),
                ),
              ],
              if (showSignOut) ...[
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: () => AppScope.read(context).signOut(),
                  icon: const Icon(Symbols.logout_rounded),
                  label: const Text('Sign out'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
