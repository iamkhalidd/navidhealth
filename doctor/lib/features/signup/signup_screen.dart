import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';

const specialties = [
  'Cardiology',
  'Dermatology',
  'Family medicine',
  'General practice',
  'Internal medicine',
  'Obstetrics & gynaecology',
  'Paediatrics',
  'Psychiatry',
];

/// Demo outcome of the review, picked on the last step.
enum Review { inReview, approved, changes }

class _Doc {
  const _Doc(this.name, this.detail, this.icon, {this.required = true});
  final String name;
  final String detail;
  final IconData icon;
  final bool required;
}

const _docs = [
  _Doc(
    'Full registration certificate',
    'MDCN full registration',
    Symbols.workspace_premium_rounded,
  ),
  _Doc(
    'Annual practising licence 2026',
    'Must not expire before 31 Dec 2026',
    Symbols.badge_rounded,
  ),
  _Doc(
    'Specialist certificate (optional)',
    'Fellowship, WACP or NPMCN',
    Symbols.school_rounded,
    required: false,
  ),
];

const _fakeFiles = ['certificate.pdf', 'licence-2026.jpg', 'fellowship.pdf'];

/// Apply to join: details, licence documents, identity, then the result.
/// The account stays pending until Navid has checked everything.
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  int _step = 0;
  bool _tried = false;

  final _name = TextEditingController();
  final _folio = TextEditingController();
  final _phone = TextEditingController();
  final _nin = TextEditingController();
  String? _specialty;
  final List<bool> _uploaded = [false, false, false];
  bool _selfie = false;
  Review _review = Review.inReview;
  bool _sent = false;

  static const _titles = [
    'Your details',
    'Licence documents',
    'Confirm it’s you',
    'Application',
  ];

  @override
  void dispose() {
    for (final c in [_name, _folio, _phone, _nin]) {
      c.dispose();
    }
    super.dispose();
  }

  // Step 1 checks.
  String? get _nameError => _name.text.trim().split(RegExp(r'\s+')).length < 2
      ? 'Enter your first and last name'
      : null;
  String? get _specialtyError => _specialty == null ? 'Pick a specialty' : null;
  String? get _folioError =>
      RegExp(r'^MDCN/R/\d{4,6}$').hasMatch(_folio.text.trim().toUpperCase())
      ? null
      : 'Use the format MDCN/R/12345';
  String? get _phoneError => RegExp(r'^[789][01]\d{8}$').hasMatch(_phone.text)
      ? null
      : 'Enter 10 digits, e.g. 803 123 4567';
  String? get _ninError =>
      _nin.text.length == 11 ? null : 'Your NIN has 11 digits';

  bool get _detailsOk =>
      _nameError == null &&
      _specialtyError == null &&
      _folioError == null &&
      _phoneError == null;

  bool get _docsOk => [
    for (final (i, d) in _docs.indexed)
      if (d.required) _uploaded[i],
  ].every((x) => x);

  bool get _idOk => _selfie && _ninError == null;

  String get _lastName {
    final parts = _name.text.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? '' : parts.last;
  }

  void _next() {
    final ok = switch (_step) {
      0 => _detailsOk,
      1 => _docsOk,
      2 => _idOk,
      _ => true,
    };
    if (!ok) {
      setState(() => _tried = true);
      return;
    }
    FocusScope.of(context).unfocus();
    if (_step == 2 && !_sent) {
      _sent = true;
      AppScope.read(context).submitApplication(
        name: _name.text.trim(),
        specialty: _specialty!,
        folio: _folio.text.trim().toUpperCase(),
      );
    }
    setState(() {
      _step++;
      _tried = false;
    });
  }

  void _previous() {
    if (_step == 0 || _step == 3) {
      _leave();
    } else {
      setState(() {
        _step--;
        _tried = false;
      });
    }
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/d/login');
    }
  }

  /// "Needs changes": go back and replace the licence photo.
  void _fixLicence() => setState(() {
    _uploaded[1] = false;
    _review = Review.inReview;
    _step = 1;
  });

  void _startApproved() {
    AppScope.read(context).signIn();
    context.go('/d/profile');
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: PopScope(
      canPop: _step == 0 || _step == 3,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _previous();
      },
      child: Scaffold(
        backgroundColor: NavidColors.bg,
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              Row(
                children: [
                  SquareIconButton(
                    onPressed: _previous,
                    tooltip: _step == 0 || _step == 3
                        ? 'Back to sign in'
                        : 'Previous step',
                    icon: Symbols.arrow_back_rounded,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Apply to join · step ${_step + 1} of 4',
                          style: jakarta(
                            12,
                            FontWeight.w700,
                            color: NavidColors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Semantics(
                          header: true,
                          child: Text(
                            _titles[_step],
                            style: display(
                              20,
                              FontWeight.w700,
                              color: NavidColors.forest,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 14),
                    _Progress(step: _step),
                    const SizedBox(height: 18),
                    ...switch (_step) {
                      0 => _details(),
                      1 => _documents(),
                      2 => _identity(),
                      _ => _result(),
                    },
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _bottomBar(),
      ),
    ),
  );

  List<Widget> _details() => [
    TextField(
      controller: _name,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.name],
      onChanged: (_) => setState(() {}),
      decoration: _deco(
        labelText: 'Full name (as on your licence)',
        helperText: 'Title is added for you',
        errorText: _tried ? _nameError : null,
      ),
    ),
    const SizedBox(height: 14),
    DropdownButtonFormField<String>(
      initialValue: _specialty,
      isExpanded: true,
      items: [
        for (final s in specialties) DropdownMenuItem(value: s, child: Text(s)),
      ],
      onChanged: (v) => setState(() => _specialty = v),
      decoration: _deco(
        labelText: 'Specialty',
        helperText: 'From the MDCN list',
        errorText: _tried ? _specialtyError : null,
      ),
    ),
    const SizedBox(height: 14),
    TextField(
      controller: _folio,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.next,
      onChanged: (_) => setState(() {}),
      decoration: _deco(
        labelText: 'MDCN folio number',
        hintText: 'e.g. MDCN/R/48213',
        helperText: 'On your full registration certificate',
        errorText: _tried ? _folioError : null,
      ),
    ),
    const SizedBox(height: 14),
    TextField(
      controller: _phone,
      keyboardType: TextInputType.phone,
      maxLength: 10,
      autofillHints: const [AutofillHints.telephoneNumberNational],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => setState(() {}),
      decoration: _deco(
        labelText: 'Phone',
        prefixText: '+234 ',
        helperText: 'We send a code to check it',
        counterText: '',
        errorText: _tried ? _phoneError : null,
      ),
    ),
  ];

  List<Widget> _documents() => [
    Text(
      'Clear photos or PDFs. We check each one with the MDCN register.',
      style: jakarta(
        13,
        FontWeight.w500,
        color: NavidColors.muted,
        height: 1.5,
      ),
    ),
    const SizedBox(height: 12),
    for (final (i, d) in _docs.indexed) ...[
      _DocCard(
        doc: d,
        uploaded: _uploaded[i],
        file: _fakeFiles[i],
        onTap: () {
          setState(() => _uploaded[i] = true);
          showDemoNote(context, 'Demo: ${_fakeFiles[i]} added.');
        },
      ),
      const SizedBox(height: 10),
    ],
    if (_tried && !_docsOk)
      Semantics(
        liveRegion: true,
        child: Text(
          'Upload your registration certificate and 2026 licence.',
          style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
        ),
      ),
  ];

  List<Widget> _identity() => [
    Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: NavidColors.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Semantics(
              button: true,
              label: _selfie ? 'Retake selfie' : 'Take a selfie',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => _selfie = true),
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: _selfie ? NavidColors.limeSoft : NavidColors.mint,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _selfie ? NavidColors.green : NavidColors.faint,
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    _selfie ? Symbols.check_rounded : Symbols.face_rounded,
                    size: 48,
                    color: NavidColors.greenDark,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: Text(
                _selfie ? 'Selfie taken' : 'Take a selfie',
                style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _selfie ? 'Tap the circle to retake it.' : 'We match it to your licence photo. Good light, no glasses.',
              textAlign: TextAlign.center,
              style: jakarta(
                12,
                FontWeight.w500,
                color: NavidColors.muted,
                height: 1.45,
              ),
            ),
            if (_tried && !_selfie) ...[
              const SizedBox(height: 6),
              Text(
                'Take a selfie to continue',
                style: jakarta(12, FontWeight.w600, color: NavidColors.danger),
              ),
            ],
          ],
        ),
      ),
    ),
    const SizedBox(height: 14),
    TextField(
      controller: _nin,
      keyboardType: TextInputType.number,
      maxLength: 11,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => setState(() {}),
      decoration: _deco(
        labelText: 'NIN (National Identity Number)',
        helperText:
            'Checked with NIMC. We don’t store the number after the check.',
        helperMaxLines: 2,
        counterText: '',
        errorText: _tried ? _ninError : null,
      ),
    ),
  ];

  List<Widget> _result() {
    final (icon, title, body, bg, badge, fg) = switch (_review) {
      Review.inReview => (
        Symbols.hourglass_top_rounded,
        'We’re checking your documents',
        'Usually 2 working days. We’ll text you when it’s done. '
            'You can’t see patients until then.',
        Colors.white,
        NavidColors.mint,
        NavidColors.greenDark,
      ),
      Review.approved => (
        Symbols.verified_rounded,
        'You’re approved',
        'Welcome to Navid, Dr. $_lastName. Your MDCN details show on your '
            'profile so patients can trust them.',
        NavidColors.mint,
        NavidColors.limeSoft,
        NavidColors.greenDark,
      ),
      Review.changes => (
        Symbols.error_rounded,
        'One thing to fix',
        'Your practising licence photo is blurry, so we can’t read the '
            'expiry date. Upload a clearer one.',
        NavidColors.warnSoft,
        Colors.white,
        NavidColors.warn,
      ),
    };
    final checking = _review == Review.inReview;
    final blurry = _review == Review.changes;
    final checks = [
      ('MDCN folio found', checking ? 'Checking' : 'Done', true),
      (
        'Practising licence 2026',
        blurry
            ? 'Re-upload'
            : checking
            ? 'Checking'
            : 'Done',
        !blurry,
      ),
      ('Selfie matches licence', checking ? 'Checking' : 'Done', true),
      ('NIN checked with NIMC', 'Done', true),
    ];
    return [
      Semantics(
        label: 'Demo: review result',
        container: true,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: NavidColors.cardShadow,
          ),
          child: Row(
            children: [
              for (final (v, label) in const [
                (Review.inReview, 'In review'),
                (Review.approved, 'Approved'),
                (Review.changes, 'Needs changes'),
              ]) ...[
                if (v != Review.inReview) const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    selected: _review == v,
                    button: true,
                    child: Material(
                      color: _review == v
                          ? NavidColors.forest
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setState(() => _review = v),
                        child: SizedBox(
                          height: 40,
                          child: Center(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: jakarta(
                                12,
                                FontWeight.w700,
                                color: _review == v
                                    ? Colors.white
                                    : NavidColors.forest,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: NavidColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: badge,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, size: 28, color: fg),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: jakarta(18, FontWeight.w800, color: NavidColors.forest),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                style: jakarta(
                  13,
                  FontWeight.w500,
                  color: NavidColors.ink,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          boxShadow: NavidColors.cardShadow,
        ),
        child: Column(
          children: [
            for (final (i, (k, v, ok)) in checks.indexed) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      !ok
                          ? Symbols.error_rounded
                          : v == 'Checking'
                          ? Symbols.pending_rounded
                          : Symbols.check_circle_rounded,
                      size: 22,
                      color: !ok
                          ? NavidColors.warn
                          : v == 'Checking'
                          ? NavidColors.faint
                          : NavidColors.forest,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        k,
                        style: jakarta(
                          14,
                          FontWeight.w500,
                          color: NavidColors.ink,
                        ),
                      ),
                    ),
                    Text(
                      v,
                      style: jakarta(
                        12,
                        FontWeight.w700,
                        color: NavidColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _bottomBar() {
    final Widget button = switch ((_step, _review)) {
      (3, Review.approved) => FilledButton(
        onPressed: _startApproved,
        child: const Text('Set up my profile'),
      ),
      (3, Review.changes) => FilledButton(
        onPressed: _fixLicence,
        child: const Text('Upload a clearer photo'),
      ),
      (3, _) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: NavidColors.forest,
          side: const BorderSide(color: NavidColors.forest, width: 1.5),
          textStyle: jakarta(16, FontWeight.w700),
        ),
        onPressed: () => context.go('/d/login'),
        child: const Text('Back to sign in'),
      ),
      _ => FilledButton(
        onPressed: _next,
        child: Text(_step == 2 ? 'Send application' : 'Continue'),
      ),
    };
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: NavidColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: SizedBox(
            height: 52,
            child: FilledButtonTheme(
              data: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  backgroundColor: NavidColors.forest,
                  foregroundColor: Colors.white,
                  textStyle: jakarta(16, FontWeight.w700),
                ),
              ),
              child: button,
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Step ${step + 1} of 4',
    child: Row(
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 6,
              decoration: BoxDecoration(
                color: i <= step ? NavidColors.forest : NavidColors.lineStrong,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _DocCard extends StatelessWidget {
  const _DocCard({
    required this.doc,
    required this.uploaded,
    required this.file,
    required this.onTap,
  });

  final _Doc doc;
  final bool uploaded;
  final String file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: uploaded ? NavidColors.forest : NavidColors.line,
        width: 1.5,
      ),
    ),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: uploaded ? NavidColors.mintStrong : NavidColors.bg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            doc.icon,
            size: 22,
            color: uploaded ? NavidColors.green : NavidColors.forest,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                doc.name,
                style: jakarta(14, FontWeight.w700, color: NavidColors.ink),
              ),
              const SizedBox(height: 2),
              Text(
                uploaded ? 'Uploaded · $file' : doc.detail,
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
        uploaded
            ? OutlinedButton(
                onPressed: onTap,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  foregroundColor: NavidColors.forest,
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: NavidColors.lineStrong),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: jakarta(13, FontWeight.w700),
                ),
                child: Text('Replace', semanticsLabel: 'Replace ${doc.name}'),
              )
            : FilledButton(
                onPressed: onTap,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  backgroundColor: NavidColors.forest,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: jakarta(13, FontWeight.w700),
                ),
                child: Text('Upload', semanticsLabel: 'Upload ${doc.name}'),
              ),
      ],
    ),
  );
}

InputDecoration _deco({
  String? labelText,
  String? hintText,
  String? helperText,
  int? helperMaxLines,
  String? prefixText,
  String? counterText,
  String? errorText,
}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    helperText: helperText,
    helperMaxLines: helperMaxLines,
    prefixText: prefixText,
    counterText: counterText,
    errorText: errorText,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: jakarta(13, FontWeight.w700, color: NavidColors.forest),
    floatingLabelStyle: jakarta(13, FontWeight.w700, color: NavidColors.forest),
    helperStyle: jakarta(12, FontWeight.w500, color: NavidColors.muted),
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
    border: b(NavidColors.faint),
    enabledBorder: b(NavidColors.faint),
    focusedBorder: b(NavidColors.forest, 2),
    errorBorder: b(NavidColors.danger),
    focusedErrorBorder: b(NavidColors.danger, 2),
  );
}
