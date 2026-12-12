import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/widgets/approximate_location_map.dart';
import 'api.dart';
part 'presentation.dart';
part 'updates.dart';
part 'home.dart';
part 'edit_profile.dart';
part 'replies.dart';
part 'report.dart';
part 'detail.dart';

const blue = Color(0xff234be0),
    navy = Color(0xff0e1732),
    canvas = Color(0xfff2f5fb);
const brand = 'admin/public/images/myhanns-heart.png';
String localTime(String? value) {
  if (value == null) return '—';
  final d = DateTime.parse(value.contains('T') ? value : '${value}Z')
      .toUtc()
      .add(const Duration(hours: 8));
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return "${d.day} ${months[d.month - 1]} ${d.year}, ${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}";
}

Widget heading(String title) => Padding(
  padding: const EdgeInsets.only(top: 12, bottom: 12),
  child: Text(title, style: titleStyle),
);
Widget field(
  String label,
  ValueChanged<String> changed, {
  String? initial,
  bool secret = false,
  int lines = 1,
  Widget? suffix,
  IconData? icon,
  int? limit,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: TextFormField(
    initialValue: initial,
    keyboardType: label == 'Email'
        ? TextInputType.emailAddress
        : label == 'Phone'
        ? TextInputType.phone
        : null,
    autocorrect: !label.toLowerCase().contains('password') && label != 'Email',
    obscureText: secret,
    maxLines: lines,
    onChanged: changed,
    maxLength: limit,
    decoration: InputDecoration(
      labelText: label,
      suffixIcon: suffix,
      prefixIcon: icon == null ? null : Icon(icon),
    ),
  ),
);
Future<String?> ask(BuildContext context, String label) async {
  String text = '';
  final cancel = label.contains('cancellation');
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(label),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: field(
            'Reason',
            (v) => update(() => text = v),
            lines: 3,
            limit: 500,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Back'),
          ),
          FilledButton(
            style: cancel
                ? FilledButton.styleFrom(backgroundColor: danger)
                : null,
            onPressed: text.trim().isEmpty
                ? null
                : () => Navigator.pop(c, text.trim()),
            child: Text(cancel ? 'Cancel report' : 'Request rework'),
          ),
        ],
      ),
    ),
  );
}

class CommunityServiceApp extends StatefulWidget {
  final ResidentApi? client;
  final bool restore;
  const CommunityServiceApp({super.key, this.client, this.restore = true});
  @override
  State<CommunityServiceApp> createState() => _Session();
}

class _Session extends State<CommunityServiceApp> {
  late final api = widget.client ?? ResidentApi();
  Data? user;
  bool loading = true;
  String? error;
  final nav = GlobalKey<NavigatorState>();
  String get key => 'myhanns.session.$origin';
  @override
  void initState() {
    super.initState();
    api.expired = clear;
    restore();
  }

  Future<void> restore() async {
    try {
      if (widget.restore) api.token = await vault.read(key: key);
      if (api.token != null) user = await api.call('/me');
    } catch (e) {
      if (api.token != null) error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> login(Data result) async {
    if (widget.restore) await vault.write(key: key, value: result['token']);
    api.token = result['token'];
    if (mounted) setState(() => user = result);
  }

  Future<void> clear() async {
    api.token = null;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    nav.currentState?.popUntil((route) => route.isFirst);
    if (mounted) {
      setState(() {
        user = null;
        error = null;
      });
    }
    if (widget.restore) await vault.delete(key: key);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: nav,
    title: 'MyHanns',
    debugShowCheckedModeBanner: false,
    theme: residentTheme(),
    home: loading
        ? const Scaffold(body: BrandLoader('MyHanns', full: true))
        : error != null
        ? Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  problem(error!),
                  FilledButton(
                    onPressed: () {
                      setState(() {
                        loading = true;
                        error = null;
                      });
                      restore();
                    },
                    child: const Text('Retry'),
                  ),
                  TextButton(onPressed: clear, child: const Text('Sign out')),
                ],
              ),
            ),
          )
        : user == null
        ? SignIn(api, login)
        : Home(api, user!, clear, key: ValueKey(user!['id'])),
  );
}

class SignIn extends StatefulWidget {
  final ResidentApi api;
  final Future<void> Function(Data) login;
  const SignIn(this.api, this.login, {super.key});
  @override
  State<SignIn> createState() => _SignIn();
}

class _SignIn extends State<SignIn> {
  bool register = false, busy = false, show = false;
  String email = '', password = '', name = '', error = '', welcome = '';
  Future<void> submit() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (!email.contains('@') ||
          password.length < 8 ||
          (register && name.trim().isEmpty)) {
        throw ApiFailure(
          'Enter a valid email, name if registering, and at least 8 password characters.',
        );
      }
      final result = await widget.api.call(
        register ? '/auth/register' : '/auth/login',
        data: {'name': name, 'email': email.trim(), 'password': password},
      );
      if (!mounted) return;
      setState(() => welcome = "Welcome, ${result['name']}");
      if (!reduced(context)) {
        await Future<void>.delayed(const Duration(milliseconds: 1650));
      }
      if (mounted) await widget.login(result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: working(
      busy
          ? (welcome.isEmpty
                ? (register ? 'Creating account…' : 'Signing in…')
                : welcome)
          : null,
      full: true,
      Container(
        decoration: sky,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: mark(80)),
                    const SizedBox(height: 12),
                    const Text(
                      'MyHanns',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.8,
                      ),
                    ),
                    const Text(
                      'Resident services',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    const SizedBox(height: 28),
                    panel([
                      Text(
                        register ? 'Create your account' : 'Welcome back',
                        style: titleStyle.copyWith(fontSize: 24),
                      ),
                      const SizedBox(height: 22),
                      if (register)
                        KeyedSubtree(
                          key: const ValueKey('name'),
                          child: field(
                            'Full name',
                            (v) => name = v,
                            initial: name,
                            icon: Icons.person_outline,
                          ),
                        ),
                      KeyedSubtree(
                        key: const ValueKey('email'),
                        child: field(
                          'Email',
                          (v) => email = v,
                          initial: email,
                          icon: Icons.mail_outline,
                        ),
                      ),
                      KeyedSubtree(
                        key: const ValueKey('password'),
                        child: field(
                          'Password',
                          (v) => password = v,
                          secret: !show,
                          icon: Icons.lock_outline,
                          initial: password,
                          suffix: IconButton(
                            tooltip: show ? 'Hide password' : 'Show password',
                            onPressed: () => setState(() => show = !show),
                            icon: Icon(
                              show ? Icons.visibility_off : Icons.visibility,
                            ),
                          ),
                        ),
                      ),
                      if (error.isNotEmpty) problem(error),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: Text(
                          busy
                              ? 'Please wait…'
                              : register
                              ? 'Register'
                              : 'Sign in',
                        ),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                register = !register;
                                error = '';
                              }),
                        child: Text(
                          register ? 'Back to sign in' : 'Create account',
                        ),
                      ),
                    ]),
                    const Text(
                      style: TextStyle(color: Colors.white70, height: 1.45),
                      'For help resetting your password, contact community management.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
