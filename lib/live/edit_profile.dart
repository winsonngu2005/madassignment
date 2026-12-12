part of 'resident.dart';

class _EditProfile extends StatefulWidget {
  final ResidentApi api;
  final Data user;
  const _EditProfile(this.api, this.user);
  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  late String name = widget.user['name'], phone = widget.user['phone'] ?? '';
  late bool enabled = widget.user['alerts'];
  String current = '', password = '', error = '';
  bool saving = false, changingPassword = false;
  Future<void> save() async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    if (name.trim().isEmpty) {
      setState(() => error = 'Enter your full name.');
      return;
    }
    if (changingPassword &&
        (current.isNotEmpty || password.isNotEmpty) &&
        (current.isEmpty || password.length < 8)) {
      setState(
        () => error = 'Enter your current password and a new password of at least 8 characters.',
      );
      return;
    }
    setState(() {
      saving = true;
      error = '';
    });
    try {
      final result = await foreground<dynamic>(
        context,
        widget.api.call(
          '/me',
          method: 'PATCH',
          data: {
            'name': name.trim(),
            'phone': phone.trim(),
            'alerts': enabled,
            if (changingPassword && password.isNotEmpty) ...{
              'current': current,
              'password': password,
            },
          },
        ),
      );
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => working(
    saving ? 'Saving profile…' : null,
    Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SafeArea(
        child: Arrival(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              panel([
                const Text('Personal details', style: titleStyle),
                const SizedBox(height: 20),
                field(
                  'Full name',
                  (v) => name = v,
                  initial: name,
                  limit: 100,
                  icon: Icons.person_outline,
                ),
                field(
                  'Phone',
                  (v) => phone = v,
                  initial: phone,
                  limit: 25,
                  icon: Icons.phone_outlined,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Receive inbox updates', style: actionText),
                  value: enabled,
                  onChanged: (v) => setState(() => enabled = v),
                ),
              ]),
              Card(
                child: ExpansionTile(
                  leading: const Icon(Icons.lock_outline, color: blue),
                  shape: const Border(),
                  onExpansionChanged: (expanded) {
                    changingPassword = expanded;
                    if (!expanded) {
                      current = password = '';
                    }
                  },
                  title: const Text('Change password', style: actionText),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  children: [
                    field('Current password', (v) => current = v, secret: true),
                    field('New password', (v) => password = v, secret: true),
                  ],
                ),
              ),
              if (error.isNotEmpty) problem(error),
              FilledButton(
                style: largeAction,
                onPressed: saving ? null : save,
                child: const Text('Save profile'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
