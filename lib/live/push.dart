import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../core/notifications/local_notification_service.dart';
import 'api.dart';
import 'offline.dart';

const _androidRecipientKey = 'myhanns.push.android-recipient.$origin';

Future<void> showAndroidBackgroundUpdate(RemoteMessage message) async {
  final data = message.data;
  if (!Platform.isAndroid ||
      message.notification != null ||
      data['myhanns_delivery'] != 'android_data') {
    return;
  }
  final inboxId = int.tryParse(data['inbox_id']?.toString() ?? '');
  if (inboxId == null || inboxId <= 0) return;

  try {
    final recipient = await vault.read(key: _androidRecipientKey);
    if (recipient == null || recipient != data['user_id']) return;
    await LocalNotificationService.instance.showInboxUpdate(
      '$recipient:${data['ticket_id'] ?? ''}:$inboxId',
      inboxId: inboxId,
    );
  } catch (_) {
    // The inbox is synced when the app resumes.
    debugPrint('MyHanns could not show a background update.');
  }
}

class ResidentPush {
  final ResidentApi api;
  final ResidentOfflineStore offline;
  final String userId;
  final void Function(String?) open;
  final void Function() refreshInbox;
  final _local = LocalNotificationService.instance;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  FirebaseMessaging? _messaging;
  bool _closed = false, _enabled = false, _signingOut = false;
  bool _permitted = false;
  String? _fid, _registered;
  DateTime? _nextAttempt;
  final _knownInboxIds = <int>{};
  final _pendingInboxReads = <int>{};
  bool _markingInboxRead = false;
  bool _loadedInboxReads = false;
  bool _inboxLoaded = false;
  Future<void>? _registration;
  Future<void>? _deviceCleanup;
  List<Data>? _tickets;
  (String, DateTime)? _reminder;
  bool _reminderChecked = false;
  Future<void> _reminderWork = Future.value();
  String get _fidKey => 'myhanns.push.fid.$origin';

  ResidentPush(
    this.api,
    this.userId,
    this.open, {
    required this.refreshInbox,
    required this.offline,
  });

