import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';

/// Where a new admin lands from their invite link: they choose a password,
/// then sign in as usual (SMS code, then authenticator setup).
class AdminInviteScreen extends StatefulWidget {
  const AdminInviteScreen({super.key, required this.token});
  final String token;

  @override
  State<AdminInviteScreen> createState() => _AdminInviteScreenState();
}

class _AdminInviteScreenState extends State<AdminInviteScreen> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  n.AdminInviteInfo? _info;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  bool _done = false;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_password, _again]) {
      c.addListener(() => setState(() {}));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  n.NavidApi? get _api => AppScope.read(context).api;

  Future<void> _check() async {
    final api = _api;
    if (api == null || widget.token.isEmpty) {
      setState(() {
        _loading = false;
        _error =
            'This invite link isn’t complete. Open it again from the '
            'message you were sent.';
      });
      return;
    }
    try {
      final info = await api.checkAdminInvite(widget.token);
      if (mounted) setState(() => _info = info);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  String? get _problem {
    final p = _password.text;
    if (p.isEmpty) return null;
    if (p.length < 10) return 'Use at least 10 characters.';
    if (_again.text.isNotEmpty && _again.text != p) {
      return 'The two passwords don’t match.';
    }
    return null;
  }

  bool get _ok =>
      !_busy && _password.text.length >= 10 && _again.text == _password.text;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api!.acceptAdminInvite(widget.token, _password.text);
      if (mounted) setState(() => _done = true);
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: NavidColors.surfaceAlt,
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _body(context),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _title(String title, String sub) => [
    Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: NavidColors.lime,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Symbols.health_and_safety_rounded,
            size: 22,
            color: NavidColors.forest,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'Navid admin',
          style: jakarta(16, FontWeight.w600, color: NavidColors.forest),
        ),
      ],
    ),
    const SizedBox(height: 20),
    Semantics(
      header: true,
      child: Text(
        title,
        style: jakarta(24, FontWeight.w600, color: NavidColors.forest),
      ),
    ),
    const SizedBox(height: 6),
    Text(sub, style: jakarta(14, FontWeight.w500, color: NavidColors.muted)),
    const SizedBox(height: 20),
  ];

  List<Widget> _body(BuildContext context) {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    final info = _info;
    if (info == null) {
      return [
        ..._title('This link doesn’t work', _error ?? ''),
        OutlinedButton(
          onPressed: () => context.go('/admin/login'),
          child: const Text('Go to sign in'),
        ),
      ];
    }
    if (_done) {
      return [
        ..._title(
          'You’re all set',
          'Sign in with ${info.email} and your new password. We’ll text a '
              'code to your phone, then help you set up an authenticator app.',
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => context.go('/admin/login'),
          child: const Text('Sign in'),
        ),
      ];
    }
    final problem = _problem ?? _error;
    return [
      ..._title(
        'Welcome, ${info.name.split(' ').first}',
        'You’ve been invited to Navid admin as ${info.roleName}. Choose a '
            'password for ${info.email}.',
      ),
      TextField(
        controller: _password,
        obscureText: !_show,
        autofillHints: const [AutofillHints.newPassword],
        decoration: InputDecoration(
          labelText: 'New password',
          helperText: 'At least 10 characters',
          suffixIcon: IconButton(
            tooltip: _show ? 'Hide password' : 'Show password',
            onPressed: () => setState(() => _show = !_show),
            icon: Icon(
              _show
                  ? Symbols.visibility_off_rounded
                  : Symbols.visibility_rounded,
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _again,
        obscureText: !_show,
        autofillHints: const [AutofillHints.newPassword],
        onSubmitted: (_) => _ok ? _accept() : null,
        decoration: const InputDecoration(labelText: 'Type it again'),
      ),
      if (problem != null) ...[
        const SizedBox(height: 12),
        Text(
          problem,
          style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
        ),
      ],
      const SizedBox(height: 18),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: _ok ? _accept : null,
        child: Text(_busy ? 'Saving…' : 'Set password'),
      ),
    ];
  }
}
