import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Data = Map<String, dynamic>;

/// 与旧版本一致的本地安全存储句柄，界面层仍在用它缓存会话。
const vault = FlutterSecureStorage();

/// Supabase 项目的地址和公开密钥。两个值都可以公开，
/// 真正的权限由数据库里的行级安全策略决定。
const origin = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://vmufmhxlkzsnlqawizlk.supabase.co',
);
const supabaseKey = String.fromEnvironment(
  'SUPABASE_KEY',
  defaultValue: 'sb_publishable_l5Lma8tbeyqWBeWebUBKCw_ohowrH2f',
);

class ApiFailure implements Exception {
  final String message;
  final int status;
  ApiFailure(this.message, [this.status = 0]);
  bool get canRetry =>
      status == 0 || status == 408 || status == 429 || status >= 500;
  @override
  String toString() => message;
}

/// 客户端唯一的数据出入口。
///
/// 界面里那些 `api.call('/tickets/12/accept')` 的写法一律保留，
/// 这里把每个路径翻译成一次 Supabase 的 rpc 或表操作，
/// 这样换掉传输层不需要动任何界面代码。
class ResidentApi {
  final SupabaseClient sb;
  String? _marker;
  VoidCallback? expired;

  ResidentApi({SupabaseClient? client}) : sb = client ?? Supabase.instance.client;

  Map<String, String> get headers => const {};

  String? get token =>
      _marker ?? (sb.auth.currentSession == null ? null : 'supabase');

  set token(String? value) {
    if (value == null) {
      _marker = null;
      unawaited(sb.auth.signOut().catchError((_) {}));
    } else {
      _marker = 'supabase';
    }
  }