  Future<void> start(bool enabled) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    unawaited(_markOpenedNotices());
    _local.onTap = _onLocalTap;
    try {
      final payload = await _local.launchPayload();
      if (payload != null) _onLocalTap(payload);
    } catch (_) {
      // The inbox remains available if the platform notification service fails.
    }
    if (_closed || _signingOut) return;
    try {
      await Firebase.initializeApp();
      if (_closed || _signingOut) return;
      _messaging = FirebaseMessaging.instance;
      _subscriptions.add(
        FirebaseMessaging.onMessageOpenedApp.listen(_onMessageTap),
      );
      _subscriptions.add(
        FirebaseMessaging.onMessage.listen((message) {
          if (!_closed &&
              _enabled &&
              _permitted &&
              message.data['user_id'] == userId) {
            refreshInbox();
          }
        }),
      );
      _subscriptions.add(_messaging!.onRegistered.listen(_onRegistered));
      final initial = await _messaging!.getInitialMessage();
      if (initial != null) _onMessageTap(initial);
    } on FirebaseException catch (error) {
      debugPrint('MyHanns Firebase setup: ${error.code}');
    } catch (_) {
      // Local notifications can still be used in a build without Firebase.
    }
    await configure(enabled);
  }

  Future<void> configure(bool enabled) async {
    if (_closed || _signingOut) return;
    _enabled = enabled;
    if (!enabled) {
      await _detachDevice();
      await _updateReminder();
      return;
    }
    await _deviceCleanup;
    if (!_enabled || _closed || _signingOut) return;
    _permitted = await _local.requestPermission();
    if (!_enabled || _closed || _signingOut) return;
    if (!_permitted) {
      await _detachDevice();
      return;
    }
    try {
      await _messaging?.register();
    } on FirebaseException catch (error) {
      debugPrint('MyHanns Firebase registration: ${error.code}');
    }
    await sync();
    await _updateReminder();
  }

  Future<void> _onRegistered(String fid) async {
    if (_closed || !_enabled || _signingOut) return;
    String? previous = _fid;
    _fid = fid;
    _nextAttempt = null;
    try {
      previous ??= await vault.read(key: _fidKey);
      if (_enabled && !_closed && !_signingOut && _fid == fid) {
        await vault.write(key: _fidKey, value: fid);
      }
    } catch (_) {
      // The active registration can still be sent in this session.
    }
    if (previous != null && previous != fid) {
      await _registration;
      await _removeServerRegistration(previous);
    }
    await sync();
  }

  Future<void> sync() {
    unawaited(_markOpenedNotices());
    final pending = _registration;
    if (pending != null) return pending;
    final fid = _fid;
    if (!_enabled ||
        !_permitted ||
        _closed ||
        _signingOut ||
        api.token == null ||
        fid == null ||
        _registered == fid) {
      return Future<void>.value();
    }
    if (_nextAttempt?.isAfter(DateTime.now()) == true) {
      return Future<void>.value();
    }
    return _registration = _register(fid);
  }

  Future<void> _register(String fid) async {
    try {
      var renderOnDevice = false;
      if (Platform.isAndroid) {
        try {
          await vault.write(key: _androidRecipientKey, value: userId);
          renderOnDevice = true;
        } catch (_) {
          // Keep using system notifications if the background handler cannot
          // verify the recipient.
        }
      }
      await api.call(
        '/push-device',
        method: 'PUT',
        data: {
          'fid': fid,
          if (renderOnDevice) 'display_mode': 'android_data',
        },
        timeout: const Duration(seconds: 5),
      );
      _registered = fid;
    } catch (_) {
      _nextAttempt = DateTime.now().add(const Duration(seconds: 30));
      debugPrint('MyHanns could not save the push registration.');
    } finally {
      _registration = null;
    }
  }

  void updateInbox(List<Data> alerts) {
    if (_closed) return;
    final wasLoaded = _inboxLoaded;
    _inboxLoaded = true;
    final newAlerts = <(int, Data)>[];
    for (final alert in alerts) {
      final id = int.tryParse(alert['id'].toString());
      if (id == null || !_knownInboxIds.add(id)) continue;
      if (wasLoaded && alert['seen'] != true) {
        newAlerts.add((id, alert));
      }
    }
    if (_enabled && _permitted) {
      newAlerts.sort((a, b) => a.$1.compareTo(b.$1));
      for (final (id, alert) in newAlerts) {
        unawaited(
          _local.showInboxUpdate(
            '$userId:${alert['ticket_id'] ?? ''}:$id',
            detail: alert['message']?.toString(),
            inboxId: Platform.isAndroid ? id : null,
          ),
        );
      }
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
    if ((fields.length == 2 || fields.length == 3) && fields[0] == userId) {
      final inboxId = fields.length == 3 ? int.tryParse(fields[2]) : null;
      unawaited(_openInboxNotice(fields[1], inboxId));
    }
  }

  void _onMessageTap(RemoteMessage message) {
    if (message.data['user_id'] == userId) {
      final inboxId = int.tryParse(message.data['inbox_id']?.toString() ?? '');
      unawaited(_openInboxNotice(message.data['ticket_id']?.toString(), inboxId));
    }
  }

  Future<void> _openInboxNotice(String? ticketId, int? inboxId) async {
    if (_closed || _signingOut) return;
    if (inboxId != null && inboxId > 0) {
      _knownInboxIds.add(inboxId);
      try {
        await offline.enqueueInboxRead(inboxId);
      } catch (_) {
        // The app can still try to mark the item read in this session.
      }
      _pendingInboxReads.add(inboxId);
    }
    if (_closed || _signingOut) return;
    open(ticketId == null || ticketId.isEmpty ? null : ticketId);
    unawaited(_markOpenedNotices());
  }

  Future<void> _markOpenedNotices() async {
    if (_markingInboxRead ||
        _closed ||
        _signingOut ||
        api.token == null ||
        (_loadedInboxReads && _pendingInboxReads.isEmpty)) {
      return;
    }
    _markingInboxRead = true;
    var changed = false;
    try {
      if (!_loadedInboxReads) {
        try {
          final savedReads = await offline.pendingInboxReads();
          _pendingInboxReads.addAll(savedReads);
          _knownInboxIds.addAll(savedReads);
          _loadedInboxReads = true;
        } catch (_) {
          // Keep trying after local storage becomes available.
        }
      }
      while (!_closed && !_signingOut && _pendingInboxReads.isNotEmpty) {
        final id = _pendingInboxReads.first;
        try {
          await api.call(
            '/notifications/$id',
            method: 'PATCH',
            timeout: const Duration(seconds: 5),
          );
          changed = true;
        } on ApiFailure catch (error) {
          if (error.canRetry || error.status == 401) break;
        } catch (_) {
          // Keep the read pending until the next successful connection.
          break;
        }
        try {
          await offline.removeInboxRead(id);
        } catch (_) {
          // The server update is safe to repeat if the item could not be removed.
          _loadedInboxReads = false;
        }
        _pendingInboxReads.remove(id);
      }
    } finally {
      _markingInboxRead = false;
      if (changed && !_closed && !_signingOut) refreshInbox();
    }
  }

  Future<void> unregister() async {
    _signingOut = true;
    _enabled = false;
    await Future.wait([_detachDevice(), _updateReminder()]);
  }

  Future<void> _detachDevice() => _deviceCleanup ??= _detachDeviceOnce();

  Future<void> _detachDeviceOnce() async {
    // Finish any in-flight server registration before deleting the binding.
    await _registration;
    final installations = <String>{?_fid, ?_registered};
    _fid = null;
    _registered = null;
    _nextAttempt = null;
    try {
      final cached = await vault
          .read(key: _fidKey)
          .timeout(const Duration(seconds: 2));
      if (cached != null) installations.add(cached);
    } catch (_) {
      // The in-memory registration can still be removed.
    }
    try {
      await Future.wait([
        ...installations.map(_removeServerRegistration),
        _clearFirebaseRegistration(),
      ]);
    } finally {
      _deviceCleanup = null;
    }
  }

  Future<void> _removeServerRegistration(String fid) async {
    if (api.token == null) return;
    try {
      await api.call(
        '/push-device',
        method: 'DELETE',
        data: {'fid': fid},
        timeout: const Duration(seconds: 3),
      );
    } catch (_) {
      debugPrint('MyHanns could not remove the server push registration.');
    }
  }

  Future<void> _clearFirebaseRegistration() async {
    if (Platform.isAndroid) {
      try {
        await vault.delete(key: _androidRecipientKey)
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        debugPrint('MyHanns could not clear the local push recipient.');
      }
    }
    try {
      await _messaging?.unregister().timeout(const Duration(seconds: 3));
    } catch (_) {
      debugPrint('MyHanns could not unregister from Firebase.');
    }
    try {
      await vault.delete(key: _fidKey).timeout(const Duration(seconds: 2));
    } catch (_) {
      // Device registration cleanup can be retried on the next sign-in.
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
