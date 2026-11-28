import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';

/// Doctor sign-in: MDCN folio number and password, then a 6-digit code from
/// an authenticator app.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _folio = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _showPassword = false;
  bool _keep = true;
  bool _codeStep = false;
  bool _busy = false;
  String? _codeError;
  String? _passwordError;
  n.Challenge? _challenge;

  @override
  void initState() {
    super.initState();
    for (final c in [_folio, _password, _code]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _folio.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  bool get _canContinue =>
      _folio.text.trim().length >= 4 && _password.text.length >= 6;

  Future<void> _continue() async {
    final app = AppScope.read(context);
    setState(() {
      _busy = true;
      _passwordError = null;
    });
    if (!app.isDemo) {
      try {
        final c = await app.startLogin(_folio.text, _password.text);
        if (!mounted) return;
        setState(() {
          _challenge = c;
          _busy = false;
          _codeStep = true;
        });
      } on n.ApiException catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _passwordError = e.message;
        });
      }
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _codeStep = true;
    });
  }

  Future<void> _verify() async {
    final app = AppScope.read(context);
    if (!app.isDemo) {
      setState(() {
        _busy = true;
        _codeError = null;
      });
      try {
        await app.finishLogin(_challenge!.id, _code.text);
      } on n.ApiException catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _codeError = e.message;
        });
      }
      return;
    }
    // Demo: any 6 digits work except 000000, which shows the wrong-code state.
    if (_code.text == '000000') {
      setState(() => _codeError = 'That code is wrong or has expired.');
      return;
    }
    setState(() {
      _busy = true;
      _codeError = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    AppScope.read(context).signIn();
  }

  void _back() => setState(() {
    _codeStep = false;
    _code.clear();
    _codeError = null;
  });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_codeStep,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: NavidColors.bg,
          body: ListView(
            padding: EdgeInsets.zero,
            children: [
              _codeStep
                  ? _Header(
                      onBack: _back,
                      eyebrow: 'Two-step check',
                      title: 'Enter your code',
                      body: _challenge?.method == 'sms'
                          ? 'We texted a 6-digit code to '
                                '${_challenge?.phoneHint ?? 'your phone'}.'
                          : 'Open your authenticator app and type the 6-digit '
                                'code for Navid.',
                    )
                  : const _Header(
                      eyebrow: 'Sign in',
                      title: 'Welcome back, doctor',
                      body:
                          'Sign in to see your waiting room and today’s '
                          'consults.',
                    ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                child: _codeStep ? _codeForm(context) : _passwordForm(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _passwordForm(BuildContext context) {
    final demo = AppScope.of(context).isDemo;
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FieldLabel(
            'MDCN folio number',
            child: TextField(
              controller: _folio,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.characters,
              autofillHints: const [AutofillHints.username],
              style: _fieldText,
              decoration: _field(hint: 'e.g. MDCN/R/48213'),
            ),
          ),
          const SizedBox(height: 14),
          _FieldLabel(
            'Password',
            child: TextField(
              controller: _password,
              obscureText: !_showPassword,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _canContinue && !_busy ? _continue() : null,
              style: _fieldText,
              decoration: _field(
                error: _passwordError,
                suffix: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: NavidColors.muted,
                    minimumSize: const Size(44, 44),
                    textStyle: jakarta(12, FontWeight.w700),
                  ),
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                  child: Text(
                    _showPassword ? 'Hide' : 'Show',
                    semanticsLabel: _showPassword
                        ? 'Hide password'
                        : 'Show password',
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  checked: _keep,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _keep = !_keep),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Row(
                        children: [
                          _Box(on: _keep),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Keep me signed in',
                              style: jakarta(
                                13,
                                FontWeight.w600,
                                color: NavidColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: NavidColors.green,
                  textStyle: jakarta(13, FontWeight.w700),
                ),
                onPressed: () =>
                    showDemoNote(context, 'Password reset is not in the demo.'),
                child: const Text('Forgot password?'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NavidColors.forest,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(56),
              textStyle: jakarta(16, FontWeight.w700),
            ),
            onPressed: _canContinue && !_busy ? _continue : null,
            child: _busy
                ? const _Spinner(label: 'Checking…')
                : const Text('Continue'),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: NavidColors.forest,
              backgroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              side: const BorderSide(color: NavidColors.lineStrong),
              textStyle: jakarta(14, FontWeight.w700),
            ),
            onPressed: () =>
                showDemoNote(context, 'Hospital SSO is not in the demo.'),
            child: const Text('Sign in with hospital SSO'),
          ),
          if (demo) ...[
            const SizedBox(height: 10),
            Text(
              'Demo: any folio number and a password of 6+ characters work.',
              textAlign: TextAlign.center,
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: NavidColors.mint,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Symbols.verified_user_rounded,
                    size: 20,
                    color: NavidColors.green,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'New to Navid? We verify your medical licence (MDCN) '
                        'before your first consult.',
                        style: jakarta(
                          12,
                          FontWeight.w600,
                          color: NavidColors.green,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      _InlineLink(
                        'Apply to join',
                        color: NavidColors.green,
                        onTap: () => context.push('/d/signup'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            children: [
              _InlineLink(
                'Check a prescription code',
                semanticsLabel: 'Pharmacist? Check a prescription code',
                onTap: () => context.push('/pharmacy/check'),
              ),
              _InlineLink(
                'Admin console',
                semanticsLabel: 'Navid staff? Admin console',
                onTap: () => context.push('/admin'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _codeForm(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldLabel(
          '6-digit code',
          child: TextField(
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) =>
                _code.text.length == 6 && !_busy ? _verify() : null,
            style: display(
              26,
              FontWeight.w700,
              color: NavidColors.forest,
            ).copyWith(letterSpacing: 8),
            textAlign: TextAlign.center,
            decoration: _field(error: _codeError).copyWith(counterText: ''),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: NavidColors.forest,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(56),
            textStyle: jakarta(16, FontWeight.w700),
          ),
          onPressed: _code.text.length == 6 && !_busy ? _verify : null,
          child: _busy
              ? const _Spinner(label: 'Signing in…')
              : const Text('Verify and sign in'),
        ),
        if (AppScope.of(context).isDemo) ...[
          const SizedBox(height: 10),
          Text(
            'Demo: any 6 digits work. 000000 shows the wrong-code message.',
            textAlign: TextAlign.center,
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
        const SizedBox(height: 12),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: NavidColors.green,
            textStyle: jakarta(13, FontWeight.w700),
          ),
          onPressed: () =>
              showDemoNote(context, 'Backup codes are not in the demo.'),
          child: const Text('Lost your phone? Use a backup code'),
        ),
      ],
    );
  }
}

final _fieldText = jakarta(15, FontWeight.w500, color: NavidColors.ink);

InputDecoration _field({String? hint, String? error, Widget? suffix}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    hintText: hint,
    errorText: error,
    errorMaxLines: 3,
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    suffixIcon: suffix == null
        ? null
        : Padding(padding: const EdgeInsets.only(right: 6), child: suffix),
    border: b(NavidColors.faint),
    enabledBorder: b(NavidColors.faint),
    focusedBorder: b(NavidColors.forest, 2),
    errorBorder: b(NavidColors.danger),
    focusedErrorBorder: b(NavidColors.danger, 2),
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label, {required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: jakarta(13, FontWeight.w700, color: NavidColors.forest),
      ),
      const SizedBox(height: 8),
      child,
    ],
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      color: on ? NavidColors.forest : Colors.white,
      borderRadius: BorderRadius.circular(7),
      border: on ? null : Border.all(color: NavidColors.faint, width: 1.5),
    ),
    child: on
        ? const Icon(Symbols.check_rounded, size: 16, color: Colors.white)
        : null,
  );
}

class _InlineLink extends StatelessWidget {
  const _InlineLink(
    this.text, {
    required this.onTap,
    this.color = NavidColors.forest,
    this.semanticsLabel,
  });
  final String text;
  final VoidCallback onTap;
  final Color color;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semanticsLabel,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          widthFactor: 1,
          alignment: Alignment.centerLeft,
          child: Text(
            text,
            style: jakarta(
              13,
              FontWeight.w800,
              color: color,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.eyebrow,
    required this.title,
    required this.body,
    this.onBack,
  });
  final String eyebrow;
  final String title;
  final String body;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: NavidColors.heroGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    if (onBack != null) ...[
                      IconButton(
                        tooltip: 'Back',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: onBack,
                        icon: const Icon(
                          Symbols.arrow_back_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    const NavidMark(size: 32),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Navid for doctors',
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(
                          18,
                          FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text(
                eyebrow,
                style: jakarta(
                  13,
                  FontWeight.w700,
                  color: NavidColors.limeSoft,
                ),
              ),
              const SizedBox(height: 4),
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: display(
                    26,
                    FontWeight.w700,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                style: jakarta(
                  14,
                  FontWeight.w500,
                  color: NavidColors.mintStrong,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 12),
        Text(label),
      ],
    );
  }
}
