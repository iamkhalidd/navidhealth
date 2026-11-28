import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/page.dart';

/// (name, native name, preview title, preview button, save label)
const appLanguages = <(String, String, String, String, String)>[
  ('English', 'English', 'Book a doctor', 'Join waiting room', 'Use English'),
  ('Pidgin', 'Naija Pidgin', 'Book doctor', 'Enter waiting room', 'Use Pidgin'),
  ('Yorùbá', 'Yorùbá', 'Wá dókítà', 'Wọ yàrá ìdúró', 'Lo Yorùbá'),
  ('Hausa', 'Hausa', 'Nemi likita', 'Shiga dakin jira', 'Yi amfani da Hausa'),
  ('Igbo', 'Igbo', 'Chọta dọkịta', 'Banye n’ọnụ ụlọ nchere', 'Jiri Igbo'),
];

/// Pick the app language. The demo only stores the choice.
class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  late String _picked = AppScope.read(context).language;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final lang = appLanguages.firstWhere((l) => l.$1 == _picked);
    final current = _picked == app.language;
    return Scaffold(
      appBar: pageBar(
        context,
        eyebrow: 'App language',
        title: 'Choose your language',
        fallback: '/profile',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: NavidColors.forest,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Symbols.visibility_rounded,
                      size: 16,
                      color: NavidColors.limeSoft,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'How the app will look',
                      style: jakarta(
                        12,
                        FontWeight.w600,
                        color: NavidColors.limeSoft,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  lang.$3,
                  style: jakarta(
                    20,
                    FontWeight.w800,
                    color: Colors.white,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  height: 48,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: NavidColors.lime,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    lang.$4,
                    textAlign: TextAlign.center,
                    style: jakarta(
                      15,
                      FontWeight.w800,
                      color: NavidColors.forest,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final (name, native, _, _, _) in appLanguages) ...[
            ChoiceTile(
              label: native,
              selected: name == _picked,
              onTap: () => setState(() => _picked = name),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            native,
                            style: jakarta(
                              16,
                              FontWeight.w800,
                              color: NavidColors.forest,
                            ),
                          ),
                          if (name != native)
                            Text(
                              name,
                              style: jakarta(
                                12,
                                FontWeight.w500,
                                color: NavidColors.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    RadioDot(on: name == _picked),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          RowsCard(
            children: [
              SwitchRow(
                title: 'Ask for a doctor who speaks it',
                detail: 'We show these doctors first when you book',
                value: app.matchDoctorLanguage,
                onChanged: (v) => app.change(() => app.matchDoctorLanguage = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Symbols.info_rounded,
                size: 18,
                color: NavidColors.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Medicine names, doses and your records stay in English so '
                  'any pharmacy or hospital can read them.',
                  style: text.bodySmall?.copyWith(
                    color: NavidColors.muted,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: BottomBar(
        children: [
          FilledButton(
            onPressed: current
                ? null
                : () {
                    app.change(() => app.language = _picked);
                    showDemoNote(
                      context,
                      'Saved. The demo stays in English for now.',
                    );
                  },
            child: Text(current ? '${lang.$1} is on' : lang.$5),
          ),
        ],
      ),
    );
  }
}
