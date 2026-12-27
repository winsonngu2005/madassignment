import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../core/widgets/approximate_location_map.dart';
import 'api.dart';
import 'dashboard.dart';
import 'offline.dart';
import 'push.dart';
part 'presentation.dart';
part 'motion.dart';
part 'updates.dart';
part 'home.dart';
part 'edit_profile.dart';
part 'replies.dart';
part 'forum_report.dart';
part 'report.dart';
part 'detail.dart';

const blue = Color(0xff245582),
    navy = Color(0xff101f34),
    canvas = Color(0xfff4f7fa);
const brand = 'admin/public/images/myhanns-heart.png';
const signInPhoto = 'admin/public/images/hanns.jpg';
const communityCourtyard = 'assets/myhanns/community-courtyard.png';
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
        title: _dismissibleTitle(c, label),
        titlePadding: _dismissibleTitlePadding,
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
    Data? cachedProfile;
    try {
      if (widget.restore) {
        final saved = await vault.read(key: key);
        if (saved != null && saved.startsWith('{')) {
          final session = jsonDecode(saved) as Data;
          api.token = session['token'];
          cachedProfile = session['profile'];
        } else {
          api.token = saved;
        }
      }
      if (api.token != null) {
        user = await api.call('/me', timeout: const Duration(seconds: 8));
        if (widget.restore) await saveSession(user!);
      }
    } on ApiFailure catch (e) {
      if (api.token != null && cachedProfile != null && e.canRetry) {
        user = cachedProfile;
      } else if (api.token != null) {
        error = e.toString();
      }
    } catch (e) {
      if (api.token != null && user == null) error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> login(Data result) async {
    api.token = result['token'];
    final profile = {...result}..remove('token');
    if (widget.restore) await saveSession(profile);
    if (mounted) setState(() => user = profile);
  }

  Future<void> saveSession(Data profile) => vault.write(
    key: key,
    value: jsonEncode({'token': api.token, 'profile': profile}),
  );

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
        : Home(
            api,
            user!,
            clear,
            useDeviceServices: widget.restore,
            key: ValueKey(user!['id']),
          ),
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
  static const _accent = Color(0xff253d8a);
  static const _brandOverlay = Color(0x80000000);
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

  Widget _formPanel() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          register ? 'Create your account' : 'Welcome back',
          style: titleStyle.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 18),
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
              icon: Icon(show ? Icons.visibility : Icons.visibility_off),
            ),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: _accent,
            shape: const StadiumBorder(),
          ),
          onPressed: busy ? null : submit,
          child: Text(
            busy
                ? 'Please wait…'
                : register
                ? 'Register'
                : 'Sign in',
          ),
        ),
        if (error.isNotEmpty) ...[const SizedBox(height: 10), problem(error)],
        TextButton(
          style: TextButton.styleFrom(foregroundColor: _accent),
          onPressed: busy
              ? null
              : () => setState(() {
                  register = !register;
                  error = '';
                }),
          child: Text(register ? 'Back to sign in' : 'Create account'),
        ),
        const SizedBox(height: 10),
        const Text(
          'For help resetting your password, contact community management.',
          style: secondary,
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );

  Widget _photoBrand() => ColoredBox(
    color: _brandOverlay,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            mark(42),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MyHanns',
                    style: titleStyle.copyWith(
                      color: Colors.white,
                      fontSize: 23,
                    ),
                  ),
                  const Text(
                    'Resident services',
                    style: TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _photoAndForm(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final photoHeight = (height * (register ? .45 : .53)).clamp(195.0, 560.0);
    const overlap = 22.0;
    final restingFormTop = photoHeight - overlap;
    final fieldAreaHeight = MediaQuery.textScalerOf(context)
        .scale(register ? 286 : 216);
    final formTop = math.max(
      statusBarHeight,
      keyboardInset == 0
          ? restingFormTop
          : math.min(
              restingFormTop - keyboardInset * .72,
              height - keyboardInset - fieldAreaHeight,
            ),
    );
    final theme = Theme.of(context);
    const outline = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(22)),
      borderSide: BorderSide(color: Color(0xff93a2bd)),
    );
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: formTop + overlap,
          child: ColoredBox(
            color: _accent,
            child: Image.asset(
              signInPhoto,
              fit: BoxFit.cover,
              alignment: Alignment.bottomCenter,
              filterQuality: FilterQuality.high,
              excludeFromSemantics: true,
            ),
          ),
        ),
        if (keyboardInset == 0)
          Positioned(top: 0, left: 0, right: 0, child: _photoBrand())
        else if (statusBarHeight > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: statusBarHeight,
            child: const ColoredBox(color: _brandOverlay),
          ),
        Padding(
          padding: EdgeInsets.only(top: formTop),
          child: Material(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            child: SafeArea(
              top: false,
              bottom: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Theme(
                    data: theme.copyWith(
                      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                        border: outline,
                        enabledBorder: outline,
                        focusedBorder: outline.copyWith(
                          borderSide: const BorderSide(
                            color: _accent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                    child: _formPanel(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: working(
      busy
          ? (welcome.isEmpty
                ? (register ? 'Creating account…' : 'Signing in…')
                : welcome)
          : null,
      full: true,
      AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
        child: SafeArea(
          top: false,
          left: false,
          right: false,
          child: SingleChildScrollView(child: _photoAndForm(context)),
        ),
      ),
    ),
  );
}
