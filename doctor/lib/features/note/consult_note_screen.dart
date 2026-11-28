import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';
import '../../data/demo_data.dart';
import '../../data/note_data.dart';

enum NoteTab {
  s('S', 'Subjective'),
  o('O', 'Objective'),
  a('A', 'Assessment'),
  p('P', 'Plan');

  const NoteTab(this.letter, this.word);
  final String letter;
  final String word;
}

/// The consult note in SOAP form. An AI draft is never signed for the
/// doctor: they must tick that they checked it, add a code and confirm
/// safety advice.
class ConsultNoteScreen extends StatefulWidget {
  const ConsultNoteScreen({super.key, required this.consultId});
  final String consultId;

  @override
  State<ConsultNoteScreen> createState() => _ConsultNoteScreenState();
}

class _ConsultNoteScreenState extends State<ConsultNoteScreen> {
  NoteTab _tab = NoteTab.s;
  Consult? _consult;
  NoteDraft? _note;
  final _s = TextEditingController();
  final _o = TextEditingController();
  final _p = TextEditingController();
  final _search = TextEditingController();
  bool _started = false;
  late DoctorState _app;

  // Live: saved a moment after typing stops.
  Timer? _saveTimer;
  bool _dirty = false;
  _Save _save = _Save.saved;
  bool _signing = false;
  String? _signError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final app = _app = AppScope.read(context);
    _consult = app.consults.where((c) => c.id == widget.consultId).firstOrNull;
    if (_consult == null) return;
    if (app.noteReady(widget.consultId)) {
      _bind();
    } else {
      Future.microtask(_load);
    }
  }

  Future<void> _load() async {
    await _app.loadNote(widget.consultId);
    if (mounted && _app.noteReady(widget.consultId)) setState(_bind);
  }

  void _bind() {
    final note = _app.noteFor(widget.consultId);
    _note = note;
    _s.text = note.subjective;
    _o.text = note.objective;
    _p.text = note.plan;
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_dirty && !_app.isDemo) {
      _app.saveNoteLive(widget.consultId).catchError((_) {});
    }
    _s.dispose();
    _o.dispose();
    _p.dispose();
    _search.dispose();
    super.dispose();
  }

  void _edit(void Function(NoteDraft n) change, {bool aiText = false}) {
    setState(() {
      change(_note!);
      if (aiText && _note!.hasAi) _note!.aiEdited = true;
      _signError = null;
    });
    if (_app.isDemo) return;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _saveNow);
  }

  Future<void> _saveNow() async {
    if (!_dirty || !mounted) return;
    _dirty = false;
    setState(() => _save = _Save.saving);
    try {
      await _app.saveNoteLive(widget.consultId);
      if (mounted) setState(() => _save = _dirty ? _Save.saving : _Save.saved);
    } on n.ApiException {
      _dirty = true;
      if (mounted) setState(() => _save = _Save.failed);
    }
  }

  Future<void> _sign() async {
    final app = _app;
    if (app.isDemo) {
      final now = TimeOfDay.now();
      final time = MaterialLocalizations.of(context).formatTimeOfDay(now);
      app.signNote(widget.consultId, time);
      setState(() {});
      return;
    }
    _saveTimer?.cancel();
    setState(() {
      _signing = true;
      _signError = null;
    });
    try {
      await app.signNoteLive(widget.consultId);
      _dirty = false;
    } on n.ApiException catch (e) {
      _signError = e.message;
    }
    if (mounted) setState(() => _signing = false);
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/d/today');
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    // Dark icons: the call screen before this one set them light.
    value: SystemUiOverlayStyle.dark,
    child: _content(context),
  );

  Widget _content(BuildContext context) {
    final c = _consult;
    if (c == null) return const _NotFound();
    final note = _note;
    if (note == null) {
      final error = AppScope.of(context).noteError(widget.consultId);
      return _Loading(
        error: error,
        onBack: _back,
        onRetry: () {
          _app.loadNote(widget.consultId).then((_) {
            if (mounted && _app.noteReady(widget.consultId)) setState(_bind);
          });
        },
      );
    }
    if (note.signed) {
      return _SignedView(consult: c, note: note, onBack: _back);
    }
    final p = c.patient;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: _Header(consult: c, onBack: _back, save: _save),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _Tabs(
                selected: _tab,
                done: {
                  NoteTab.s: note.aiOk && note.subjective.trim().isNotEmpty,
                  NoteTab.o: note.aiOk && note.objective.trim().isNotEmpty,
                  NoteTab.a: note.codes.isNotEmpty,
                  NoteTab.p: note.safetyAdvice,
                },
                onPick: (t) => setState(() => _tab = t),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                children: switch (_tab) {
                  NoteTab.s => [
                    const _Lead('What the patient tells you'),
                    if (note.hasAi) ...[
                      _AiBanner(
                        note: note,
                        firstName: p.firstName,
                        onCheck: () => _edit((n) => n.aiChecked = true),
                      ),
                      const SizedBox(height: 10),
                    ],
                    _NoteField(
                      controller: _s,
                      label: 'Subjective',
                      minLines: 8,
                      onChanged: (v) =>
                          _edit((n) => n.subjective = v, aiText: true),
                    ),
                  ],
                  NoteTab.o => [
                    const _Lead('What you measured or saw'),
                    if (note.hasAi) ...[
                      _AiBanner(
                        note: note,
                        firstName: p.firstName,
                        onCheck: () => _edit((n) => n.aiChecked = true),
                      ),
                      const SizedBox(height: 10),
                    ],
                    _Vitals(patientId: p.id),
                    _NoteField(
                      controller: _o,
                      label: 'Objective',
                      minLines: 5,
                      onChanged: (v) =>
                          _edit((n) => n.objective = v, aiText: true),
                    ),
                    const SizedBox(height: 10),
                    _ExamLimit(mode: c.mode),
                  ],
                  NoteTab.a => [
                    const _Lead('Diagnosis, with ICD-10 codes'),
                    _Assessment(
                      note: note,
                      search: _search,
                      onSearch: () => setState(() {}),
                      onAdd: (code) {
                        _search.clear();
                        _edit((n) => n.codes.add(code));
                      },
                      onRemove: (code) => _edit((n) => n.codes.remove(code)),
                    ),
                  ],
                  NoteTab.p => [
                    const _Lead(
                      'What happens next. The patient sees this in plain '
                      'words.',
                    ),
                    _PlanItems(consult: c, note: note),
                    const SizedBox(height: 12),
                    _NoteField(
                      controller: _p,
                      label: 'Advice for the patient',
                      minLines: 4,
                      onChanged: (v) => _edit((n) => n.plan = v),
                    ),
                    const SizedBox(height: 12),
                    _SafetyAdvice(
                      value: note.safetyAdvice,
                      onChanged: (v) => _edit((n) => n.safetyAdvice = v),
                    ),
                  ],
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _SignBar(
        note: note,
        firstName: p.firstName,
        busy: _signing,
        error: _signError,
        onSign: _sign,
      ),
    );
  }
}

