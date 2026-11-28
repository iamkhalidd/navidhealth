import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:navid_api/navid_api.dart';

import '../../app/state.dart';
import '../../app/tokens.dart';
import '../../widgets/common.dart';

/// Nigerian mobile numbers: 10 digits after +234, starting 7, 8 or 9.
/// Accepts "0803...", "803...", "234803..." and "+234 803 ...".
String? normalizeNigerianMobile(String raw) {
  var d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('234')) d = d.substring(3);
  if (d.startsWith('0')) d = d.substring(1);
  if (d.length != 10 || !'789'.contains(d[0])) return null;
  return d;
}

String formatNigerianMobile(String tenDigits) =>
    '+234 ${tenDigits.substring(0, 3)} ${tenDigits.substring(3, 6)} ${tenDigits.substring(6)}';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  static const _demoResendSeconds = 24;

  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _codeFocus = FocusNode();

  bool _codeStep = false;
  String? _phoneError;
  String? _codeError;
  String _sentTo = '';
  String _sentE164 = '';
  int _secondsLeft = 0;
  Timer? _timer;

  /// A call to the API is running; buttons wait.
  bool _busy = false;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _timer?.cancel();
    setState(() => _secondsLeft = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_secondsLeft <= 1) t.cancel();
      if (mounted) setState(() => _secondsLeft--);
    });
  }

  /// Asks the API to text a code. Returns seconds until a resend, or null
  /// when it failed (the message is then on screen).
  Future<int?> _requestCode(String e164, {required bool onCodeStep}) async {
    final state = AppScope.read(context);
    if (state.isDemo) return _demoResendSeconds;
    setState(() => _busy = true);
    try {
      return await state.sendCode(e164);
    } on ApiException catch (e) {
      if (!mounted) return null;
      if (onCodeStep) {
        setState(() => _codeError = e.message);
      } else {
        setState(() => _phoneError = e.message);
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    if (_busy) return;
    final digits = normalizeNigerianMobile(_phone.text);
    if (digits == null) {
      setState(
        () => _phoneError = 'Enter a Nigerian mobile number, like 803 555 0142',
      );
      return;
    }
    setState(() => _phoneError = null);
    final e164 = '+234$digits';
    final wait = await _requestCode(e164, onCodeStep: false);
    if (wait == null || !mounted) return;
    setState(() {
      _sentTo = formatNigerianMobile(digits);
      _sentE164 = e164;
      _codeStep = true;
      _code.clear();
      _codeError = null;
    });
    _startCountdown(wait);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _codeFocus.requestFocus(),
    );
  }

  Future<void> _verify() async {
    if (_busy) return;
    if (_code.text.length != 6) {
      setState(() => _codeError = 'Enter all 6 digits');
      return;
    }
    final state = AppScope.read(context);
    if (state.isDemo) {
      // Demo: any 6 digits work except 000000, which shows the wrong-code state.
      if (_code.text == '000000') {
        setState(
          () => _codeError =
              "That code didn't match. Check the SMS and try again.",
        );
        return;
      }
      state.signIn(_sentTo);
      context.go('/home');
      return;
    }
    setState(() => _busy = true);
    try {
      await state.verifyCode(_sentE164, _code.text);
      if (mounted) context.go('/home');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _codeError = e.message;
        _code.clear();
      });
      _codeFocus.requestFocus();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final wait = await _requestCode(_sentE164, onCodeStep: true);
    if (wait == null || !mounted) return;
    _startCountdown(wait);
    if (AppScope.read(context).isDemo) {
      showDemoNote(context, 'New code sent to $_sentTo');
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('New code sent to $_sentTo')));
    }
  }

  Widget _buttonLabel(String label) => _busy
      ? const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: Colors.white,
          ),
        )
      : Text(label);

  @override
  Widget build(BuildContext context) {
    final demo = AppScope.of(context).isDemo;
    final mm = _secondsLeft ~/ 60;
    final ss = (_secondsLeft % 60).toString().padLeft(2, '0');
    return PopScope(
      canPop: !_codeStep,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _codeStep = false);
      },
      child: Scaffold(
        backgroundColor: NavidColors.bg,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              SquareIconButton(
                                tooltip: 'Back',
                                icon: Symbols.arrow_back_rounded,
                                onPressed: () => _codeStep
                                    ? setState(() => _codeStep = false)
                                    : context.go('/welcome'),
                              ),
                              const Spacer(),
                              Text(
                                'Step ${_codeStep ? 2 : 1} of 2',
                                style: jakarta(
                                  12,
                                  FontWeight.w700,
                                  color: NavidColors.muted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Text(
                            _codeStep
                                ? 'Enter your code'
                                : 'Sign in or create an account',
                            style: display(
                              28,
                              FontWeight.w800,
                              color: NavidColors.forest,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (_codeStep)
                            Text.rich(
                              TextSpan(
                                children: [
                                  const TextSpan(text: 'Sent to '),
                                  TextSpan(
                                    text: _sentTo,
                                    style: jakarta(
                                      15,
                                      FontWeight.w700,
                                      color: NavidColors.forest,
                                    ),
                                  ),
                                  const TextSpan(text: '.'),
                                ],
                              ),
                              style: _sub,
                            )
                          else
                            Text(
                              'Use your phone number. No password needed.',
                              style: _sub,
                            ),
                          const SizedBox(height: 24),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: _codeStep
                                ? _buildCodeStep(mm, ss)
                                : _buildPhoneStep(),
                          ),
                          const Spacer(),
                          const SizedBox(height: 24),
                          if (_codeStep) ...[
                            FilledButton(
                              style: _primary,
                              onPressed: _code.text.length == 6 && !_busy
                                  ? _verify
                                  : null,
                              child: _buttonLabel('Verify & continue'),
                            ),
                            if (demo) ...[
                              const SizedBox(height: 12),
                              Text(
                                'Demo: any 6 digits work. 000000 shows the '
                                'wrong-code message.',
                                textAlign: TextAlign.center,
                                style: _small,
                              ),
                            ],
                          ] else ...[
                            FilledButton(
                              style: _primary,
                              onPressed: _busy ? null : _sendCode,
                              child: _buttonLabel('Send code'),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                const Expanded(
                                  child: Divider(color: NavidColors.lineStrong),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    'or',
                                    style: jakarta(
                                      12,
                                      FontWeight.w600,
                                      color: NavidColors.muted,
                                    ),
                                  ),
                                ),
                                const Expanded(
                                  child: Divider(color: NavidColors.lineStrong),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _SocialButton(
                                    label: 'Google',
                                    semantics: 'Continue with Google',
                                    onTap: () => showDemoNote(
                                      context,
                                      'Google sign-in is not connected in the '
                                      'demo.',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _SocialButton(
                                    label: 'Apple',
                                    semantics: 'Continue with Apple',
                                    onTap: () => showDemoNote(
                                      context,
                                      'Apple sign-in is not connected in the '
                                      'demo.',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            'By continuing you agree to the Terms and Privacy '
                            'policy.',
                            textAlign: TextAlign.center,
                            style: _small,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static final _sub = jakarta(
    15,
    FontWeight.w500,
    color: NavidColors.muted,
    height: 1.5,
  );
  static final _small = jakarta(
    12,
    FontWeight.w500,
    color: NavidColors.muted,
    height: 1.5,
  );
  static final _primary = FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(56),
    backgroundColor: NavidColors.forest,
    foregroundColor: Colors.white,
    shape: const StadiumBorder(),
    textStyle: jakarta(16, FontWeight.w700),
  );

  Widget _buildPhoneStep() {
    return Column(
      key: const ValueKey('phone'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Phone number',
          style: jakarta(13, FontWeight.w700, color: NavidColors.forest),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: NavidColors.lineStrong),
              ),
              alignment: Alignment.center,
              child: Text(
                '\u{1F1F3}\u{1F1EC} +234',
                style: jakarta(15, FontWeight.w700, color: NavidColors.ink),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumberNational],
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d +]')),
                  LengthLimitingTextInputFormatter(16),
                ],
                onChanged: (_) {
                  if (_phoneError != null) setState(() => _phoneError = null);
                },
                onSubmitted: (_) => _sendCode(),
                style: jakarta(17, FontWeight.w600, color: NavidColors.ink),
                decoration: InputDecoration(
                  hintText: '803 555 0142',
                  errorText: _phoneError,
                  errorMaxLines: 2,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 17,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: NavidColors.lineStrong),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(
                      color: NavidColors.forest,
                      width: 2,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          "We'll text you a 6-digit code. Standard SMS rates may apply.",
          style: _small,
        ),
      ],
    );
  }

  Widget _buildCodeStep(int mm, String ss) {
    final style = jakarta(13, FontWeight.w500, color: NavidColors.muted);
    return Column(
      key: const ValueKey('code'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OtpBoxes(
          controller: _code,
          focusNode: _codeFocus,
          hasError: _codeError != null,
          onChanged: (v) {
            if (_codeError != null) setState(() => _codeError = null);
            setState(() {});
            if (v.length == 6) _verify();
          },
        ),
        if (_codeError != null) ...[
          const SizedBox(height: 10),
          Text(
            _codeError!,
            style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
          ),
        ],
        const SizedBox(height: 8),
        SizedBox(
          height: 44,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _secondsLeft > 0
                      ? "Didn't get it? Resend in $mm:$ss"
                      : "Didn't get it?",
                  style: style,
                ),
              ),
              if (_secondsLeft <= 0)
                TextButton(
                  onPressed: _busy ? null : _resend,
                  child: const Text('Resend code'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.label,
    required this.semantics,
    required this.onTap,
  });

  final String label;
  final String semantics;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semantics,
    excludeSemantics: true,
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: Colors.white,
        foregroundColor: NavidColors.ink,
        side: const BorderSide(color: NavidColors.lineStrong),
        shape: const StadiumBorder(),
        textStyle: jakarta(14, FontWeight.w700),
      ),
      onPressed: onTap,
      child: Text(label),
    ),
  );
}

/// Six boxes drawn over one hidden text field, so paste and SMS autofill work.
class _OtpBoxes extends StatelessWidget {
  const _OtpBoxes({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.hasError,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final value = controller.text;
    return Semantics(
      label: '6-digit code',
      child: Stack(
        children: [
          ListenableBuilder(
            listenable: focusNode,
            builder: (context, _) => Row(
              children: [
                for (var i = 0; i < 6; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 56,
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            width: _isActive(i) || hasError ? 2 : 1,
                            color: hasError
                                ? NavidColors.danger
                                : _isActive(i)
                                ? NavidColors.forest
                                : NavidColors.lineStrong,
                          ),
                        ),
                        child: Text(
                          i < value.length ? value[i] : '',
                          style: display(
                            22,
                            FontWeight.w800,
                            color: NavidColors.forest,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                showCursor: false,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: onChanged,
                decoration: const InputDecoration(
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _isActive(int i) {
    final len = controller.text.length;
    return focusNode.hasFocus && (i == len || (len == 6 && i == 5));
  }
}
