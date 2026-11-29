import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../../../data/overview_data.dart';
import '../../../data/partners_data.dart' show Requirement;
import '../admin_shell.dart';
import 'live_common.dart';

enum _Type {
  pharmacy('Pharmacies', 'pharmacy'),
  lab('Labs', 'lab');

  const _Type(this.label, this.key);
  final String label;
  final String key;
}

/// Requirement keys from the API, in order, with their words.
const _requirements = {
  'licence': Requirement.licence,
  'superintendent': Requirement.superintendent,
  'payout': Requirement.payout,
  'test_scan': Requirement.testScan,
};

/// Live admin: partner pharmacies and labs from the API.
class PartnersLiveScreen extends StatefulWidget {
  const PartnersLiveScreen({super.key});

  @override
  State<PartnersLiveScreen> createState() => _PartnersLiveScreenState();
}

class _PartnersLiveScreenState extends State<PartnersLiveScreen> {
  _Type _type = _Type.pharmacy;
  bool _adding = false;
  List<n.AdminPartner>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.read(context);
    final type = _type;
    try {
      final rows = await state.api!.adminPartners(type: type.key);
      if (!mounted || type != _type) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    state.loadOverview(Period.today);
  }

  void _setType(_Type t) {
    setState(() {
      _type = t;
      _rows = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return LivePage(
      page: AdminPage.partners,
      title: 'Pharmacies & labs',
      subtitle:
          'Partners scan the prescription code before giving medicine. '
          'Paused partners are hidden from patients.',
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            LiveChips<_Type>(
              values: _Type.values,
              value: _type,
              label: (t) => t.label,
              onChanged: _setType,
            ),
            FilledButton.icon(
              onPressed: () => setState(() => _adding = !_adding),
              icon: Icon(
                _adding ? Symbols.close_rounded : Symbols.add_rounded,
                size: 20,
              ),
              label: Text(_adding ? 'Close' : 'Add partner'),
              style: FilledButton.styleFrom(
                backgroundColor: NavidColors.lime,
                foregroundColor: NavidColors.forest,
                minimumSize: const Size(0, 44),
                textStyle: jakarta(14, FontWeight.w600),
              ),
            ),
          ],
        ),
        if (_adding) ...[
          const SizedBox(height: 14),
          _AddForm(
            type: _type,
            onAdded: () {
              setState(() => _adding = false);
              _load();
            },
          ),
        ],
        const SizedBox(height: 16),
        if (rows == null || rows.isEmpty)
          LiveStatus(
            loading: rows == null && _error == null,
            error: _error,
            empty: 'No ${_type.label.toLowerCase()} yet.',
            onRetry: _load,
          )
        else
          for (final p in rows) ...[
            _PartnerCard(key: ValueKey(p.id), partner: p, onChanged: _load),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

class _AddForm extends StatefulWidget {
  const _AddForm({required this.type, required this.onAdded});
  final _Type type;
  final VoidCallback onAdded;

  @override
  State<_AddForm> createState() => _AddFormState();
}

class _AddFormState extends State<_AddForm> {
  final _name = TextEditingController();
  final _area = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _area]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _area, _address, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ok =>
      _name.text.trim().isNotEmpty && _area.text.trim().isNotEmpty && !_busy;

  Future<void> _add() async {
    final api = AppScope.read(context).api!;
    setState(() => _busy = true);
    final ok = await liveTry(
      context,
      () => api.addPartner(
        type: widget.type.key,
        name: _name.text.trim(),
        area: _area.text.trim(),
        address: _address.text.trim(),
        phone: _phone.text.trim(),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      liveSnack(context, 'Added. It stays Pending until all four are in.');
      widget.onAdded();
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label) => SizedBox(
      width: 260,
      child: TextField(
        controller: c,
        decoration: InputDecoration(labelText: label),
      ),
    );
    final lab = widget.type == _Type.lab;
    return LiveCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            lab ? 'New lab' : 'New pharmacy',
            style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
          ),
          const SizedBox(height: 4),
          Text(
            'It goes live once you have the ${lab ? 'MLSCN' : 'PCN'} '
            'licence, a named superintendent, a payout account checked by '
            'finance and a test scan.',
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              field(_name, 'Name'),
              field(_area, 'Area or city'),
              field(_address, 'Address'),
              field(_phone, 'Phone'),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: _ok ? _add : null,
              child: Text(_busy ? 'Adding…' : 'Add'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PartnerCard extends StatefulWidget {
  const _PartnerCard({
    super.key,
    required this.partner,
    required this.onChanged,
  });
  final n.AdminPartner partner;
  final Future<void> Function() onChanged;

  @override
  State<_PartnerCard> createState() => _PartnerCardState();
}

class _PartnerCardState extends State<_PartnerCard> {
  late n.AdminPartner _p = widget.partner;
  bool _busy = false;

  @override
  void didUpdateWidget(_PartnerCard old) {
    super.didUpdateWidget(old);
    _p = widget.partner;
  }

  Future<void> _patch({
    List<String>? received,
    String? status,
    String reason = '',
    String? done,
  }) async {
    final api = AppScope.read(context).api!;
    setState(() => _busy = true);
    n.AdminPartner? fresh;
    final ok = await liveTry(context, () async {
      fresh = await api.updatePartner(
        _p.id,
        received: received,
        status: status,
        reason: reason,
      );
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (fresh != null) _p = fresh!;
    });
    if (ok && done != null) liveSnack(context, done);
    if (ok && status != null) await widget.onChanged();
  }

  void _toggle(String key, bool on) {
    final have = {..._p.received};
    on ? have.add(key) : have.remove(key);
    _patch(
      received: [
        for (final k in _requirements.keys)
          if (have.contains(k)) k,
      ],
    );
  }

  Future<void> _pause() async {
    final reason = await askReason(
      context,
      title: 'Pause ${_p.name}?',
      label: 'Why (patients won’t see it)',
      action: 'Pause',
    );
    if (reason == null || !mounted) return;
    await _patch(
      status: 'paused',
      reason: reason,
      done: 'Paused. Patients no longer see it.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final (bg, fg, label) = switch (p.status) {
      'active' => (NavidColors.mint, NavidColors.greenDark, 'Live'),
      'paused' => (NavidColors.dangerSoft, NavidColors.danger, 'Paused'),
      _ => (NavidColors.warnSoft, NavidColors.warn, 'Pending'),
    };
    final details = [
      p.area,
      if (p.address?.isNotEmpty ?? false) p.address!,
      if (p.phone?.isNotEmpty ?? false) p.phone!,
      '${p.staff} staff',
    ].join(' · ');
    return LiveCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.name,
                  style: jakarta(15, FontWeight.w600, color: NavidColors.ink),
                ),
              ),
              LivePill(label, bg, fg),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            details,
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
          if (p.status == 'paused' && p.pausedReason != null) ...[
            const SizedBox(height: 6),
            Text(
              'Paused: ${p.pausedReason}',
              style: jakarta(12, FontWeight.w600, color: NavidColors.danger),
            ),
          ],
          if (p.status == 'pending') ...[
            const SizedBox(height: 8),
            for (final MapEntry(:key, :value) in _requirements.entries)
              CheckboxListTile(
                value: p.received.contains(key),
                onChanged: _busy ? null : (v) => _toggle(key, v ?? false),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  value.label,
                  style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
                ),
                subtitle: Text(
                  value.hint,
                  style: jakarta(11, FontWeight.w500, color: NavidColors.muted),
                ),
              ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: switch (p.status) {
              'active' => OutlinedButton(
                onPressed: _busy ? null : _pause,
                child: const Text('Pause'),
              ),
              'paused' => FilledButton(
                onPressed: _busy
                    ? null
                    : () => _patch(
                        status: 'active',
                        done: 'Live again. Patients can see it.',
                      ),
                child: const Text('Resume'),
              ),
              _ => FilledButton(
                onPressed: _busy || p.missing.isNotEmpty
                    ? null
                    : () => _patch(
                        status: 'active',
                        done: 'Live. Patients can see it now.',
                      ),
                child: Text(
                  p.missing.isEmpty
                      ? 'Make live'
                      : 'Make live (${p.missing.length} still missing)',
                ),
              ),
            },
          ),
        ],
      ),
    );
  }
}
