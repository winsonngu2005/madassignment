import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/widgets/approximate_location_map.dart';
import 'api.dart';
part 'updates.dart';
part 'home.dart';
part 'report.dart';
part 'detail.dart';

const blue = Color(0xff234be0),
    navy = Color(0xff0e1732),
    canvas = Color(0xfff2f5fb);
const brand = 'admin/public/images/myhanns-heart.png';
String localTime(String? value) => value == null
    ? '—'
    : DateTime.parse(value.contains('T') ? value : '${value}Z')
          .toLocal()
          .toString()
          .substring(0, 16);
Widget heading(String title) => Padding(
  padding: const EdgeInsets.only(top: 16, bottom: 10),
  child: Text(
    title,
    style: const TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w700,
      color: navy,
    ),
  ),
);
Widget panel(List<Widget> children, {Color color = Colors.white}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(18),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(18),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);
Widget field(
  String label,
  ValueChanged<String> changed, {
  String? initial,
  bool secret = false,
  int lines = 1,
  Widget? suffix,
  int? limit,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: TextFormField(
    initialValue: initial,
    obscureText: secret,
    maxLines: lines,
    onChanged: changed,
    maxLength: limit,
    decoration: InputDecoration(labelText: label, suffixIcon: suffix),
  ),
);
void message(BuildContext context, Object e) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.toString())));
  }
}

Future<String?> ask(BuildContext context, String label) async {
  var text = '';
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(label),
      content: field('Message', (v) => text = v, lines: 3, limit: 500),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Back'),
        ),
        FilledButton(
          onPressed: () {
            if (text.trim().isNotEmpty) Navigator.pop(c, text.trim());
          },
          child: const Text('Submit'),
        ),
      ],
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
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: blue,
        primary: blue,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: canvas,
      appBarTheme: const AppBarTheme(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    home: loading
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : error != null
        ? Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error!),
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
  String email = '', password = '', name = '', error = '';
  Future<void> submit() async {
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
      if (mounted) await widget.login(result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                panel([
                  Image.asset(brand, height: 76),
                  const Text(
                    'MyHanns',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Text(
                    'Resident services',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                ], color: navy),
                heading(register ? 'Create your account' : 'Welcome back'),
                if (register)
                  KeyedSubtree(
                    key: const ValueKey('name'),
                    child: field('Full name', (v) => name = v, initial: name),
                  ),
                KeyedSubtree(
                  key: const ValueKey('email'),
                  child: field('Email', (v) => email = v, initial: email),
                ),
                KeyedSubtree(
                  key: const ValueKey('password'),
                  child: field(
                    'Password',
                    (v) => password = v,
                    secret: !show,
                    initial: password,
                    suffix: IconButton(
                      onPressed: () => setState(() => show = !show),
                      icon: Icon(
                        show ? Icons.visibility_off : Icons.visibility,
                      ),
                    ),
                  ),
                ),
                if (error.isNotEmpty)
                  Text(error, style: const TextStyle(color: Colors.red)),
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
                  child: Text(register ? 'Back to sign in' : 'Create account'),
                ),
                const Text(
                  'For help resetting your password, contact community management.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
