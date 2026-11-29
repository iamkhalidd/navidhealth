import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'live_common.dart';

const _audiences = ['patients', 'doctors', 'everyone'];

String audienceLabel(String a) => switch (a) {
  'patients' => 'Patients',
  'doctors' => 'Doctors',
  _ => 'Everyone',
};

/// Live admin: send news to patients, doctors or both, as a notification
/// and a push.
class AnnouncementsLiveScreen extends StatefulWidget {
  const AnnouncementsLiveScreen({super.key});

  @override
  State<AnnouncementsLiveScreen> createState() =>
      _AnnouncementsLiveScreenState();
}

class _AnnouncementsLiveScreenState extends State<AnnouncementsLiveScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _audience = 'patients';
  n.AdminAnnouncementList? _list;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _list = null;
      _error = null;
    });
    try {
      final list = await AppScope.read(context).api!.adminAnnouncements();
      if (mounted) setState(() => _list = list);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  int _reach(n.AdminAnnouncementList l) => switch (_audience) {
    'patients' => l.patients,
    'doctors' => l.doctors,
    _ => l.patients + l.doctors,
  };

  String _people(int v) => '$v ${v == 1 ? 'person' : 'people'}';

  Future<void> _send() async {
    final list = _list;
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (list == null) return;
    if (title.length < 3 || body.length < 3) {
      liveSnack(context, 'Write a title and a message first.');
      return;
    }
    final api = AppScope.read(context).api!;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send this announcement?'),
        content: Text(
          'It goes to ${audienceLabel(_audience).toLowerCase()}: about '
          '${_people(_reach(list))}, in their notifications and as a push. '
          'You can\'t take it back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _sending = true);
    n.AdminAnnouncement? sent;
    final ok = await liveTry(context, () async {
      sent = await api.sendAnnouncement(
        audience: _audience,
        title: title,
        body: body,
      );
    });
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok && sent != null) {
        _title.clear();
        _body.clear();
        _list = n.AdminAnnouncementList(
          announcements: [sent!, ...list.announcements],
          patients: list.patients,
          doctors: list.doctors,
        );
      }
    });
    if (ok && sent != null) {
      liveSnack(context, 'Sent to ${_people(sent!.reached)}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final muted = jakarta(12, FontWeight.w500, color: NavidColors.muted);
    return LivePage(
      page: AdminPage.announcements,
      title: 'Announcements',
      subtitle:
          'News for patients and doctors. People who turned off Navid news '
          'still see it in their notifications, without a push.',
      children: [
        if (list == null)
          LiveStatus(loading: _error == null, error: _error, onRetry: _load)
        else ...[
          LiveCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LiveHeading('New announcement'),
                const SizedBox(height: 12),
                LiveChips<String>(
                  values: _audiences,
                  value: _audience,
                  label: audienceLabel,
                  onChanged: (v) => setState(() => _audience = v),
                ),
                const SizedBox(height: 6),
                Text('Reaches about ${_people(_reach(list))}.', style: muted),
                const SizedBox(height: 12),
                TextField(
                  controller: _title,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _body,
                  maxLength: 400,
                  minLines: 3,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Message'),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _sending ? null : _send,
                  child: const Text('Send'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (list.announcements.isEmpty)
            const LiveStatus(empty: 'Nothing sent yet.')
          else
            LiveCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, a) in list.announcements.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                a.title,
                                style: jakarta(
                                  14,
                                  FontWeight.w600,
                                  color: NavidColors.ink,
                                ),
                              ),
                              LivePill(
                                audienceLabel(a.audience),
                                NavidColors.mint,
                                NavidColors.greenDark,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            a.body,
                            style: jakarta(
                              13,
                              FontWeight.w500,
                              color: NavidColors.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${liveWhen(a.createdAt)} · ${a.sentBy} · '
                            'reached ${_people(a.reached)}',
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }
}