enum _Save { saved, saving, failed }

class _Loading extends StatelessWidget {
  const _Loading({
    required this.error,
    required this.onBack,
    required this.onRetry,
  });
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: NavidColors.bg,
      surfaceTintColor: Colors.transparent,
      leadingWidth: 64,
      leading: Padding(
        padding: const EdgeInsets.only(left: 20),
        child: Center(
          child: SquareIconButton(
            icon: Symbols.arrow_back_rounded,
            tooltip: 'Back',
            onPressed: onBack,
          ),
        ),
      ),
    ),
    body: Center(
      child: error == null
          ? const CircularProgressIndicator()
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Couldn’t load the note',
                    style: jakarta(
                      16,
                      FontWeight.w600,
                      color: NavidColors.forest,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: jakarta(
                      13,
                      FontWeight.w500,
                      color: NavidColors.muted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.consult,
    required this.onBack,
    this.locked = false,
    this.save = _Save.saved,
  });
  final Consult consult;
  final VoidCallback onBack;
  final bool locked;
  final _Save save;

  @override
  Widget build(BuildContext context) {
    final p = consult.patient;
    return Row(
      children: [
        SquareIconButton(
          icon: Symbols.arrow_back_rounded,
          tooltip: 'Back',
          onPressed: onBack,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${p.nameAge} · $todayLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
              ),
              const SizedBox(height: 2),
              Semantics(
                header: true,
                child: Text(
                  'Consult note',
                  style: display(
                    20,
                    FontWeight.w800,
                    color: NavidColors.forest,
                  ).copyWith(letterSpacing: -0.6),
                ),
              ),
            ],
          ),
        ),
        Builder(
          builder: (context) {
            final failed = !locked && save == _Save.failed;
            final fg = failed ? NavidColors.danger : NavidColors.green;
            final (icon, label) = locked
                ? (Symbols.lock_rounded, 'Locked')
                : switch (save) {
                    _Save.saved => (Symbols.cloud_done_rounded, 'Saved'),
                    _Save.saving => (Symbols.cloud_sync_rounded, 'Saving…'),
                    _Save.failed => (Symbols.cloud_off_rounded, 'Not saved'),
                  };
            return Semantics(
              liveRegion: true,
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: failed ? NavidColors.dangerSoft : NavidColors.mint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 14, color: fg),
                    const SizedBox(width: 4),
                    Text(label, style: jakarta(12, FontWeight.w700, color: fg)),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({
    required this.selected,
    required this.done,
    required this.onPick,
  });

  final NoteTab selected;
  final Map<NoteTab, bool> done;
  final ValueChanged<NoteTab> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: NavidColors.line,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          for (final t in NoteTab.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _TabButton(
                  tab: t,
                  selected: t == selected,
                  done: done[t] ?? false,
                  onTap: () => onPick(t),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.tab,
    required this.selected,
    required this.done,
    required this.onTap,
  });

  final NoteTab tab;
  final bool selected;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? NavidColors.forest : NavidColors.muted;
    return Semantics(
      button: true,
      selected: selected,
      label: '${tab.word}${done ? ', done' : ''}',
      excludeSemantics: true,
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Stack(
              children: [
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tab.letter,
                        style: jakarta(15, FontWeight.w800, color: color),
                      ),
                      FittedBox(
                        child: Text(
                          tab.word,
                          style: jakarta(11, FontWeight.w700, color: color),
                        ),
                      ),
                    ],
                  ),
                ),
                if (done)
                  const Positioned(
                    top: 4,
                    right: 4,
                    child: Icon(
                      Symbols.check_circle_rounded,
                      size: 13,
                      fill: 1,
                      color: NavidColors.forest,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Lead extends StatelessWidget {
  const _Lead(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: jakarta(
        13,
        FontWeight.w500,
        color: NavidColors.muted,
        height: 1.45,
      ),
    ),
  );
}

class _AiBanner extends StatelessWidget {
  const _AiBanner({
    required this.note,
    required this.firstName,
    required this.onCheck,
  });

  final NoteDraft note;
  final String firstName;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    if (note.aiChecked) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: NavidColors.mint,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Icon(
              Symbols.auto_awesome_rounded,
              size: 18,
              color: NavidColors.green,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                note.aiEdited
                    ? 'AI draft checked and edited by you.'
                    : 'AI draft checked by you. Edit freely.',
                style: jakarta(
                  12,
                  FontWeight.w600,
                  color: NavidColors.ink,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: NavidColors.forest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Symbols.auto_awesome_rounded,
                size: 18,
                color: NavidColors.lime,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AI draft · check before signing',
                  style: jakarta(13, FontWeight.w800, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Navid Assist wrote this from the call. $firstName agreed to AI '
            'notes. The audio is deleted once you sign.',
            style: jakarta(
              12,
              FontWeight.w500,
              color: NavidColors.mintStrong,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: onCheck,
            style: FilledButton.styleFrom(
              backgroundColor: NavidColors.lime,
              foregroundColor: NavidColors.forest,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
              textStyle: jakarta(13, FontWeight.w800),
            ),
            child: const Text('I’ve checked it'),
          ),
        ],
      ),
    );
  }
}

class _NoteField extends StatelessWidget {
  const _NoteField({
    required this.controller,
    required this.label,
    required this.minLines,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final int minLines;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    minLines: minLines,
    maxLines: null,
    keyboardType: TextInputType.multiline,
    textCapitalization: TextCapitalization.sentences,
    style: jakarta(14, FontWeight.w500, color: NavidColors.ink, height: 1.55),
    decoration: InputDecoration(
      labelText: label,
      alignLabelWithHint: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: NavidColors.faint),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: NavidColors.forest, width: 1.5),
      ),
    ),
    onChanged: onChanged,
  );
}

