import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' as n;
import 'package:navid_ui/navid_ui.dart';

import '../../../app/state.dart';
import '../admin_shell.dart';
import 'live_common.dart';

/// Live admin: who can use the admin site, and with which role.
class StaffLiveScreen extends StatefulWidget {
  const StaffLiveScreen({super.key});

  @override
  State<StaffLiveScreen> createState() => _StaffLiveScreenState();
}

class _StaffLiveScreenState extends State<StaffLiveScreen> {
  n.AdminStaffList? _list;
  String? _error;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  n.NavidApi get _api => AppScope.read(context).api!;

  Future<void> _load() async {
    try {
      final list = await _api.adminStaff();
      if (mounted) {
        setState(() {
          _list = list;
          _error = null;
        });
      }
    } on n.ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _showLink(n.AdminInvite inv) => showDialog<void>(
    context: context,
    builder: (_) => _LinkDialog(invite: inv),
  );

  Future<void> _invited(n.AdminInvite inv) async {
    setState(() => _adding = false);
    await _load();
    if (mounted) await _showLink(inv);
  }

  Future<void> _resend(n.AdminStaff s) async {
    n.AdminInvite? inv;
    final ok = await liveTry(context, () async {
      inv = await _api.resendAdminInvite(s.id);
    });
    if (!ok || !mounted) return;
    await _load();
    if (mounted) await _showLink(inv!);
  }

  Future<void> _role(n.AdminStaff s) async {
    final roles = _list?.roles ?? const <n.AdminRole>[];
    final pick = await showDialog<String>(
      context: context,
      builder: (_) => _RoleDialog(roles: roles, current: s.role, name: s.name),
    );
    if (pick == null || pick == s.role || !mounted) return;
    final ok = await liveTry(context, () => _api.setAdminRole(s.id, pick));
    if (!ok || !mounted) return;
    liveSnack(context, '${s.name} is now ${_roleName(pick)}.');
    _load();
  }

  Future<void> _disable(n.AdminStaff s) async {
    if (s.invited) {
      final sure = await _confirm(
        'Cancel invite?',
        'The link sent to ${s.email} will stop working.',
        'Cancel invite',
      );
      if (!sure || !mounted) return;
      final ok = await liveTry(context, () => _api.disableAdmin(s.id));
      if (!ok || !mounted) return;
      liveSnack(context, 'Invite cancelled.');
      _load();
      return;
    }
    final reason = await askReason(
      context,
      title: 'Remove ${s.name}’s access?',
      label: 'Why? (kept in the audit log)',
      action: 'Remove access',
    );
    if (reason == null || !mounted) return;
    final ok = await liveTry(
      context,
      () => _api.disableAdmin(s.id, reason: reason),
    );
    if (!ok || !mounted) return;
    liveSnack(context, '${s.name} can no longer sign in.');
    _load();
  }

  Future<void> _enable(n.AdminStaff s) async {
    final ok = await liveTry(context, () => _api.enableAdmin(s.id));
    if (!ok || !mounted) return;
    liveSnack(context, '${s.name} can sign in again.');
    _load();
  }

  Future<void> _resetAuth(n.AdminStaff s) async {
    final sure = await _confirm(
      'Reset ${s.name}’s authenticator?',
      'They’ll be signed out everywhere. Next time they sign in, we’ll text '
          'a code to their phone and they’ll set up a new authenticator.',
      'Reset',
    );
    if (!sure || !mounted) return;
    final ok = await liveTry(context, () => _api.resetAdminAuthenticator(s.id));
    if (!ok || !mounted) return;
    liveSnack(context, 'Authenticator reset for ${s.name}.');
    _load();
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  String _roleName(String id) {
    for (final r in _list?.roles ?? const <n.AdminRole>[]) {
      if (r.id == id) return r.name;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return LivePage(
      page: AdminPage.staff,
      title: 'Staff',
      subtitle:
          'Who can use the admin site. Each role only sees what it needs.',
      actions: [
        if (list != null && !_adding)
          FilledButton.icon(
            onPressed: () => setState(() => _adding = true),
            icon: const Icon(Symbols.person_add_rounded, size: 18),
            label: const Text('Invite'),
          ),
      ],
      children: [
        if (_adding && list != null) ...[
          _InviteForm(
            roles: list.roles,
            onCancel: () => setState(() => _adding = false),
            onInvited: _invited,
          ),
          const SizedBox(height: 16),
        ],
        if (list == null)
          LiveStatus(loading: _error == null, error: _error, onRetry: _load)
        else ...[
          for (final s in list.staff) ...[
            _StaffCard(
              s: s,
              onRole: () => _role(s),
              onResend: () => _resend(s),
              onDisable: () => _disable(s),
              onEnable: () => _enable(s),
              onResetAuth: () => _resetAuth(s),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          _RolesCard(roles: list.roles),
        ],
      ],
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({
    required this.s,
    required this.onRole,
    required this.onResend,
    required this.onDisable,
    required this.onEnable,
    required this.onResetAuth,
  });

  final n.AdminStaff s;
  final VoidCallback onRole;
  final VoidCallback onResend;
  final VoidCallback onDisable;
  final VoidCallback onEnable;
  final VoidCallback onResetAuth;

  (String, Color, Color) get _pill => switch (s.status) {
    'active' => ('Active', NavidColors.mint, NavidColors.greenDark),
    'invited' => ('Invited', const Color(0xFFFFF4DB), const Color(0xFF8A5A00)),
    'invite_expired' => (
      'Invite expired',
      const Color(0xFFFDECEC),
      NavidColors.danger,
    ),
    _ => ('Access removed', const Color(0xFFF0F0F0), NavidColors.muted),
  };

  String get _detail {
    if (s.status == 'invited' && s.inviteExpiresAt != null) {
      return 'Link works until ${liveWhen(s.inviteExpiresAt!)}';
    }
    if (s.status == 'invite_expired') return 'Send a new link to let them join';
    final parts = <String>[
      s.authenticator ? 'Authenticator on' : 'No authenticator yet',
      if (s.lastActiveAt != null) 'Last active ${liveWhen(s.lastActiveAt!)}',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = _pill;
    final actions = <Widget>[
      if (!s.you) ...[
        if (s.status != 'disabled')
          OutlinedButton(onPressed: onRole, child: const Text('Change role')),
        if (s.invited)
          OutlinedButton(onPressed: onResend, child: const Text('New link')),
        if (s.status == 'active' && s.authenticator)
          OutlinedButton(
            onPressed: onResetAuth,
            child: const Text('Reset authenticator'),
          ),
        if (s.status == 'disabled')
          FilledButton(
            onPressed: onEnable,
            child: const Text('Give access back'),
          )
        else
          TextButton(
            onPressed: onDisable,
            style: TextButton.styleFrom(foregroundColor: NavidColors.danger),
            child: Text(s.invited ? 'Cancel invite' : 'Remove access'),
          ),
      ],
    ];
    return LiveCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                s.name,
                style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
              ),
              if (s.you)
                const LivePill('You', NavidColors.lime, NavidColors.forest),
              LivePill(s.roleName, const Color(0xFFEFF3F0), NavidColors.forest),
              LivePill(label, bg, fg),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${s.email} · ${s.phone}',
            style: jakarta(13, FontWeight.w500, color: NavidColors.ink),
          ),
          const SizedBox(height: 2),
          Text(
            _detail,
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
          if (s.you) ...[
            const SizedBox(height: 8),
            Text(
              'Another super admin has to change your own role or access.',
              style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _RolesCard extends StatelessWidget {
  const _RolesCard({required this.roles});
  final List<n.AdminRole> roles;

  @override
  Widget build(BuildContext context) => LiveCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'What each role can do',
          style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
        ),
        for (final r in roles) ...[
          const SizedBox(height: 10),
          Text(
            r.name,
            style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
          ),
          Text(
            r.about,
            style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
          ),
        ],
      ],
    ),
  );
}

class _InviteForm extends StatefulWidget {
  const _InviteForm({
    required this.roles,
    required this.onCancel,
    required this.onInvited,
  });

  final List<n.AdminRole> roles;
  final VoidCallback onCancel;
  final ValueChanged<n.AdminInvite> onInvited;

  @override
  State<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends State<_InviteForm> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  String? _role;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _email, _phone]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool get _ok =>
      !_busy &&
      _role != null &&
      _name.text.trim().isNotEmpty &&
      _email.text.contains('@') &&
      _phone.text.trim().length >= 10;

  Future<void> _send() async {
    setState(() => _busy = true);
    n.AdminInvite? inv;
    final ok = await liveTry(context, () async {
      inv = await AppScope.read(context).api!.inviteAdmin(
        name: _name.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        role: _role!,
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) widget.onInvited(inv!);
  }

  @override
  Widget build(BuildContext context) => LiveCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Invite someone',
          style: jakarta(15, FontWeight.w600, color: NavidColors.forest),
        ),
        const SizedBox(height: 4),
        Text(
          'You’ll get a link to send them. It works for 3 days.',
          style: jakarta(12, FontWeight.w500, color: NavidColors.muted),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Full name'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Work email'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Phone',
            helperText: 'Sign-in codes are texted here',
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Role',
          style: jakarta(13, FontWeight.w600, color: NavidColors.ink),
        ),
        const SizedBox(height: 8),
        RadioGroup<String>(
          groupValue: _role,
          onChanged: (v) => setState(() => _role = v),
          child: Column(
            children: [
              for (final r in widget.roles)
                RadioListTile<String>(
                  value: r.id,
                  contentPadding: EdgeInsets.zero,
                  title: Text(r.name),
                  subtitle: Text(r.about),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: widget.onCancel, child: const Text('Cancel')),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _ok ? _send : null,
              child: Text(_busy ? 'Sending…' : 'Create invite'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _RoleDialog extends StatefulWidget {
  const _RoleDialog({
    required this.roles,
    required this.current,
    required this.name,
  });
  final List<n.AdminRole> roles;
  final String current;
  final String name;

  @override
  State<_RoleDialog> createState() => _RoleDialogState();
}

class _RoleDialogState extends State<_RoleDialog> {
  late String _role = widget.current;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Role for ${widget.name}'),
    content: SingleChildScrollView(
      child: RadioGroup<String>(
        groupValue: _role,
        onChanged: (v) => setState(() => _role = v ?? _role),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in widget.roles)
              RadioListTile<String>(
                value: r.id,
                contentPadding: EdgeInsets.zero,
                title: Text(r.name),
                subtitle: Text(r.about),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _role == widget.current
            ? null
            : () => Navigator.pop(context, _role),
        child: const Text('Save'),
      ),
    ],
  );
}

class _LinkDialog extends StatelessWidget {
  const _LinkDialog({required this.invite});
  final n.AdminInvite invite;

  String get _link {
    final base = Uri.base;
    final origin = base.scheme.startsWith('http')
        ? base.origin
        : 'https://admin.navid.kleelab.com';
    return '$origin/#/admin/invite?token=${invite.token}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Invite link for ${invite.staff.name}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Send this to ${invite.staff.email} yourself. It works once, until '
          '${liveWhen(invite.expiresAt)}. We won’t show it again.',
          style: jakarta(13, FontWeight.w500, color: NavidColors.ink),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: NavidColors.surfaceAlt,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(
            _link,
            style: jakarta(12, FontWeight.w500, color: NavidColors.forest),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
      FilledButton.icon(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: _link));
          if (context.mounted) liveSnack(context, 'Link copied.');
        },
        icon: const Icon(Symbols.content_copy_rounded, size: 18),
        label: const Text('Copy link'),
      ),
    ],
  );
}
