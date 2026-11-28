import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../data/demo_data.dart';
import '../../widgets/page.dart';

const _relations = ['My child', 'My parent', 'My spouse', 'Someone I care for'];

/// The server's word for each choice.
const _apiRelation = {
  'My child': 'child',
  'My parent': 'parent',
  'My spouse': 'spouse',
  'Someone I care for': 'other',
};

String _relationTag(String r) => switch (r) {
  'child' => 'Child',
  'parent' => 'Parent',
  'spouse' => 'Spouse',
  _ => 'Cared for',
};

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final letters = parts.map((p) => p[0]).take(2).join().toUpperCase();
  return letters.isEmpty ? '?' : letters;
}

/// People the patient books for, and adding someone new.
class FamilyScreen extends StatefulWidget {
  const FamilyScreen({super.key, this.startAdding = false});
  final bool startAdding;

  @override
  State<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends State<FamilyScreen> {
  late bool _adding = widget.startAdding;
  String? _relation;
  final _name = TextEditingController(text: 'Tobi Okafor');
  final _phone = TextEditingController();
  DateTime? _dob;
  bool _agreed = false;
  bool _busy = false;
  String? _added;
  late final bool _live = !AppScope.read(context).isDemo;

  @override
  void initState() {
    super.initState();
    if (_live) {
      _name.text = '';
      Future.microtask(AppScope.read(context).loadFamily);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  String get _digits => _phone.text.replaceAll(RegExp(r'\D'), '');

  /// Live adds need a birth date for a child and a phone for an adult.
  bool get _complete =>
      _relation != null &&
      _agreed &&
      _name.text.trim().isNotEmpty &&
      (!_live || (_child ? _dob != null : _digits.length >= 10));

  Future<void> _addLive() async {
    final first = _first;
    final child = _child;
    setState(() => _busy = true);
    try {
      final d = _digits;
      await AppScope.read(context).addFamilyLive(
        relation: _apiRelation[_relation]!,
        fullName: _name.text.trim(),
        dateOfBirth: _dob,
        phone: child ? null : '+234${d.substring(d.length - 10)}',
      );
      if (!mounted) return;
      setState(() {
        _added = child
            ? '$first is added. Book a visit any time from Home.'
            : 'We sent $first an SMS. You’ll see their records once they '
                  'agree.';
        _adding = false;
        _relation = null;
        _agreed = false;
        _dob = null;
        _name.text = '';
        _phone.text = '';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(String id, String action) async {
    try {
      await AppScope.read(context).answerInvite(id, action);
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  bool get _child => _relation == 'My child';
  String get _first {
    final n = _name.text.trim().split(' ').first;
    return n.isEmpty ? 'them' : n;
  }

  /// Ages are worked out from today; the demo's today is 25 Nov 2026.
  DateTime get _today => _live ? DateTime.now() : DateTime(2026, 11, 25);

  int? get _age {
    final d = _dob;
    if (d == null) return null;
    final today = _today;
    var age = today.year - d.year;
    if (today.month < d.month ||
        (today.month == d.month && today.day < d.day)) {
      age--;
    }
    return age;
  }

  Future<void> _pickDob() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(2018, 5, 14),
      firstDate: DateTime(1920),
      lastDate: _today,
    );
    if (picked != null) setState(() => _dob = picked);
  }

  void _add() {
    final age = _age ?? 8;
    final relation = switch (_relation) {
      'My child' => 'Child',
      'My parent' => 'Parent',
      'My spouse' => 'Spouse',
      _ => 'Cared for',
    };
    AppScope.read(context).addFamily(
      FamilyMember(
        name: _name.text.trim(),
        age: age,
        relation: relation,
        note: _child
            ? 'You’re the guardian. You join every call.'
            : 'Waiting for them to agree by SMS.',
      ),
    );
    setState(() {
      _added = _child
          ? '$_first is added. Book a visit any time from Home.'
          : 'We sent $_first an SMS. You’ll see their records once they '
                'agree.';
      _adding = false;
      _relation = null;
      _agreed = false;
      _dob = null;
      _name.text = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: pageBar(
        context,
        title: _adding ? 'Add family member' : 'Family',
        fallback: '/profile',
        leading: _adding
            ? SquareIconButton(
                tooltip: 'Back',
                onPressed: () => setState(() => _adding = false),
                icon: Symbols.arrow_back_rounded,
              )
            : null,
      ),
      body: _adding ? _form(context) : _list(context),
      bottomNavigationBar: BottomBar(
        children: [
          if (_adding)
            FilledButton(
              onPressed: _complete && !_busy ? (_live ? _addLive : _add) : null,
              child: Text(
                _relation == null
                    ? 'Choose how you’re related'
                    : !_agreed
                    ? 'Tick the box to continue'
                    : _child
                    ? 'Add $_first'
                    : 'Send SMS to agree',
              ),
            )
          else
            FilledButton.icon(
              onPressed: () => setState(() {
                _adding = true;
                _added = null;
              }),
              icon: const Icon(Symbols.person_add_rounded),
              label: const Text('Add family member'),
            ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context) {
    final app = AppScope.of(context);
    final family = app.family;
    final record = app.familyRecord;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        if (_added != null) ...[
          NoteBox(icon: Symbols.check_circle_rounded, text: _added!),
          const SizedBox(height: 12),
        ],
        if (!_live)
          RowsCard(
            children: [
              const _PersonRow(
                initials: 'AO',
                name: patientName,
                detail: '46 · Your account',
                tag: 'You',
              ),
              for (final m in family)
                _PersonRow(
                  initials: m.initials,
                  name: m.name,
                  detail: '${m.age} · ${m.note}',
                  tag: m.relation,
                ),
            ],
          )
        else if (record == null)
          app.familyError != null && !app.familyLoading
              ? NoteBox(
                  tone: NoteTone.warn,
                  icon: Symbols.wifi_off_rounded,
                  text: app.familyError!,
                  action: TextButton(
                    onPressed: app.loadFamily,
                    child: const Text('Try again'),
                  ),
                )
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
        else ...[
          for (final inv in record.received.where(
            (i) => i.status == 'pending',
          )) ...[
            NoteBox(
              icon: Symbols.family_restroom_rounded,
              title: '${inv.from} wants to add you',
              text:
                  'They’d book visits for you and see your records. You can '
                  'remove them any time.',
              action: Row(
                children: [
                  TextButton(
                    onPressed: () => _answer(inv.id, 'accept'),
                    child: const Text('Agree'),
                  ),
                  TextButton(
                    onPressed: () => _answer(inv.id, 'decline'),
                    child: const Text('Say no'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          RowsCard(
            children: [
              _PersonRow(
                initials: app.patientInitials,
                name: app.patientFullName,
                detail: 'Your account',
                tag: 'You',
              ),
              for (final m in record.members)
                _PersonRow(
                  initials: _initials(m.fullName),
                  name: m.fullName,
                  detail: [
                    if (m.age != null) '${m.age}',
                    m.relation == 'child'
                        ? 'You’re the guardian. You join every call.'
                        : m.hasOwnAccount
                        ? 'Agreed by SMS. They can remove you.'
                        : 'In your care',
                  ].join(' · '),
                  tag: _relationTag(m.relation),
                ),
              for (final inv in record.sent.where((i) => i.status == 'pending'))
                _PersonRow(
                  initials: _initials(inv.fullName),
                  name: inv.fullName,
                  detail: 'Waiting for them to agree by SMS',
                  tag: 'Waiting',
                  action: TextButton(
                    onPressed: () => _answer(inv.id, 'cancel'),
                    child: const Text('Cancel'),
                  ),
                ),
              for (final c in record.carers)
                _PersonRow(
                  initials: _initials(c.name),
                  name: c.name,
                  detail: 'Manages your care',
                  tag: _relationTag(c.relation),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: NavidColors.mint,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'How family accounts work',
                  style: jakarta(
                    15,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ),
                ),
              ),
              for (final (icon, rule) in const [
                (
                  Symbols.family_restroom_rounded,
                  'Under 18: a parent or guardian must agree and be on every '
                      'call.',
                ),
                (
                  Symbols.cake_rounded,
                  'At 18 we invite them to their own account and their '
                      'records move with them.',
                ),
                (
                  Symbols.elderly_rounded,
                  'Adults (like a parent) must say yes by SMS before you can '
                      'see their records.',
                ),
                (
                  Symbols.lock_rounded,
                  'Each person’s notes stay separate. Doctors see who booked '
                      'and who the patient is.',
                ),
              ]) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: NavidColors.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        rule,
                        style: jakarta(
                          13,
                          FontWeight.w500,
                          color: NavidColors.ink,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _form(BuildContext context) {
    final age = _age;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Text(
          'They are your…',
          style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in _relations)
              ChoiceChip(
                label: Text(r),
                selected: _relation == r,
                onSelected: (on) => setState(() {
                  _relation = on ? r : null;
                  _agreed = false;
                }),
              ),
          ],
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Full name'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
          onPressed: _pickDob,
          icon: const Icon(Symbols.cake_rounded),
          label: Text(
            _dob == null
                ? 'Date of birth'
                : '${_dob!.day}/${_dob!.month}/${_dob!.year} · $age years old',
          ),
        ),
        if (_live && _relation != null && !_child) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Their phone number',
              prefixText: '+234 ',
              helperText: 'We text them to agree',
            ),
          ),
        ],
        if (_relation != null) ...[
          const SizedBox(height: 16),
          Semantics(
            checked: _agreed,
            child: Material(
              color: _agreed ? NavidColors.mint : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: _agreed ? NavidColors.forest : NavidColors.line,
                  width: 1.5,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() => _agreed = !_agreed),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _agreed
                            ? Symbols.check_box_rounded
                            : Symbols.check_box_outline_blank_rounded,
                        size: 24,
                        fill: _agreed ? 1 : 0,
                        color: _agreed ? NavidColors.forest : NavidColors.faint,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _child
                              ? 'I’m $_first’s parent or legal guardian. I '
                                    'agree to Navid care for $_first and I’ll '
                                    'be with $_first on every call.'
                              : 'Send them an SMS to agree. I can’t see their '
                                    'records until they say yes.',
                          style: jakarta(
                            13,
                            FontWeight.w500,
                            color: NavidColors.ink,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.initials,
    required this.name,
    required this.detail,
    required this.tag,
    this.action,
  });

  final String initials;
  final String name;
  final String detail;
  final String tag;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final you = tag == 'You';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: you ? NavidColors.lime : NavidColors.limeSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              initials,
              style: jakarta(14, FontWeight.w800, color: NavidColors.forest),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: jakarta(15, FontWeight.w700, color: NavidColors.ink),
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
          action ??
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: you ? NavidColors.forest : NavidColors.bg,
                  borderRadius: BorderRadius.circular(13),
                  border: you ? null : Border.all(color: NavidColors.line),
                ),
                child: Text(
                  tag,
                  style: jakarta(
                    12,
                    FontWeight.w700,
                    color: you ? Colors.white : NavidColors.green,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
