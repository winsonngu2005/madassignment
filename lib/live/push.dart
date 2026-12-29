import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../core/notifications/local_notification_service.dart';
import 'api.dart';

class ResidentPush {
  final ResidentApi api;
  final String userId;
  final void Function(String?) open;
  final _local = LocalNotificationService.instance;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  FirebaseMessaging? _messaging;
  bool _closed = false, _enabled = false, _registering = false;
  bool _permitted = false;
  String? _fid, _registered;
  DateTime? _nextAttempt;
  String? _lastInboxId;
  List<Data>? _tickets;
  (String, DateTime)? _reminder;
  bool _reminderChecked = false;
  Future<void> _reminderWork = Future.value();
  String get _fidKey => 'myhanns.push.fid.$origin';

  ResidentPush(this.api, this.userId, this.open);

  Future<void> start(bool enabled) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _local.onTap = _onLocalTap;
    try {
      final payload = await _local.launchPayload();
      if (payload != null) _onLocalTap(payload);
    } catch (_) {
      // The inbox remains available if the platform notification service fails.
    }
    if (_closed) return;
    if (Platform.isAndroid) {
      try {
        await Firebase.initializeApp();
        if (_closed) return;
        _messaging = FirebaseMessaging.instance;
        _subscriptions.add(
          FirebaseMessaging.onMessageOpenedApp.listen(_onMessageTap),
        );
        _subscriptions.add(
          _messaging!.onRegistered.listen((fid) async {
            if (_closed || !_enabled) return;
            _fid = fid;
            try {
              await vault.write(key: _fidKey, value: fid);
            } catch (_) {
              // The active registration can still be sent in this session.
            }
            await sync();
          }),
        );
        _fid ??= await vault.read(key: _fidKey);
        final initial = await _messaging!.getInitialMessage();
        if (initial != null) _onMessageTap(initial);
      } on FirebaseException catch (error) {
        debugPrint('MyHanns Firebase setup: ${error.code}');
      } catch (_) {
        // Local notifications can still be used in a build without Firebase.
      }
    }
    await configure(enabled);
  }

  Future<void> configure(bool enabled) async {
    if (_closed) return;
    _enabled = enabled;
    if (!enabled) {
      await _updateReminder();
      return;
    }
    _permitted = await _local.requestPermission();
    if (!_permitted || !_enabled || _closed) return;
    try {
      await _messaging?.register();
    } on FirebaseException catch (error) {
      debugPrint('MyHanns Firebase registration: ${error.code}');
    }
    await sync();
    await _updateReminder();
  }

  Future<void> sync() async {
    final fid = _fid;
    if (!_enabled ||
        !_permitted ||
        _closed ||
        _registering ||
        api.token == null ||
        fid == null ||
        _registered == fid)
      return;
    if (_nextAttempt?.isAfter(DateTime.now()) == true) return;
    _registering = true;
    try {
      await api.call('/push-device', method: 'PUT', data: {'fid': fid});
      _registered = fid;
    } on ApiFailure catch (error) {
      _nextAttempt = DateTime.now().add(const Duration(seconds: 30));
      debugPrint('MyHanns push registration HTTP ${error.status}');
    } finally {
      _registering = false;
    }
  }

  void updateInbox(List<Data> alerts) {
    if (_closed || alerts.isEmpty) return;
    final latest = alerts.first;
    final previous = _lastInboxId;
    final id = latest['id']?.toString() ?? '';
    if (id.isEmpty) return;
    _lastInboxId = id;
    if (_enabled &&
        _permitted &&
        previous != null &&
        id != previous &&
        latest['seen'] != true) {
      unawaited(
        _local.showInboxUpdate(
          '$userId:${latest['ticket_id'] ?? ''}',
          detail: latest['message']?.toString(),
        ),
      );
    }
  }

  void updateTickets(List<Data> tickets) {
    _tickets = tickets;
    unawaited(_updateReminder());
  }

  Future<void> _updateReminder() {
    _reminderWork = _reminderWork
        .then((_) async {
          if (_closed) return;
          final tickets = _tickets;
          if (_enabled && (!_permitted || tickets == null)) return;
          (String, DateTime)? next;
          if (_enabled && tickets != null) {
            for (final ticket in tickets) {
              if (ticket['acceptance_status'] != 'awaiting_acceptance')
                continue;
              final due = DateTime.tryParse(
                ticket['acceptance_due_at']?.toString() ?? '',
              );
              final time = due?.subtract(const Duration(hours: 2));
              if (time != null &&
                  time.isAfter(DateTime.now()) &&
                  (next == null || time.isBefore(next.$2))) {
                next = (ticket['id'].toString(), time);
              }
            }
          }
          if (_reminderChecked && next == _reminder) return;
          await _local.setReviewReminder(
            time: next?.$2,
            payload: next == null ? null : '$userId:${next.$1}',
          );
          _reminderChecked = true;
          _reminder = next;
        })
        .catchError((Object error) {
          debugPrint('MyHanns could not schedule a repair reminder.');
        });
    return _reminderWork;
  }

  void _onLocalTap(String payload) {
    final fields = payload.split(':');
    if (!_closed && fields.length == 2 && fields[0] == '$userId') {
      open(fields[1].isEmpty ? null : fields[1]);
    }
  }

  void _onMessageTap(RemoteMessage message) {
    if (!_closed && message.data['user_id'] == '$userId') {
      final ticketId = message.data['ticket_id'];
      open(ticketId is String && ticketId.isNotEmpty ? ticketId : null);
    }
  }

  Future<void> unregister() async {
    _enabled = false;
    await _updateReminder();
    try {
      await _messaging?.unregister().timeout(const Duration(seconds: 3));
      await vault.delete(key: _fidKey);
    } catch (_) {
      // Logout also removes the device registration through its session.
    }
  }

  void close() {
    _closed = true;
    _local.onTap = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }
}
