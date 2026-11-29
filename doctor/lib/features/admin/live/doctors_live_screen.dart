import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'live_common.dart';

String doctorStatusLabel(String s) => switch (s) {
  'approved' => 'Approved',
  'suspended' => 'Suspended',
  'rejected' => 'Rejected',
  'applied' => 'Applied',
  'more_info' => 'Needs more info',
  _ => s,
};

String _modeLabel(String m) => switch (m) {
  'video' => 'Video',
  'audio' => 'Audio',
  'chat' => 'Chat',
  _ => m,
};

String _consultStatus(String s) => switch (s) {
  'booked' => 'Booked',
  'completed' => 'Completed',
  'cancelled' => 'Cancelled',
  'no_show' => 'No-show',
  'in_progress' => 'In progress',
  _ => s.replaceAll('_', ' '),
};

/// Live admin: every approved, suspended or rejected doctor.
class DoctorsLiveScreen extends StatefulWidget {
  const DoctorsLiveScreen({super.key});

  @override
  State<DoctorsLiveScreen> createState() => _DoctorsLiveScreenState();
}

class _DoctorsLiveScreenState extends State<DoctorsLiveScreen> {
  static const _filters = ['', 'approved', 'suspended', 'rejected', 'all'];

  final _search = TextEditingController();
  String _status = '';
  List<n.AdminDoctor>? _doctors;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final q = _search.text.trim();
      final list = await AppScope.read(context).api!.adminDoctors(
        status: _status.isEmpty ? null : _status,
        q: q.isEmpty ? null : q,
      );
      if (mounted) setState(() => _doctors = list);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _doctors;
    return LivePage(
      page: AdminPage.doctors,
      title: 'Doctors',
      subtitle: 'Everyone on Navid. Open a doctor to suspend or reinstate.',
      children: [
        LiveChips<String>(
          values: _filters,
          value: _status,
          label: (s) => s.isEmpty
              ? 'Working'
              : s == 'all'
              ? 'All'
              : doctorStatusLabel(s),
          onChanged: (s) {
            setState(() => _status = s);
            _load();
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _load(),
          decoration: InputDecoration(
            hintText: 'Search by name, folio number or specialty',
            prefixIcon: const Icon(Symbols.search_rounded),
            suffixIcon: IconButton(
              tooltip: 'Search',
              onPressed: _load,
              icon: const Icon(Symbols.arrow_forward_rounded),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_error != null)
          LiveStatus(error: _error, onRetry: _load)
        else if (list == null)
          const LiveStatus(loading: true)
        else if (list.isEmpty)
          const LiveStatus(empty: 'No doctors match.')
        else
          LiveCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, d) in list.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  _DoctorTile(
                    doctor: d,
                    onTap: () async {
                      await context.push('/admin/doctors/all/${d.id}');
                      _load();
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

class _DoctorTile extends StatelessWidget {
  const _DoctorTile({required this.doctor, required this.onTap});
  final n.AdminDoctor doctor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = doctor;
    final rating = d.ratings == 0
        ? 'No ratings'
        : '${d.rating.toStringAsFixed(1)} ★ (${d.ratings})';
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
                        d.name,
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                      liveStatusPill(d.status, doctorStatusLabel(d.status)),
                      if (d.online)
                        const LivePill(
                          'Online',
                          NavidColors.mintStrong,
                          NavidColors.greenDark,
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      d.specialty,
                      if (d.folio.isNotEmpty) 'Folio ${d.folio}',
                      d.fee,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: jakarta(
                      12,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                  Text(
                    '$rating · ${d.consults} done · ${d.upcoming} upcoming',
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

/// One doctor: profile, recent consults, review history, suspend.
class DoctorLiveScreen extends StatefulWidget {
  const DoctorLiveScreen({super.key, required this.id});
  final String id;

  @override
  State<DoctorLiveScreen> createState() => _DoctorLiveScreenState();
}

class _DoctorLiveScreenState extends State<DoctorLiveScreen> {
  n.AdminDoctorDetail? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final d = await AppScope.read(context).api!.adminDoctor(widget.id);
      if (mounted) {
        setState(() {
          _d = d;
          _error = null;
        });
      }
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _suspend() async {
    final d = _d!.doctor;
    final reason = await askReason(
      context,
      title: 'Suspend ${d.name}?',
      label: 'Why (the doctor sees this)',
      action: 'Suspend',
    );
    if (reason == null || !mounted) return;
    final api = AppScope.read(context).api!;
    n.AdminDoctorDetail? out;
    final ok = await liveTry(context, () async {
      out = await api.suspendDoctor(d.id, reason);
    });
    if (!ok || !mounted) return;
    setState(() => _d = out);
    final up = out!.doctor.upcoming;
    liveSnack(
      context,
      up == 0
          ? '${d.name} is suspended and signed out.'
          : '${d.name} is suspended. $up booked '
                '${up == 1 ? 'consult needs' : 'consults need'} rebooking.',
    );
  }

  Future<void> _reinstate() async {
    final d = _d!.doctor;
    final reason = await askReason(
      context,
      title: 'Reinstate ${d.name}?',
      label: 'Why',
      action: 'Reinstate',
    );
    if (reason == null || !mounted) return;
    final api = AppScope.read(context).api!;
    n.AdminDoctorDetail? out;
    final ok = await liveTry(context, () async {
      out = await api.reinstateDoctor(d.id, reason: reason);
    });
    if (!ok || !mounted) return;
    setState(() => _d = out);
    liveSnack(context, '${d.name} can sign in and take bookings again.');
  }

  @override
  Widget build(BuildContext context) {
    final detail = _d;
    final d = detail?.doctor;
    return LivePage(
      page: AdminPage.doctors,
      title: d?.name ?? 'Doctor',
      subtitle: d == null
          ? 'Loading…'
          : '${d.specialty} · ${doctorStatusLabel(d.status)}',
      actions: [
        if (d?.status == 'approved')
          OutlinedButton.icon(
            onPressed: _suspend,
            style: OutlinedButton.styleFrom(
              foregroundColor: NavidColors.danger,
            ),
            icon: const Icon(Symbols.block_rounded, size: 18),
            label: const Text('Suspend'),
          ),
        if (d?.status == 'suspended')
          FilledButton.icon(
            onPressed: _reinstate,
            icon: const Icon(Symbols.check_circle_rounded, size: 18),
            label: const Text('Reinstate'),
          ),
      ],
      children: detail == null || d == null
          ? [LiveStatus(loading: _error == null, error: _error, onRetry: _load)]
          : [
              if (d.status == 'suspended')
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _Banner(
                    text:
                        'Suspended'
                        '${detail.suspendedAt == null ? '' : ' ${liveWhen(detail.suspendedAt!)}'}'
                        ': ${detail.suspendedReason ?? 'no reason given'}. '
                        'Patients can’t book and the doctor can’t sign in.'
                        '${d.upcoming > 0 ? ' ${d.upcoming} booked consults still need rebooking.' : ''}',
                  ),
                ),
              LiveCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LiveHeading('Profile'),
                    LiveRow('Folio number', d.folio),
                    LiveRow('Phone', d.phone),
                    LiveRow('Email', d.email),
                    LiveRow('Fee', d.fee),
                    LiveRow(
                      'Rating',
                      d.ratings == 0
                          ? 'No ratings yet'
                          : '${d.rating.toStringAsFixed(1)} from ${d.ratings}',
                    ),
                    LiveRow('Years in practice', '${detail.years}'),
                    LiveRow('Languages', detail.languages.join(', ')),
                    LiveRow(
                      'Consults',
                      detail.modes.map(_modeLabel).join(', '),
                    ),
                    LiveRow(
                      'Approved',
                      d.approvedAt == null ? '' : liveWhen(d.approvedAt!),
                    ),
                    LiveRow(
                      'Last consult',
                      d.lastConsultAt == null ? '' : liveWhen(d.lastConsultAt!),
                    ),
                    if (detail.bio.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        detail.bio,
                        style: jakarta(
                          13,
                          FontWeight.w500,
                          color: NavidColors.ink,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ConsultsCard(
                title:
                    'Recent consults · ${d.consults} done, ${d.upcoming} upcoming',
                lines: detail.recent,
              ),
              const SizedBox(height: 16),
              LiveCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LiveHeading('Application decisions'),
                    if (detail.reviews.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'None recorded.',
                          style: jakarta(
                            13,
                            FontWeight.w500,
                            color: NavidColors.muted,
                          ),
                        ),
                      ),
                    for (final r in detail.reviews)
                      LiveRow(
                        liveWhen(r.at),
                        '${r.decision.replaceAll('_', ' ')} by ${r.by}'
                        '${r.reason == null || r.reason!.isEmpty ? '' : ': ${r.reason}'}',
                      ),
                  ],
                ),
              ),
            ],
    );
  }
}

/// Consults on an account page: when, how, status and price. Never the
/// reason for the visit or notes.
class ConsultsCard extends StatelessWidget {
  const ConsultsCard({super.key, required this.title, required this.lines});
  final String title;
  final List<n.AdminConsultLine> lines;

  @override
  Widget build(BuildContext context) => LiveCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LiveHeading(title),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'No consults yet.',
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
          ),
        for (final c in lines)
          LiveRow(
            liveWhen(c.at),
            [
              _modeLabel(c.mode),
              _consultStatus(c.status),
              c.price,
              if (c.withName.isNotEmpty) c.withName,
              if (c.payment.isNotEmpty) 'payment ${c.payment}',
            ].join(' · '),
          ),
      ],
    ),
  );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: NavidColors.dangerSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
    ),
  );
}
