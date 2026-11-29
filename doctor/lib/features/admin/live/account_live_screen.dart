import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'live_common.dart';

/// Live admin: my own details, password and signed-in devices.
class AccountLiveScreen extends StatefulWidget {
  const AccountLiveScreen({super.key});

  @override
  State<AccountLiveScreen> createState() => _AccountLiveScreenState();
}

class _AccountLiveScreenState extends State<AccountLiveScreen> {
  n.AdminMe? _me;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final me = await AppScope.read(context).api!.adminMe();
      if (mounted) {
        setState(() {
          _me = me;
          _error = null;
        });
      }
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _signOut({String? only}) async {
    final api = AppScope.read(context).api!;
    var count = 0;
    final ok = await liveTry(context, () async {
      count = await api.signOutOtherDevices(sessionId: only);
    });
    if (!ok || !mounted) return;
    liveSnack(
      context,
      only != null
          ? 'That device is signed out.'
          : count == 0
          ? 'No other devices were signed in.'
          : 'Signed out $count other ${count == 1 ? 'device' : 'devices'}.',
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    return LivePage(
      page: AdminPage.account,
      title: 'My account',
      subtitle: 'Your details, password and where you’re signed in.',
      children: me == null
          ? [LiveStatus(loading: _error == null, error: _error, onRetry: _load)]
          : [
              _DetailsCard(me: me),
              const SizedBox(height: 16),
              _PasswordCard(onChanged: _load),
              const SizedBox(height: 16),
              _DevicesCard(
                me: me,
                onSignOut: (id) => _signOut(only: id),
                onSignOutOthers: _signOut,
              ),
            ],
    );
  }
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.me});
  final n.AdminMe me;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: jakarta(13, FontWeight.w500, color: NavidColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
            ),
          ),
        ],
      ),
    );
    return LiveCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your details',
            style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
          ),
          row('Name', me.name),
          row('Email', me.email),
          row('Phone', me.phone),
          row('Role', me.roleName),
          const SizedBox(height: 12),
          Text(
            'To change these or reset your authenticator, ask a super admin '
            '(Staff page).',
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ),
    );
  }
}

class _PasswordCard extends StatefulWidget {
  const _PasswordCard({required this.onChanged});
  final VoidCallback onChanged;

  @override
  State<_PasswordCard> createState() => _PasswordCardState();
}

class _PasswordCardState extends State<_PasswordCard> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_current, _next, _again]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  String? get _problem {
    if (_next.text.isEmpty) return null;
    if (_next.text.length < 10) return 'Use at least 10 characters.';
    if (_again.text.isNotEmpty && _again.text != _next.text) {
      return 'The two new passwords don’t match.';
    }
    return null;
  }

  bool get _ok =>
      !_busy &&
      _current.text.isNotEmpty &&
      _next.text.length >= 10 &&
      _again.text == _next.text;

  Future<void> _save() async {
    setState(() => _busy = true);
    final api = AppScope.read(context).api!;
    final ok = await liveTry(
      context,
      () => api.changeAdminPassword(_current.text, _next.text),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    for (final c in [_current, _next, _again]) {
      c.clear();
    }
    liveSnack(context, 'Password changed. Other devices were signed out.');
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return LiveCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Change password',
            style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
          ),
          const SizedBox(height: 4),
          Text(
            'This signs you out on every other device.',
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _current,
            obscureText: !_show,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Current password',
              suffixIcon: IconButton(
                tooltip: _show ? 'Hide passwords' : 'Show passwords',
                onPressed: () => setState(() => _show = !_show),
                icon: Icon(
                  _show
                      ? Symbols.visibility_off_rounded
                      : Symbols.visibility_rounded,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _next,
            obscureText: !_show,
            autofillHints: const [AutofillHints.newPassword],
            decoration: const InputDecoration(
              labelText: 'New password',
              helperText: 'At least 10 characters',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _again,
            obscureText: !_show,
            autofillHints: const [AutofillHints.newPassword],
            onSubmitted: (_) => _ok ? _save() : null,
            decoration: const InputDecoration(labelText: 'New password again'),
          ),
          if (problem != null) ...[
            const SizedBox(height: 10),
            Text(
              problem,
              style: jakarta(13, FontWeight.w600, color: NavidColors.danger),
            ),
          ],
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _ok ? _save : null,
              child: Text(_busy ? 'Saving…' : 'Change password'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DevicesCard extends StatelessWidget {
  const _DevicesCard({
    required this.me,
    required this.onSignOut,
    required this.onSignOutOthers,
  });

  final n.AdminMe me;
  final ValueChanged<String> onSignOut;
  final VoidCallback onSignOutOthers;

  @override
  Widget build(BuildContext context) {
    final others = me.sessions.where((d) => !d.current).length;
    return LiveCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Where you’re signed in',
            style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
          ),
          for (final d in me.sessions) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  d.platform == 'web'
                      ? Symbols.computer_rounded
                      : Symbols.smartphone_rounded,
                  size: 20,
                  color: NavidColors.forest,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.device.isEmpty ? 'Unknown device' : d.device,
                        style: jakarta(
                          13,
                          FontWeight.w600,
                          color: NavidColors.ink,
                        ),
                      ),
                      Text(
                        d.current
                            ? 'This device'
                            : 'Last used ${liveWhen(d.lastUsedAt)}',
                        style: jakarta(
                          12,
                          FontWeight.w500,
                          color: d.current
                              ? NavidColors.greenDark
                              : NavidColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!d.current)
                  TextButton(
                    onPressed: () => onSignOut(d.id),
                    child: const Text('Sign out'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: others == 0 ? null : onSignOutOthers,
              icon: const Icon(Symbols.logout_rounded, size: 18),
              label: const Text('Sign out all other devices'),
            ),
          ),
        ],
      ),
    );
  }
}