  Future<dynamic> call(
    String path, {
    Data? data,
    String? method,
    List<XFile>? photos,
    String? nonce,
    ValueChanged<double>? onUpload,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    try {
      return await _route(path, data: data, method: method, photos: photos, nonce: nonce, onUpload: onUpload)
          .timeout(timeout);
    } on ApiFailure {
      rethrow;
    } on AuthException catch (e) {
      throw ApiFailure(_authMessage(e), 401);
    } on PostgrestException catch (e) {
      throw _fail(e);
    } on StorageException catch (e) {
      throw ApiFailure(e.message, e.statusCode == null ? 0 : 500);
    } on SocketException {
      throw ApiFailure('Unable to reach MyHanns. Check your connection.');
    } on HttpException {
      throw ApiFailure('Unable to reach MyHanns. Check your connection.');
    } on TimeoutException {
      throw ApiFailure('Timed out. Check your connection and retry.');
    } on FormatException {
      throw ApiFailure('Unexpected response from MyHanns.');
    }
  }

  Future<List<Data>> list(String path) async =>
      (await call(path) as List).cast<Data>();

  /// 路径里的编号在数据库里是 bigint，交给 SQL 前要还原成整数，
  /// 传字符串会让 PostgREST 直接拒绝。
  Object _id(String value) => int.tryParse(value) ?? value;

  // ---------- 路由 ----------

  Future<dynamic> _route(
    String path, {
    Data? data,
    String? method,
    List<XFile>? photos,
    String? nonce,
    ValueChanged<double>? onUpload,
  }) async {
    final verb = method ?? (data == null ? 'GET' : 'POST');

    if (path == '/auth/login') return _login(data ?? const {});
    if (path == '/auth/register') return _register(data ?? const {});
    if (path == '/auth/logout') {
      await sb.auth.signOut();
      _marker = null;
      return null;
    }
    if (path == '/catalogue') return await sb.rpc('catalogue') as Data;

    if (path == '/facilities/nearby') {
      final rows = await sb.rpc('nearby_facilities', params: {
        'p_lat': data?['lat'],
        'p_lng': data?['lng'],
        'p_limit': data?['limit'] ?? 5,
      }) as List;
      return rows.cast<Data>();
    }

    if (path == '/me') {
      if (verb == 'PATCH') return _saveProfile(data ?? const {});
      return _profile();
    }

    if (path == '/changes') return await sb.rpc('change_revision');

    if (path == '/notifications') {
      return await sb.rpc('inbox_summary') as Data;
    }
    if (path == '/notifications/older') {
      return await sb.rpc('inbox_page', params: {
        'p_before_id': data?['before_id'],
      }) as Data;
    }
    final seen = RegExp(r'^/notifications/([^/]+)$').firstMatch(path);
    if (seen != null && verb != 'GET') {
      await sb.rpc('mark_inbox_seen', params: {'p_id': _id(seen.group(1)!)});
      return null;
    }

    if (path == '/announcements') return await sb.rpc('feed', params: {'p_notice': true}) as List;

    if (path == '/forum') {
      if (verb == 'POST') {
        final body = data ?? const {};
        await sb.rpc('post_create', params: {
          'p_title': (body['title'] ?? '').toString(),
          'p_body': (body['body'] ?? '').toString(),
          'p_topic': (body['topic'] ?? 'General').toString(),
          'p_parent': null,
        });
        return null;
      }
      return await sb.rpc('feed', params: {'p_notice': false}) as List;
    }

    final reply = RegExp(r'^/forum/([^/]+)/reply$').firstMatch(path);
    if (reply != null) {
      final id = _id(reply.group(1)!);
      final topic = await sb.from('posts').select('topic').eq('id', id).maybeSingle();
      await sb.rpc('post_create', params: {
        'p_title': '',
        'p_body': (data?['body'] ?? '').toString(),
        'p_topic': (topic?['topic'] ?? 'General').toString(),
        'p_parent': id,
      });
      return null;
    }

    final like = RegExp(r'^/forum/([^/]+)/like$').firstMatch(path);
    if (like != null) {
      await sb.rpc('post_like', params: {'p_post': _id(like.group(1)!)});
      return null;
    }

    final report = RegExp(r'^/forum/([^/]+)/report$').firstMatch(path);
    if (report != null) {
      await sb.rpc('post_react', params: {
        'p_post': _id(report.group(1)!),
        'p_liked': null,
        'p_flag': true,
        'p_category': (data?['category'] ?? 'other').toString(),
        'p_description': (data?['description'] ?? '').toString(),
      });
      return null;
    }

    final hide = RegExp(r'^/forum/([^/]+)/hide$').firstMatch(path);
    if (hide != null) {
      await sb.from('posts').update({
        'hidden': true,
        'moderator': sb.auth.currentUser?.id,
        'reason': (data?['reason'] ?? '').toString(),
        'moderated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', _id(hide.group(1)!));
      return null;
    }

    if (path == '/push-device' && (verb == 'PUT' || verb == 'DELETE')) {
      final displayMode = data?['display_mode'];
      await sb.rpc(verb == 'PUT' ? 'push_device' : 'unregister_push_device',
          params: {
            'p_fid': (data?['fid'] ?? '').toString(),
            if (verb == 'PUT' && displayMode != null)
              'p_display_mode': displayMode,
          });
      return null;
    }

    if (path == '/tickets') {
      if (verb == 'POST') return _submit(data ?? const {}, photos, nonce, onUpload);
      final rows = await sb.rpc('list_tickets', params: {'p_scope': null}) as List;
      final tickets = rows.cast<Data>();
      for (final ticket in tickets) {
        _cleanTicket(ticket);
      }
      await _signAll(tickets);
      return tickets;
    }

    final ticket = RegExp(r'^/tickets/([^/]+)(?:/(.+))?$').firstMatch(path);
    if (ticket != null) {
      final id = _id(ticket.group(1)!);
      final action = ticket.group(2);
      if (action == null) {
        final bundle = await sb.rpc('ticket_bundle', params: {'p_id': id}) as Data;
        final view = bundle['ticket'] as Data? ?? <String, dynamic>{};
        _cleanTicket(view);
        await _signAll([view]);
        final logs = (bundle['logs'] as List?)?.cast<Data>() ?? [];
        for (final log in logs) {
          _cleanLog(log);
        }
        await _signLogs(logs);
        return {...bundle, 'ticket': view, 'logs': logs};
      }
      final payload = <String, dynamic>{
        for (final entry in (data ?? const {}).entries)
          if (entry.value != null) entry.key: entry.value,
      };
      final bundle = await sb.rpc(
        'ticket_action',
        params: {'p_id': id, 'p_action': action, 'p_payload': payload},
      ) as Data;
      final view = bundle['ticket'] as Data? ?? <String, dynamic>{};
      _cleanTicket(view);
      await _signAll([view]);
      final logs = (bundle['logs'] as List?)?.cast<Data>() ?? [];
      for (final log in logs) {
        _cleanLog(log);
      }
      await _signLogs(logs);
      return {...bundle, 'ticket': view, 'logs': logs};
    }

    throw ApiFailure('Unknown endpoint', 404);
  }

  // ---------- 认证 ----------

  Future<Data> _login(Data data) async {
    final email = (data['email'] ?? '').toString().trim();
    final password = (data['password'] ?? '').toString();
    try {
      await sb.auth.signInWithPassword(email: email, password: password);
    } on AuthException {
      throw ApiFailure('Check email, password and sign-in portal', 401);
    }
    _marker = 'supabase';
    final profile = await _profile();
    return {...profile, 'token': sb.auth.currentSession?.accessToken ?? ''};
  }

  Future<Data> _register(Data data) async {
    final email = (data['email'] ?? '').toString().trim();
    final password = (data['password'] ?? '').toString();
    final name = (data['name'] ?? '').toString().trim();
    if (password.length < 8) {
      throw ApiFailure('Use a password of 8-72 bytes');
    }
    try {
      final res = await sb.auth.signUp(
        email: email,
        password: password,
        data: {'role': 'resident', 'name': name},
      );
      if (res.session == null) {
        throw ApiFailure('Check your email to confirm the account, then sign in.', 401);
      }
    } on AuthException catch (e) {
      throw ApiFailure(e.message, 401);
    }
    _marker = 'supabase';
    final profile = await _profile(retries: 4);
    return {...profile, 'token': sb.auth.currentSession?.accessToken ?? ''};
  }

  Future<Data> _profile({int retries = 1}) async {
    final user = sb.auth.currentUser;
    if (user == null) {
      expired?.call();
      throw ApiFailure('Sign in again', 401);
    }
    for (var attempt = 0; attempt < retries; attempt++) {
      final row = await sb.from('users').select().eq('id', user.id).maybeSingle();
      if (row?['archived'] == true) {
        if (expired != null) {
          expired!();
        } else {
          token = null;
        }
        throw ApiFailure('This account has been deactivated.', 401);
      }
      if (row != null) return Map<String, dynamic>.from(row);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    // A revoked session may make the profile invisible to the direct query.
    return await sb.rpc('me') as Data;
  }

  Future<Data?> _saveProfile(Data data) async {
    final password = (data['password'] ?? '').toString();
    if (password.isNotEmpty) {
      final email = (await _profile())['email']?.toString() ?? '';
      try {
        await sb.auth.signInWithPassword(email: email, password: (data['current'] ?? '').toString());
        await sb.auth.updateUser(UserAttributes(password: password));
      } on AuthException {
        throw ApiFailure('Check current password');
      }
    }
    final rows = await sb.rpc('update_me', params: {
      'p_name': (data['name'] ?? '').toString(),
      'p_phone': (data['phone'] ?? '').toString(),
      'p_alerts': data['alerts'] is bool ? data['alerts'] : null,
    });
    return rows is Map ? Map<String, dynamic>.from(rows) : null;
  }

  // ---------- 报修提交 ----------

  Future<Data?> _submittedReport(String nonce) async =>
      await sb.rpc('submitted_report', params: {'p_nonce': nonce}) as Data?;

  Future<Data> _submit(
    Data data,
    List<XFile>? photos,
    String? nonce,
    ValueChanged<double>? onUpload,
  ) async {
    final submissionId =
        nonce ?? DateTime.now().microsecondsSinceEpoch.toString();
    if (nonce != null) {
      final previous = await _submittedReport(submissionId);
      if (previous != null) return _submissionView(previous);
    }

    final paths = <String>[];
    if (photos != null && photos.isNotEmpty) {
      final uid = sb.auth.currentUser?.id;
      if (uid == null) throw ApiFailure('Sign in again', 401);
      final folder = base64Url
          .encode(utf8.encode(submissionId))
          .replaceAll('=', '');
      final storage = sb.storage.from('tickets');
      for (var i = 0; i < photos.length; i++) {
        final path = '$uid/reports/$folder/$i.jpg';
        try {
          final bytes = await photos[i].readAsBytes();
          await storage.uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
        } on FileSystemException {
          throw ApiFailure('A saved photo is missing or unreadable.', 422);
        } on StorageException catch (error) {
          // The first upload may have succeeded before its response was lost.
          if (error.statusCode != '409' &&
              error.error != 'ResourceAlreadyExists' &&
              error.error != 'KeyAlreadyExists') {
            rethrow;
          }
        }
        paths.add(path);
        onUpload?.call((i + 1) / photos.length);
      }
    }

    Data result;
    try {
      result = await sb.rpc('submit_report', params: {
        'p_category_id': int.tryParse((data['category_id'] ?? '').toString()),
        'p_zone': (data['zone'] ?? '').toString(),
        'p_priority': (data['priority'] ?? 'normal').toString(),
        'p_title': (data['title'] ?? '').toString(),
        'p_location': (data['location_desc'] ?? '').toString(),
        'p_description': (data['description'] ?? '').toString(),
        'p_nonce': submissionId,
        'p_photos': paths,
        'p_lat': data['lat'] is num ? (data['lat'] as num).toDouble() : null,
        'p_lng': data['lng'] is num ? (data['lng'] as num).toDouble() : null,
      }) as Data;
    } on PostgrestException catch (error) {
      if (error.code != '23505') rethrow;
      final previous = await _submittedReport(submissionId);
      if (previous == null) rethrow;
      result = previous;
    }
    return _submissionView(result);
  }

  Future<Data> _submissionView(Data result) async {
    final view = result['ticket'] as Data? ?? <String, dynamic>{};
    _cleanTicket(view);
    try {
      await _signAll([view]).timeout(const Duration(seconds: 5));
    } on Exception {
      // The report is already saved. Its photos can load on the next refresh.
    }
    return {...result, 'ticket': view};
  }

  /// 界面默认照片和日志字段一定是列表，数据库里可能是 null，先补齐再交出去。
  void _cleanTicket(Data ticket) {
    final photos = ticket['photo_urls'];
    if (photos is! List) ticket['photo_urls'] = <String>[];
    if (ticket['work_tasks'] is! List) ticket['work_tasks'] = <Data>[];
  }

  void _cleanLog(Data log) {
    final photos = log['photo_urls'];
    if (photos is! List) log['photo_urls'] = <String>[];
    if (log['note'] == null) log['note'] = '';
  }

  // ---------- 照片签名 ----------

  Future<void> _signAll(List<Data> tickets) async {
    final wanted = <String>[];
    for (final t in tickets) {
      final urls = (t['photo_urls'] as List?)?.cast<Object?>() ?? const [];
      for (final u in urls) {
        final s = u?.toString() ?? '';
        if (s.isNotEmpty && !s.startsWith('http')) wanted.add(s);
      }
    }
    if (wanted.isEmpty) return;

    final signed = await sb.storage.from('tickets').createSignedUrls(wanted, 3600);
    final map = <String, String>{
      for (final item in signed) item.path: item.signedUrl,
    };

    for (final t in tickets) {
      final urls = (t['photo_urls'] as List?)?.cast<Object?>();
      if (urls == null) continue;
      t['photo_urls'] = [
        for (final u in urls)
          map[u?.toString()] ?? u?.toString() ?? '',
      ];
    }
  }

  Future<void> _signLogs(List<Data> logs) async {
    final wanted = <String>[];
    for (final l in logs) {
      final urls = (l['photo_urls'] as List?)?.cast<Object?>() ?? const [];
      for (final u in urls) {
        final s = u?.toString() ?? '';
        if (s.isNotEmpty && !s.startsWith('http')) wanted.add(s);
      }
    }
    if (wanted.isEmpty) return;
    final signed = await sb.storage.from('tickets').createSignedUrls(wanted, 3600);
    final map = <String, String>{
      for (final item in signed) item.path: item.signedUrl,
    };
    for (final l in logs) {
      final urls = (l['photo_urls'] as List?)?.cast<Object?>();
      if (urls == null) continue;
      l['photo_urls'] = [
        for (final u in urls) map[u?.toString()] ?? u?.toString() ?? '',
      ];
    }
  }

  // ---------- 错误翻译 ----------

  ApiFailure _fail(PostgrestException e) {
    final code = e.code ?? '';
    final message = e.message;
    if (code == '28000') {
      final onExpired = expired;
      if (onExpired == null) {
        token = null;
      } else {
        onExpired();
      }
      return ApiFailure(message.isEmpty ? 'Sign in again' : message, 401);
    }
    return switch (code) {
      '42501' => ApiFailure('Permission denied', 403),
      '23505' => ApiFailure(message, 409),
      'P0002' => ApiFailure(message, 404),
      '40001' => ApiFailure(message, 409),
      '0A000' => ApiFailure('This step is not available in the app yet.', 501),
      _ => ApiFailure(message.isEmpty ? 'MyHanns is temporarily unavailable.' : message, code.isEmpty ? 0 : 500),
    };
  }

  String _authMessage(AuthException e) {
    final text = e.message.toLowerCase();
    if (text.contains('invalid login') || text.contains('invalid credentials')) {
      return 'Check email, password and sign-in portal';
    }
    if (text.contains('already registered') || text.contains('already exists')) {
      return 'Already registered or submitted';
    }
    if (text.contains('password')) return 'Use a password of 8-72 bytes';
    return e.message;
  }
}
