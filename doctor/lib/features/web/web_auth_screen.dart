import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';

enum _Role { patient, doctor }

/// Web sign-in for patients and doctors. Doctors sign in with work email,
/// password and a 6-digit code, then land on the consult console.
/// The patient web app isn't built yet, so the patient tab stops at a note.
class WebAuthScreen extends StatefulWidget {
  const WebAuthScreen({super.key});

  @override
  State<WebAuthScreen> createState() => _WebAuthScreenState();
}

class _WebAuthScreenState extends State<WebAuthScreen> {
  _Role _role = _Role.doctor;
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _showPassword = false;
  bool _codeStep = false;
  bool _busy = false;
  String? _codeError;

  @override
  void initState() {
    super.initState();
    for (final c in [_phone, _email, _password, _code]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_phone, _email, _password, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _patient => _role == _Role.patient;

  bool get _emailOk =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());

  bool get _canSignIn => _emailOk && _password.text.length >= 6 && !_busy;

  bool get _phoneOk => _phone.text.replaceAll(RegExp(r'\D'), '').length >= 10;

  Future<void> _signIn() async {
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _codeStep = true;
    });
  }

  Future<void> _verify() async {
    // Demo: any 6 digits work except 000000.
    if (_code.text == '000000') {
      setState(() => _codeError = 'That code is wrong or has expired.');
      return;
    }
    setState(() {
      _busy = true;
      _codeError = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    AppScope.read(context).signIn();
  }

  void _pick(_Role r) => setState(() {
    _role = r;
    _codeStep = false;
    _code.clear();
    _codeError = null;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: NavidColors.surfaceAlt,
    body: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final form = Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 40 : 20,
              vertical: wide ? 48 : 24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _form(context),
            ),
          ),
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 52, child: _Hero(patient: _patient, wide: true)),
              Expanded(flex: 48, child: SafeArea(left: false, child: form)),
            ],
          );
        }
        return ListView(
          padding: EdgeInsets.zero,
          children: [
            _Hero(patient: _patient, wide: false),
            form,
          ],
        );
      },
    ),
  );

  Widget _form(BuildContext context) {
    final roles = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE1E7DB),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          for (final (r, label) in const [
            (_Role.patient, 'I’m a patient'),
            (_Role.doctor, 'I’m a doctor'),
          ])
            Expanded(
              child: Semantics(
                selected: r == _role,
                button: true,
                child: Material(
                  color: r == _role ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _pick(r),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      child: Text(
                        label,
                        style: jakarta(
                          14,
                          FontWeight.w600,
                          color: r == _role
                              ? NavidColors.forest
                              : NavidColors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final (title, sub) = _patient
        ? ('Sign in or sign up', 'We will text a 6-digit code to your phone.')
        : _codeStep
        ? (
            'Enter your code',
            'Open your authenticator app and type the 6-digit code for Navid.',
          )
        : ('Clinician sign in', 'Use the email your clinic registered.');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        roles,
        const SizedBox(height: 22),
        Row(
          children: [
            if (_codeStep && !_patient) ...[
              IconButton(
                tooltip: 'Back',
                onPressed: () => setState(() {
                  _codeStep = false;
                  _code.clear();
                  _codeError = null;
                }),
                icon: const Icon(Symbols.arrow_back_rounded),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: jakarta(
                    28,
                    FontWeight.w600,
                    color: NavidColors.forest,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          sub,
          style: jakarta(15, FontWeight.w500, color: NavidColors.muted),
        ),
        const SizedBox(height: 22),
        if (_patient)
          ..._patientFields(context)
        else if (_codeStep)
          ..._codeFields(context)
        else
          ..._doctorFields(context),
        const SizedBox(height: 22),
        _footer(context),
      ],
    );
  }

  List<Widget> _patientFields(BuildContext context) => [
    TextField(
      controller: _phone,
      keyboardType: TextInputType.phone,
      autofillHints: const [AutofillHints.telephoneNumberNational],
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d ]')),
        LengthLimitingTextInputFormatter(13),
      ],
      decoration: const InputDecoration(
        labelText: 'Phone number',
        prefixText: '+234 ',
        hintText: '803 555 0142',
      ),
    ),
    const SizedBox(height: 16),
    FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: NavidColors.green,
        minimumSize: const Size.fromHeight(56),
      ),
      onPressed: _phoneOk
          ? () => showDemoNote(
              context,
              'Patient web isn’t built yet. Patients sign in on the Navid app '
              'for now.',
            )
          : null,
      child: const Text('Send me a code'),
    ),
  ];

  List<Widget> _doctorFields(BuildContext context) => [
    AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Work email',
              hintText: 'name@clinic.ng',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _password,
            obscureText: !_showPassword,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _canSignIn ? _signIn() : null,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(
                  _showPassword
                      ? Symbols.visibility_off_rounded
                      : Symbols.visibility_rounded,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        onPressed: () =>
            showDemoNote(context, 'Password reset is not in the demo.'),
        child: const Text('Forgot password?'),
      ),
    ),
    const SizedBox(height: 4),
    FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      onPressed: _canSignIn ? _signIn : null,
      child: Text(_busy ? 'Checking…' : 'Sign in to clinic'),
    ),
    const SizedBox(height: 10),
    OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: () => showDemoNote(
        context,
        'Hospital SSO is set up per hospital. Not in the demo.',
      ),
      icon: const Icon(Symbols.domain_rounded, size: 18),
      label: const Text('Sign in with hospital SSO'),
    ),
    const SizedBox(height: 8),
    Text(
      'Demo: any email and a password of 6+ characters work.',
      textAlign: TextAlign.center,
      style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
    ),
  ];

  List<Widget> _codeFields(BuildContext context) => [
    TextField(
      controller: _code,
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 6,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onSubmitted: (_) => _code.text.length == 6 && !_busy ? _verify() : null,
      textAlign: TextAlign.center,
      style: jakarta(24, FontWeight.w600, color: NavidColors.forest),
      decoration: InputDecoration(
        labelText: '6-digit code',
        errorText: _codeError,
        counterText: '',
      ),
    ),
    const SizedBox(height: 16),
    FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      onPressed: _code.text.length == 6 && !_busy ? _verify : null,
      child: Text(_busy ? 'Signing in…' : 'Verify and sign in'),
    ),
    const SizedBox(height: 8),
    Text(
      'Demo: any 6 digits work. 000000 shows the wrong-code message.',
      textAlign: TextAlign.center,
      style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
    ),
  ];

  Widget _footer(BuildContext context) {
    final link = jakarta(12, FontWeight.w600, color: NavidColors.green);
    TapGestureRecognizer tap(VoidCallback f) =>
        TapGestureRecognizer()..onTap = f;
    return Text.rich(
      TextSpan(
        style: jakarta(
          12,
          FontWeight.w500,
          color: NavidColors.muted,
          height: 1.6,
        ),
        children: [
          if (!_patient) ...[
            const TextSpan(text: 'New to Navid? '),
            TextSpan(
              text: 'Apply to join',
              style: link,
              recognizer: tap(() => context.go('/d/signup')),
            ),
            const TextSpan(text: ' and we verify your licence first. '),
          ],
          const TextSpan(text: 'By continuing you agree to the '),
          TextSpan(
            text: 'Terms',
            style: link,
            recognizer: tap(
              () => showDemoNote(context, 'Terms aren’t in the demo.'),
            ),
          ),
          const TextSpan(text: ' and '),
          TextSpan(
            text: 'Privacy policy',
            style: link,
            recognizer: tap(
              () => showDemoNote(
                context,
                'The privacy policy isn’t in the demo.',
              ),
            ),
          ),
          const TextSpan(text: '.'),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.patient, required this.wide});
  final bool patient;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final title = patient
        ? 'Care from licensed doctors, wherever you are.'
        : 'Your clinic, open from any screen.';
    final body = patient
        ? 'Book video, audio or chat consults, get prescriptions sent to your '
              'pharmacy, and keep your records in one place.'
        : 'Run your waiting room, consult on video, write e-prescriptions and '
              'sign notes, all from your browser.';
    final points = patient
        ? const [
            'Doctors online 24/7',
            'Encrypted records',
            'Pharmacy delivery',
          ]
        : const ['MDCN-verified network', 'e-Prescriptions', 'Weekly payouts'];

    final logo = Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: NavidColors.lime,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            'N',
            style: jakarta(20, FontWeight.w600, color: NavidColors.forest),
          ),
        ),
        const SizedBox(width: 10),
        Text('Navid', style: jakarta(22, FontWeight.w600, color: Colors.white)),
      ],
    );

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            title,
            style: jakarta(
              wide ? 44 : 28,
              FontWeight.w600,
              color: Colors.white,
              height: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            body,
            style: jakarta(
              wide ? 17 : 15,
              FontWeight.w500,
              color: const Color(0xFFE0F5BE),
              height: 1.55,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final p in points)
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: NavidColors.forest2,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Symbols.check_rounded,
                      size: 16,
                      color: NavidColors.lime,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      p,
                      style: jakarta(13, FontWeight.w600, color: Colors.white),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );

    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(color: NavidColors.forest),
      child: Stack(
        children: [
          if (wide) ...[
            const Positioned(
              right: -200,
              bottom: -260,
              child: _Dot(460, NavidColors.forest2),
            ),
            const Positioned(
              right: -50,
              bottom: -70,
              child: _Dot(220, NavidColors.lime),
            ),
            const Positioned(
              right: 190,
              bottom: 150,
              child: _Dot(72, NavidColors.mint),
            ),
          ],
          SafeArea(
            right: false,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 56 : 20,
                vertical: wide ? 48 : 24,
              ),
              child: wide
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [logo, const Spacer(), copy, const Spacer()],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [logo, const SizedBox(height: 24), copy],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.size, this.color);
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}