class _Vitals extends StatelessWidget {
  const _Vitals({required this.patientId});
  final String patientId;

  @override
  Widget build(BuildContext context) {
    final vitals = AppScope.of(context).chartOf(patientId).vitals;
    if (vitals.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          for (final (i, v) in vitals.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: NavidColors.cardShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.label,
                      style: jakarta(
                        11,
                        FontWeight.w600,
                        color: NavidColors.muted,
                      ),
                    ),
                    FittedBox(
                      child: Text(
                        '${v.value} ${v.unit}',
                        style: jakarta(
                          16,
                          FontWeight.w800,
                          color: v.level == VitalLevel.normal
                              ? NavidColors.ink
                              : NavidColors.warn,
                        ),
                      ),
                    ),
                    Text(
                      'Patient reported',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(
                        10,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExamLimit extends StatelessWidget {
  const _ExamLimit({required this.mode});
  final ConsultMode mode;

  @override
  Widget build(BuildContext context) {
    final (icon, text) = switch (mode) {
      ConsultMode.video => (
        Symbols.videocam_rounded,
        'Video exam only. Note what you could not check.',
      ),
      ConsultMode.audio => (
        Symbols.call_rounded,
        'Audio call, no exam. Note what you could not check.',
      ),
      ConsultMode.chat => (
        Symbols.chat_rounded,
        'Chat consult, no exam. Note what you could not check.',
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: NavidColors.warnSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: NavidColors.warn),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: jakarta(
                12,
                FontWeight.w500,
                color: NavidColors.warn,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Assessment extends StatelessWidget {
  const _Assessment({
    required this.note,
    required this.search,
    required this.onSearch,
    required this.onAdd,
    required this.onRemove,
  });

  final NoteDraft note;
  final TextEditingController search;
  final VoidCallback onSearch;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final results = searchIcd(search.text)
        .where((i) => !note.codes.contains(i.code))
        .take(5)
        .toList();
    final suggestions = (note.ai?.suggestedCodes ?? const <String>[])
        .where((c) => !note.codes.contains(c))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: search,
          onChanged: (_) => onSearch(),
          textInputAction: TextInputAction.search,
          style: jakarta(14, FontWeight.w500, color: NavidColors.ink),
          decoration: InputDecoration(
            hintText: 'Search diagnosis or ICD-10 code',
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: NavidColors.lineStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(
                color: NavidColors.forest,
                width: 1.5,
              ),
            ),
            prefixIcon: const Icon(
              Symbols.search_rounded,
              size: 20,
              color: NavidColors.muted,
            ),
            suffixIcon: search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Symbols.close_rounded),
                    onPressed: () {
                      search.clear();
                      onSearch();
                    },
                  ),
          ),
        ),
        if (search.text.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          if (results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No match. Try another word or code.',
                style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
              ),
            )
          else
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (final i in results)
                      ListTile(
                        title: Text(
                          i.name,
                          style: jakarta(
                            13,
                            FontWeight.w600,
                            color: NavidColors.ink,
                          ),
                        ),
                        leading: _CodeBox(i.code),
                        trailing: const Icon(
                          Symbols.add_rounded,
                          color: NavidColors.green,
                        ),
                        onTap: () => onAdd(i.code),
                      ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        for (final (n, code) in note.codes.indexed) ...[
          _ChosenCode(
            icd: icdByCode(code),
            role: n == 0 ? 'Main diagnosis' : 'Also present',
            onRemove: () => onRemove(code),
          ),
          const SizedBox(height: 8),
        ],
        if (note.codes.isEmpty)
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: NavidColors.dangerSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'Add at least one diagnosis code to sign the note.',
                style: jakarta(13, FontWeight.w500, color: NavidColors.danger),
              ),
            ),
          ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(
                Symbols.auto_awesome_rounded,
                size: 16,
                color: NavidColors.green,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AI suggestions from this note · you choose',
                  style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final code in suggestions)
                Tooltip(
                  message: 'Add $code ${icdByCode(code).name}',
                  child: Material(
                    color: Colors.white,
                    shape: const StadiumBorder(
                      side: BorderSide(color: NavidColors.faint),
                    ),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => onAdd(code),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Symbols.add_rounded,
                              size: 16,
                              color: NavidColors.forest,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '$code ${icdByCode(code).shortName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: jakarta(
                                  12,
                                  FontWeight.w700,
                                  color: NavidColors.forest,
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
          ),
        ],
      ],
    );
  }
}

class _CodeBox extends StatelessWidget {
  const _CodeBox(this.code);
  final String code;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 56),
    height: 28,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      color: NavidColors.forest,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Center(
      widthFactor: 1,
      child: Text(
        code,
        style: jakarta(12, FontWeight.w800, color: Colors.white),
      ),
    ),
  );
}

