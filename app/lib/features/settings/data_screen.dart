import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/page.dart';

enum VideoMode { auto, audioOnMobile, always }

/// Keep data use low on mobile networks.
class DataScreen extends StatefulWidget {
  const DataScreen({super.key});

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  VideoMode _video = VideoMode.auto;
  bool _wifiOnly = false;
  bool _photos = true;
  bool _preload = true;

  void _setLowData(AppState app, bool v) {
    app.change(() => app.lowData = v);
    if (v) {
      setState(() {
        _video = VideoMode.audioOnMobile;
        _wifiOnly = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final low = app.lowData;
    return Scaffold(
      appBar: pageBar(
        context,
        title: 'Data & connection',
        fallback: '/profile',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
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
                    Expanded(
                      child: Text(
                        'Navid data this month',
                        style: jakarta(
                          13,
                          FontWeight.w600,
                          color: NavidColors.limeSoft,
                        ),
                      ),
                    ),
                    Text(
                      'Limit 1 GB',
                      style: jakarta(
                        12,
                        FontWeight.w500,
                        color: NavidColors.limeSoft,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '412 MB',
                  style: display(28, FontWeight.w800, color: Colors.white),
                ),
                const SizedBox(height: 12),
                Semantics(
                  label: '412 MB of 1 GB used',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: 0.41,
                      minHeight: 8,
                      color: NavidColors.lime,
                      backgroundColor: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (i, (k, v)) in const [
                      ('Video calls', '380 MB'),
                      ('Chat, photos', '24 MB'),
                      ('Other', '8 MB'),
                    ].indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                k,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: jakarta(
                                  11,
                                  FontWeight.w600,
                                  color: NavidColors.limeSoft,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                v,
                                style: jakarta(
                                  14,
                                  FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            toggled: low,
            child: Material(
              color: low ? NavidColors.limeSoft : NavidColors.mint,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: low ? NavidColors.forest : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _setLowData(app, !low),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(
                        Symbols.data_saver_on_rounded,
                        size: 26,
                        color: NavidColors.green,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Low-data mode',
                              style: jakarta(
                                16,
                                FontWeight.w800,
                                color: NavidColors.forest,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Calls start in audio, photos load small, '
                              'nothing plays by itself. Best on mobile data.',
                              style: jakarta(
                                13,
                                FontWeight.w500,
                                color: NavidColors.ink,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ExcludeSemantics(
                        child: Switch(
                          value: low,
                          onChanged: (v) => _setLowData(app, v),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _WhiteCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Video in consults',
                    style: jakarta(
                      15,
                      FontWeight.w800,
                      color: NavidColors.forest,
                    ),
                  ),
                ),
              ),
              RadioGroup<VideoMode>(
                groupValue: _video,
                onChanged: (v) => setState(() => _video = v ?? _video),
                child: Column(
                  children: [
                    for (final (mode, title, detail) in const [
                      (
                        VideoMode.auto,
                        'Automatic (recommended)',
                        'Starts in video and switches to audio when the '
                            'signal is weak',
                      ),
                      (
                        VideoMode.audioOnMobile,
                        'Audio only on mobile data',
                        'Video only on Wi-Fi. You can still turn it on '
                            'during a call.',
                      ),
                      (
                        VideoMode.always,
                        'Always video',
                        'Best picture, uses the most data',
                      ),
                    ])
                      _VideoRow(
                        mode: mode,
                        title: title,
                        detail: detail,
                        on: _video == mode,
                        onTap: () => setState(() => _video = mode),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _WhiteCard(
            children: [
              for (final (i, (icon, title, detail, value, set)) in [
                (
                  Symbols.wifi_rounded,
                  'Photos and reports on Wi-Fi only',
                  'Small previews on mobile data',
                  _wifiOnly,
                  (bool v) => setState(() => _wifiOnly = v),
                ),
                (
                  Symbols.download_for_offline_rounded,
                  'Keep my records on this phone',
                  'Read them with no internet · uses 18 MB',
                  _photos,
                  (bool v) => setState(() => _photos = v),
                ),
                (
                  Symbols.data_usage_rounded,
                  'Warn me before big downloads',
                  'Anything over 20 MB, like a video call',
                  _preload,
                  (bool v) => setState(() => _preload = v),
                ),
              ].indexed)
                Container(
                  decoration: BoxDecoration(
                    border: i > 0
                        ? const Border(top: BorderSide(color: NavidColors.line))
                        : null,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: MergeSemantics(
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
                                style: jakarta(
                                  14,
                                  FontWeight.w700,
                                  color: NavidColors.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                detail,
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
                        const SizedBox(width: 8),
                        Switch(value: value, onChanged: set),
                      ],
                    ),
                  ),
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
                  'A 15-minute consult uses about 150 MB on video or 10 MB '
                  'on audio. Your doctor can still see photos you share.',
                  style: jakarta(
                    12,
                    FontWeight.w500,
                    color: NavidColors.muted,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          if (app.isDemo) ...[
            const SizedBox(height: 16),
            _WhiteCard(
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Demo: act as if offline'),
                    subtitle: const Text(
                      'Shows the offline banner and no-internet screens',
                    ),
                    value: app.offline,
                    onChanged: app.setOffline,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _WhiteCard extends StatelessWidget {
  const _WhiteCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      boxShadow: NavidColors.cardShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _VideoRow extends StatelessWidget {
  const _VideoRow({
    required this.mode,
    required this.title,
    required this.detail,
    required this.on,
    required this.onTap,
  });
  final VideoMode mode;
  final String title;
  final String detail;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: Row(
        children: [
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
                  detail,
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
          const SizedBox(width: 8),
          Radio<VideoMode>(
            value: mode,
            activeColor: NavidColors.forest,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ),
    ),
  );
}
