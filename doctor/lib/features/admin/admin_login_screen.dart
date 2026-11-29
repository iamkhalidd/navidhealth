import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../app/state.dart';

enum _Step { password, code, setup }

/// Admin console sign-in: email and password, then a 6-digit code (SMS until
/// an authenticator is set up), then authenticator setup on first sign-in.
class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _showPassword = false;
  bool _busy = false;
  String? _error;
  _Step _step = _Step.password;
  n.Challenge? _challenge;
  n.TotpSetup? _setup;

  @override
  void initState() {
    super.initState();
    for (final c in [_email, _password, _code]) {
      c.addListener(() => setState(() {}));
    }
    final s = AppScope.read(context);
    if (s.signedIn && s.needsTotp) {
      _step = _Step.setup;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadSetup());
    }
  }

  @override
  void dispose() {
    for (final c in [_email, _password, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _emailOk =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());
  bool get _canSignIn => _emailOk && _password.text.isNotEmpty && !_busy;
  bool get _codeOk => _code.text.length == 6 && !_busy;

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() => _run(() async {
    final s = AppScope.read(context);
    if (s.isDemo) {
      setState(() => _step = _Step.code);
      return;
    }
    final c = await s.startLogin(_email.text, _password.text);
    setState(() {
      _challenge = c;
      _step = _Step.code;
      _code.clear();
    });
  });

  Future<void> _verify() => _run(() async {
    final s = AppScope.read(context);
    final router = GoRouter.of(context);
    if (s.isDemo) {
      s.signIn();
      router.go('/admin');
      return;
    }
    await s.finishLogin(_challenge!.id, _code.text);
    _code.clear();
    if (s.needsTotp) {
      setState(() => _step = _Step.setup);
      await _loadSetup();
    } else {
      router.go('/admin');
    }
  });

  Future<void> _loadSetup() => _run(() async {
    final t = await AppScope.read(context).startTotp();
    if (mounted) setState(() => _setup = t);
  });

  Future<void> _confirm() => _run(() async {
    final s = AppScope.read(context);
    final router = GoRouter.of(context);
    await s.confirmTotp(_code.text);
    router.go('/admin');
  });

  void _back() => setState(() {
    if (_step == _Step.setup) AppScope.read(context).signOut();
    _step = _Step.password;
    _code.clear();
    _error = null;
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
              const Expanded(flex: 52, child: _Hero(wide: true)),
              Expanded(flex: 48, child: SafeArea(left: false, child: form)),
            ],
          );
        }
        return ListView(
          padding: EdgeInsets.zero,
          children: [const _Hero(wide: false), form],
        );
      },
    ),
  );

  Widget _form(BuildContext context) {
    final sms = _challenge?.method == 'sms';
    final hint = _challenge?.phoneHint;
    final (title, sub) = switch (_step) {
      _Step.password => (
        'Admin sign in',
        'Navid staff only. Use your Navid work email.',
      ),
      _Step.code => (
        'Enter your code',
        sms
            ? 'We sent a 6-digit code by SMS${hint == null ? '' : ' to $hint'}.'
            : 'Open your authenticator app and type the 6-digit code for Navid.',
      ),
      _Step.setup => (
        'Set up your authenticator',
        'Admin accounts need an authenticator app. You only do this once.',
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (_step != _Step.password) ...[
              IconButton(
                tooltip: 'Back',
                onPressed: _busy ? null : _back,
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
        ...switch (_step) {
          _Step.password => _passwordFields(),
          _Step.code => _codeFields('Verify', _verify),
          _Step.setup => _setupFields(),
        },
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(
            _error!,
            style: jakarta(14, FontWeight.w600, color: NavidColors.danger),
          ),
        ],
      ],
    );
  }

  List<Widget> _passwordFields() => [
    AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Work email'),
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
    const SizedBox(height: 18),
    FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      onPressed: _canSignIn ? _signIn : null,
      child: Text(_busy ? 'Checking…' : 'Continue'),
    ),
  ];

  List<Widget> _codeFields(String action, VoidCallback onGo) => [
    TextField(
      controller: _code,
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 6,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onSubmitted: (_) => _codeOk ? onGo() : null,
      textAlign: TextAlign.center,
      style: jakarta(24, FontWeight.w600, color: NavidColors.forest),
      decoration: const InputDecoration(
        labelText: '6-digit code',
        counterText: '',
      ),
    ),
    const SizedBox(height: 16),
    FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      onPressed: _codeOk ? onGo : null,
      child: Text(_busy ? 'Checking…' : action),
    ),
  ];

  List<Widget> _setupFields() {
    final t = _setup;
    if (t == null) {
      return [
        if (_busy) const Center(child: CircularProgressIndicator()),
        if (!_busy)
          OutlinedButton(onPressed: _loadSetup, child: const Text('Try again')),
      ];
    }
    final key = t.secret.replaceAllMapped(
      RegExp(r'.{4}'),
      (m) => '${m.group(0)} ',
    );
    return [
      Text(
        '1. In Google Authenticator, Microsoft Authenticator or 1Password, '
        'add an account and choose “Enter a setup key”.\n'
        '2. Name it Navid admin and paste this key (time based):',
        style: jakarta(14, FontWeight.w500, height: 1.5),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: NavidColors.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: SelectableText(
                key.trim(),
                style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
              ),
            ),
            IconButton(
              tooltip: 'Copy key',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: t.secret));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Key copied')));
              },
              icon: const Icon(Symbols.content_copy_rounded),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      Text(
        '3. Type the 6-digit code the app shows:',
        style: jakarta(14, FontWeight.w500),
      ),
      const SizedBox(height: 10),
      ..._codeFields('Turn on and continue', _confirm),
    ];
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) => Container(
    color: NavidColors.forest,
    padding: EdgeInsets.all(wide ? 56 : 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: wide
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.start,
      children: [
        Row(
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
            Text(
              'Navid admin',
              style: jakarta(22, FontWeight.w600, color: Colors.white),
            ),
          ],
        ),
        if (!wide) const SizedBox(height: 20),
        Text(
          'Doctor approvals, support and the numbers that matter.',
          style: jakarta(
            wide ? 40 : 24,
            FontWeight.w600,
            color: Colors.white,
            height: 1.15,
          ),
        ),
        if (wide)
          Text(
            'Every action here is logged.',
            style: jakarta(15, FontWeight.w500, color: const Color(0xFFE0F5BE)),
          ),
      ],
    ),
  );
}
