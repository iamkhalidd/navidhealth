import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// Who opened the patient's records, their data choices, export and delete.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  /// Saves the switch straight away and offers an undo.
  void _toggle(
    BuildContext context,
    String name,
    bool value,
    void Function(AppState app, bool v) set,
  ) {
    final app = AppScope.read(context);
    app.change(() => set(app, value));
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('$name ${value ? 'on' : 'off'}. Saved.'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => app.change(() => set(app, !value)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: pageBar(
        context,
        title: 'Privacy & your data',
        fallback: '/profile',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          if (!app.isDemo)
            const _AccessLog()
          else
            RowsCard(
              title: 'Who opened your records',
              trailing: 'Last 7 days',
              children: [
                for (final (who, why, date, warn) in const [
                  (
                    'Dr. Tunde Bello · Cardiologist',
                    'Your consult today',
                    'Today',
                    false,
                  ),
                  (
                    'Dr. Ifeoma Nwosu · On-call GP',
                    'Emergency access: “Urgent call with chest pain”',
                    '22 Nov',
                    true,
                  ),
                  (
                    'Navid support',
                    'Payments only. Can’t see medical notes.',
                    '20 Nov',
                    false,
                  ),
                ])
                  ListTile(
                    leading: IconBadge(
                      warn
                          ? Symbols.emergency_rounded
                          : Symbols.visibility_rounded,
                      color: warn ? NavidColors.warnSoft : NavidColors.mint,
                      iconColor: warn ? NavidColors.warn : NavidColors.green,
                    ),
                    title: Text(
                      who,
                      style: jakarta(
                        13,
                        FontWeight.w700,
                        color: NavidColors.ink,
                      ),
                    ),
                    subtitle: Text(
                      why,
                      style: jakarta(
                        13,
                        FontWeight.w500,
                        color: warn ? NavidColors.warn : NavidColors.muted,
                      ),
                    ),
                    trailing: Text(date, style: text.bodySmall),
                  ),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => showDemoNote(
                context,
                'Reporting is not connected in the demo.',
              ),
              child: const Text('Something looks wrong? Tell us'),
            ),
          ),
          const SizedBox(height: 8),
          RowsCard(
            title: 'Your choices',
            children: [
              SwitchRow(
                title: 'Send visit notes to my usual doctor',
                detail: 'Dr. Kemi Adeyemi gets a copy of each summary.',
                value: app.shareWithGp,
                onChanged: (v) => _toggle(
                  context,
                  'Sharing notes',
                  v,
                  (a, v) => a.shareWithGp = v,
                ),
              ),
              SwitchRow(
                title: 'AI notes during consults',
                detail: 'Drafts notes for your doctor. Audio deleted after.',
                value: app.aiNotes,
                onChanged: (v) =>
                    _toggle(context, 'AI notes', v, (a, v) => a.aiNotes = v),
              ),
              SwitchRow(
                title: 'Allow call recording',
                detail: 'Your doctor still asks you each time.',
                value: app.recordConsults,
                onChanged: (v) => _toggle(
                  context,
                  'Call recording',
                  v,
                  (a, v) => a.recordConsults = v,
                ),
              ),
              SwitchRow(
                title: 'Help medical research',
                detail: 'Only with your name and details removed.',
                value: app.helpResearch,
                onChanged: (v) => _toggle(
                  context,
                  'Research',
                  v,
                  (a, v) => a.helpResearch = v,
                ),
              ),
              SwitchRow(
                title: 'Health tips and offers',
                detail: 'By SMS or WhatsApp. Never sold to others.',
                value: app.healthTips,
                onChanged: (v) => _toggle(
                  context,
                  'Health tips',
                  v,
                  (a, v) => a.healthTips = v,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          RowsCard(
            children: [
              ListTile(
                leading: const IconBadge(Symbols.download_rounded),
                title: Text(
                  'Download my data',
                  style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
                ),
                subtitle: Text(
                  'Records, prescriptions, messages, payments',
                  style: text.bodySmall,
                ),
                trailing: const Icon(
                  Symbols.chevron_right_rounded,
                  color: NavidColors.muted,
                ),
                onTap: () => context.push('/export'),
              ),
              ListTile(
                leading: const IconBadge(
                  Symbols.delete_rounded,
                  color: NavidColors.dangerSoft,
                  iconColor: NavidColors.danger,
                ),
                title: Text(
                  'Delete my account',
                  style: jakarta(
                    14,
                    FontWeight.w700,
                    color: NavidColors.danger,
                  ),
                ),
                subtitle: Text(
                  'You have 30 days to change your mind',
                  style: text.bodySmall,
                ),
                trailing: const Icon(
                  Symbols.chevron_right_rounded,
                  color: NavidColors.muted,
                ),
                onTap: () => context.push('/delete'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Protected under the Nigeria Data Protection Act 2023.',
            textAlign: TextAlign.center,
            style: jakarta(
              12,
              FontWeight.w500,
              color: NavidColors.muted,
              height: 1.5,
            ),
          ),
          Align(
            child: TextButton(
              onPressed: () => showDemoNote(
                context,
                'The privacy policy is not in the demo.',
              ),
              child: const Text('Privacy policy'),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccessLog extends StatefulWidget {
  const _AccessLog();

  @override
  State<_AccessLog> createState() => _AccessLogState();
}

class _AccessLogState extends State<_AccessLog> {
  late Future<AccessLogPage> _page = AppScope.read(context).api!.accessLog();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FutureBuilder(
      future: _page,
      builder: (context, snap) {
        if (snap.hasError) {
          final e = snap.error;
          return NoteBox(
            tone: NoteTone.warn,
            icon: Symbols.wifi_off_rounded,
            text: e is ApiException ? e.message : 'Couldn’t load the list.',
            action: TextButton(
              onPressed: () => setState(
                () => _page = AppScope.read(context).api!.accessLog(),
              ),
              child: const Text('Try again'),
            ),
          );
        }
        final page = snap.data;
        if (page == null) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final entries = page.entries.where((e) => !e.isYou).take(8).toList();
        if (entries.isEmpty) {
          return const NoteBox(
            tone: NoteTone.plain,
            icon: Symbols.visibility_off_rounded,
            text: 'No one has opened your records yet.',
          );
        }
        return RowsCard(
          title: 'Who opened your records',
          trailing: 'Most recent',
          children: [
            for (final e in entries)
              ListTile(
                leading: IconBadge(
                  e.action == 'emergency'
                      ? Symbols.emergency_rounded
                      : Symbols.visibility_rounded,
                  color: e.action == 'emergency'
                      ? NavidColors.warnSoft
                      : NavidColors.mint,
                  iconColor: e.action == 'emergency'
                      ? NavidColors.warn
                      : NavidColors.green,
                ),
                title: Text(
                  e.who,
                  style: jakarta(
                    14,
                    FontWeight.w600,
                    color: NavidColors.forest,
                  ),
                ),
                subtitle: Text(
                  e.action == 'emergency'
                      ? 'Emergency access: ${e.detail}'
                      : e.detail.isNotEmpty
                      ? e.detail
                      : e.what,
                  style: jakarta(
                    13,
                    FontWeight.w500,
                    color: e.action == 'emergency'
                        ? NavidColors.warn
                        : NavidColors.muted,
                  ),
                ),
                trailing: Text(inboxTime(e.at), style: text.bodySmall),
              ),
          ],
        );
      },
    );
  }
}