class _ChosenCode extends StatelessWidget {
  const _ChosenCode({
    required this.icd,
    required this.role,
    required this.onRemove,
  });

  final Icd icd;
  final String role;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Row(
        children: [
          _CodeBox(icd.code),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  icd.name,
                  style: jakarta(
                    13,
                    FontWeight.w700,
                    color: NavidColors.ink,
                    height: 1.3,
                  ),
                ),
                Text(
                  role,
                  style: jakarta(11, FontWeight.w500, color: NavidColors.muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove ${icd.code}',
            onPressed: onRemove,
            icon: const Icon(Symbols.close_rounded, size: 20),
            color: NavidColors.muted,
          ),
        ],
      ),
    );
  }
}

class _PlanItems extends StatelessWidget {
  const _PlanItems({required this.consult, required this.note});
  final Consult consult;
  final NoteDraft note;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rxs = app.prescriptionsFor(consult.id);
    final esc = app.escalationFor(consult.id);
    final labs = app.labOrdersFor(consult.id);
    final rxDetail = rxs.isEmpty
        ? 'None yet · tap to prescribe'
        : rxs
              .map(
                (r) => r.overrideReason == null
                    ? '${r.label} · safety checked'
                    : '${r.label} · override: ${r.overrideReason}',
              )
              .join('\n');
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Column(
        children: [
          _PlanRow(
            icon: Symbols.prescriptions_rounded,
            title: 'Prescription',
            detail: rxDetail,
            onTap: () => context.push('/d/consult/${consult.id}/rx'),
          ),
          const Divider(
            height: 1,
            indent: 14,
            endIndent: 14,
            color: NavidColors.line,
          ),
          _PlanRow(
            icon: Symbols.labs_rounded,
            title: 'Tests',
            detail: labs.isNotEmpty
                ? labs.map((o) => '${o.names} · ${o.code}').join('\n')
                : note.ai?.tests != null
                ? 'Suggested: ${note.ai!.tests} · tap to order'
                : 'None ordered · tap to order',
            onTap: () => context.push('/d/consult/${consult.id}/labs'),
          ),
          const Divider(
            height: 1,
            indent: 14,
            endIndent: 14,
            color: NavidColors.line,
          ),
          _PlanRow(
            icon: Symbols.event_repeat_rounded,
            title: 'Follow-up',
            detail: note.ai?.followUp ?? 'Not booked',
          ),
          if (esc != null) ...[
            const Divider(
              height: 1,
              indent: 14,
              endIndent: 14,
              color: NavidColors.line,
            ),
            _PlanRow(
              icon: Symbols.local_hospital_rounded,
              title: 'Escalated',
              detail: '${esc.urgency.label} · ${esc.facility.name}',
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({
    required this.icon,
    required this.title,
    required this.detail,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      horizontalTitleGap: 12,
      minLeadingWidth: 22,
      leading: Icon(icon, size: 22, color: NavidColors.forest),
      title: Text(
        title,
        style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
      ),
      subtitle: Text(
        detail,
        style: jakarta(
          12,
          FontWeight.w500,
          color: NavidColors.muted,
          height: 1.4,
        ),
      ),
      trailing: onTap == null
          ? null
          : const Icon(Symbols.chevron_right_rounded, color: NavidColors.muted),
      onTap: onTap,
    ),
  );
}

class _SafetyAdvice extends StatelessWidget {
  const _SafetyAdvice({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: value ? NavidColors.mint : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: value ? NavidColors.forest : NavidColors.line,
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: CheckboxListTile(
        value: value,
        onChanged: (v) => onChanged(v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        activeColor: NavidColors.forest,
        checkboxShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
        ),
        side: const BorderSide(color: NavidColors.lineStrong, width: 2),
        title: Text(
          'Safety advice given',
          style: jakarta(14, FontWeight.w700, color: NavidColors.forest),
        ),
        subtitle: Text(
          'Told the patient which signs mean go to hospital now',
          style: jakarta(
            12,
            FontWeight.w500,
            color: NavidColors.muted,
            height: 1.4,
          ),
        ),
      ),
    );
  }
}

class _SignBar extends StatelessWidget {
  const _SignBar({
    required this.note,
    required this.firstName,
    required this.onSign,
    this.busy = false,
    this.error,
  });

  final NoteDraft note;
  final String firstName;
  final VoidCallback onSign;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final hint =
        error ??
        (!note.aiOk
            ? 'Needs: check the AI draft (S and O)'
            : note.codes.isEmpty
            ? 'Needs: a diagnosis code (Assessment)'
            : !note.safetyAdvice
            ? 'Needs: safety advice ticked (Plan)'
            : 'Signing locks the note and sends the summary to $firstName');
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: jakarta(
                    12,
                    error == null ? FontWeight.w500 : FontWeight.w600,
                    color: error == null
                        ? NavidColors.muted
                        : NavidColors.danger,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: NavidColors.forest,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: NavidColors.line,
                  disabledForegroundColor: NavidColors.muted,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                  textStyle: jakarta(16, FontWeight.w700),
                ),
                onPressed: note.canSign && !busy ? onSign : null,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Symbols.signature_rounded, size: 20),
                label: Text(busy ? 'Signing…' : 'Sign note'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A signed note: locked, read-only.
class _SignedView extends StatelessWidget {
  const _SignedView({
    required this.consult,
    required this.note,
    required this.onBack,
  });

  final Consult consult;
  final NoteDraft note;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final next = app.next;
    final p = consult.patient;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            _Header(consult: consult, onBack: onBack, locked: true),
            const SizedBox(height: 28),
            Center(
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: NavidColors.forest,
                  borderRadius: BorderRadius.circular(32),
                ),
                child: const Icon(
                  Symbols.lock_rounded,
                  color: NavidColors.lime,
                  size: 44,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Semantics(
              liveRegion: true,
              child: Text(
                'Note signed and locked',
                semanticsLabel: 'Note signed and locked',
                textAlign: TextAlign.center,
                style: display(
                  22,
                  FontWeight.w800,
                  color: NavidColors.forest,
                ).copyWith(letterSpacing: -0.7),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Signed by $doctorName at ${note.signedAt}. To change '
                'it later, add a dated addendum. ${p.firstName}’s '
                'summary is ready.',
                textAlign: TextAlign.center,
                style: jakarta(
                  15,
                  FontWeight.w500,
                  color: NavidColors.muted,
                  height: 1.55,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                boxShadow: NavidColors.cardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ReadSection('Subjective', note.subjective),
                  _ReadSection('Objective', note.objective),
                  _ReadSection(
                    'Assessment',
                    note.codes.map((c) => '$c ${icdByCode(c).name}').join('\n'),
                  ),
                  _ReadSection('Plan', note.plan, last: true),
                  if (note.hasAi) ...[
                    const SizedBox(height: 12),
                    Text(
                      note.aiEdited
                          ? 'Started from an AI draft. Checked and edited '
                                'by you.'
                          : 'Started from an AI draft. Checked by you.',
                      style: jakarta(
                        12,
                        FontWeight.w500,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: NavidColors.line)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NavidColors.forest,
                      minimumSize: const Size.fromHeight(52),
                      shape: const StadiumBorder(),
                      side: const BorderSide(
                        color: NavidColors.forest,
                        width: 1.5,
                      ),
                    ),
                    onPressed: () => showDemoNote(
                      context,
                      'Addenda come with the full note history.',
                    ),
                    child: const Text('Add addendum'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: NavidColors.forest,
                      minimumSize: const Size.fromHeight(52),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => context.go('/d/today'),
                    child: FittedBox(
                      child: Text(
                        next == null ? 'Back to today' : 'Next patient',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadSection extends StatelessWidget {
  const _ReadSection(this.title, this.body, {this.last = false});
  final String title;
  final String body;
  final bool last;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: last ? 0 : 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: jakarta(12, FontWeight.w700, color: NavidColors.muted),
        ),
        const SizedBox(height: 4),
        Text(
          body.trim().isEmpty ? 'Nothing written.' : body,
          style: jakarta(
            14,
            FontWeight.w500,
            color: NavidColors.ink,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

class _NotFound extends StatelessWidget {
  const _NotFound();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: Text(
        'We couldn’t find that consult.',
        style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
      ),
    ),
  );
}
