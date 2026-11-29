import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'doctors_live_screen.dart';
import 'live_common.dart';

String patientStatusLabel(String s) => switch (s) {
  'active' => 'Active',
  'suspended' => 'Suspended',
  'deletion_pending' => 'Closing account',
  'deleted' || 'closed' => 'Closed',
  'no_login' => 'Family member',
  'pending' => 'Not finished sign-up',
  _ => s,
};

/// Live admin: find a patient by Navid ID, phone, email or name. There is
/// no list of everyone on purpose.
class PatientsLiveScreen extends StatefulWidget {
  const PatientsLiveScreen({super.key});

  @override
  State<PatientsLiveScreen> createState() => _PatientsLiveScreenState();
}

class _PatientsLiveScreenState extends State<PatientsLiveScreen> {
  final _search = TextEditingController();
  List<n.AdminPatient>? _found;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final q = _search.text.trim();
    if (q.length < 2) {
      setState(() => _error = 'Type at least 2 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final list = await AppScope.read(context).api!.adminPatients(q);
      if (mounted) setState(() => _found = list);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _found;
    return LivePage(
      page: AdminPage.patients,
      title: 'Patients',
      subtitle:
          'Find an account to help with sign-in or suspend it. Opening one is '
          'logged and the patient can see it.',
      children: [
        TextField(
          controller: _search,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _find(),
          decoration: InputDecoration(
            hintText: 'Navid ID, phone, email or full name',
            prefixIcon: const Icon(Symbols.search_rounded),
            suffixIcon: IconButton(
              tooltip: 'Search',
              onPressed: _busy ? null : _find,
              icon: const Icon(Symbols.arrow_forward_rounded),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_busy)
          const LiveStatus(loading: true)
        else if (_error != null)
          LiveStatus(error: _error)
        else if (list == null)
          const LiveStatus(
            empty: 'Search to find a patient. Results show masked contacts.',
          )
        else if (list.isEmpty)
          const LiveStatus(empty: 'No patient matches.')
        else
          LiveCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, p) in list.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  _PatientTile(
                    patient: p,
                    onTap: () async {
                      await context.push('/admin/patients/${p.id}');
                      if (mounted) _find();
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

String _who(n.AdminPatient p) => [
  p.navidId,
  if (p.age != null) '${p.age}',
  if (p.sex != null && p.sex!.isNotEmpty) p.sex!,
].join(' · ');

class _PatientTile extends StatelessWidget {
  const _PatientTile({required this.patient, required this.onTap});
  final n.AdminPatient patient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = patient;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        p.name,
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                      liveStatusPill(p.status, patientStatusLabel(p.status)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _who(p),
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                  Text(
                    [
                      if (p.phone.isNotEmpty) p.phone,
                      if (p.email.isNotEmpty) p.email,
                      '${p.consults} ${p.consults == 1 ? 'consult' : 'consults'}',
                    ].join(' · '),
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Symbols.chevron_right_rounded, color: NavidColors.muted),
          ],
        ),
      ),
    );
  }
}

/// One patient: masked contact, family, recent consults and actions.
class PatientLiveScreen extends StatefulWidget {
  const PatientLiveScreen({super.key, required this.id});
  final String id;

  @override
  State<PatientLiveScreen> createState() => _PatientLiveScreenState();
}

class _PatientLiveScreenState extends State<PatientLiveScreen> {
  n.AdminPatientDetail? _p;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(PatientLiveScreen old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      setState(() => _p = null);
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final p = await AppScope.read(context).api!.adminPatient(widget.id);
      if (mounted) {
        setState(() {
          _p = p;
          _error = null;
        });
      }
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _change(
    Future<n.AdminPatientDetail> Function(n.NavidApi api) job,
    String done,
  ) async {
    final api = AppScope.read(context).api!;
    n.AdminPatientDetail? out;
    final ok = await liveTry(context, () async => out = await job(api));
    if (!ok || !mounted) return;
    setState(() => _p = out);
    liveSnack(context, done);
  }

  Future<void> _suspend() async {
    final p = _p!.patient;
    final reason = await askReason(
      context,
      title: 'Suspend ${p.name}?',
      label: 'Why (kept in the audit log)',
      action: 'Suspend',
    );
    if (reason == null || !mounted) return;
    await _change(
      (api) => api.suspendPatient(p.id, reason),
      '${p.name} is suspended and signed out everywhere.',
    );
  }

  Future<void> _reactivate() async {
    final p = _p!.patient;
    final reason = await askReason(
      context,
      title: 'Reactivate ${p.name}?',
      label: 'Why',
      action: 'Reactivate',
    );
    if (reason == null || !mounted) return;
    await _change(
      (api) => api.reactivatePatient(p.id, reason: reason),
      '${p.name} can sign in again.',
    );
  }

  Future<void> _signOut() async {
    final p = _p!.patient;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Sign ${p.name} out everywhere?'),
        content: const Text(
          'Use this when a phone is lost or stolen. They sign in again with a '
          'code to their phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _change(
      (api) => api.signOutPatient(p.id),
      '${p.name} is signed out on every device.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = _p;
    final p = detail?.patient;
    return LivePage(
      page: AdminPage.patients,
      title: p?.name ?? 'Patient',
      subtitle: p == null
          ? 'Loading…'
          : '${p.navidId} · ${patientStatusLabel(p.status)}',
      actions: [
        if (p != null && p.hasLogin && detail!.devices > 0)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OutlinedButton.icon(
              onPressed: _signOut,
              icon: const Icon(Symbols.logout_rounded, size: 18),
              label: const Text('Sign out everywhere'),
            ),
          ),
        if (p?.status == 'active')
          OutlinedButton.icon(
            onPressed: _suspend,
            style: OutlinedButton.styleFrom(
              foregroundColor: NavidColors.danger,
            ),
            icon: const Icon(Symbols.block_rounded, size: 18),
            label: const Text('Suspend'),
          ),
        if (p?.status == 'suspended')
          FilledButton.icon(
            onPressed: _reactivate,
            icon: const Icon(Symbols.check_circle_rounded, size: 18),
            label: const Text('Reactivate'),
          ),
      ],
      children: detail == null || p == null
          ? [LiveStatus(loading: _error == null, error: _error, onRetry: _load)]
          : [
              if (p.status == 'suspended')
                _Note(
                  'Suspended'
                  '${detail.suspendedAt == null ? '' : ' ${liveWhen(detail.suspendedAt!)}'}'
                  ': ${detail.suspendedReason ?? 'no reason given'}.',
                  danger: true,
                ),
              if (detail.deletionRequestedAt != null)
                _Note(
                  'Asked to close their account on '
                  '${liveWhen(detail.deletionRequestedAt!)}.',
                ),
              LiveCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LiveHeading('Account'),
                    LiveRow('Navid ID', p.navidId),
                    LiveRow('Age', p.age == null ? '' : '${p.age}'),
                    LiveRow('Sex', p.sex ?? ''),
                    LiveRow(
                      'Phone',
                      p.hasLogin ? p.phone : 'No login (family member)',
                    ),
                    LiveRow('Email', p.email),
                    LiveRow('Joined', liveWhen(p.createdAt)),
                    LiveRow(
                      'Signed in on',
                      p.hasLogin
                          ? '${detail.devices} '
                                '${detail.devices == 1 ? 'device' : 'devices'}'
                          : '',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Phone and email are masked. Admins never see health '
                      'records or consult notes.',
                      style: jakarta(
                        12,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              LiveCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LiveHeading('Family'),
                    if (detail.family.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'No linked family.',
                          style: jakarta(
                            13,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                      ),
                    for (final f in detail.family)
                      InkWell(
                        onTap: () => context.push('/admin/patients/${f.id}'),
                        child: LiveRow(
                          f.kind == 'guardian' ? 'Booked by' : 'Books for',
                          '${f.name} (${f.relation}) · ${f.navidId}',
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ConsultsCard(
                title: 'Recent consults · ${p.consults} in all',
                lines: detail.recent,
              ),
            ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.danger = false});
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: danger ? NavidColors.dangerSoft : NavidColors.warnSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: jakarta(
        13,
        FontWeight.w600,
        color: danger ? NavidColors.danger : NavidColors.warn,
      ),
    ),
  );
}
