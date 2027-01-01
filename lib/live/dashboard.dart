import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'offline.dart';

class ResidentDashboardState {
  final List<Data> tickets, news, posts, alerts;
  final int unreadAlerts;
  final bool hasOlderAlerts;
  final Data catalogue;
  final List<QueuedReport> queued;
  final bool loading, offline;
  final String error;

  const ResidentDashboardState({
    this.tickets = const [],
    this.catalogue = const {},
    this.news = const [],
    this.posts = const [],
    this.alerts = const [],
    this.unreadAlerts = 0,
    this.hasOlderAlerts = false,
    this.queued = const [],
    this.loading = true,
    this.offline = false,
    this.error = '',
  });

  ResidentDashboardState withQueue(List<QueuedReport> reports) =>
      ResidentDashboardState(
        tickets: tickets,
        catalogue: catalogue,
        news: news,
        posts: posts,
        alerts: alerts,
        unreadAlerts: unreadAlerts,
        hasOlderAlerts: hasOlderAlerts,
        queued: reports,
        loading: loading,
        offline: offline,
        error: error,
      );
}

class ResidentDashboard extends Cubit<ResidentDashboardState> {
  final ResidentApi api;
  final ResidentOfflineStore? store;
  bool refreshing = false;
  bool _syncing = false;
  ResidentDashboard(this.api, this.store)
    : super(const ResidentDashboardState());

  Future<void> start() async {
    try {
      final cached = await store?.readDashboard();
      final queued = await store?.pending() ?? <QueuedReport>[];
      if (isClosed) return;
      if (cached != null) {
        emit(
          ResidentDashboardState(
            tickets: (cached['tickets'] as List).cast<Data>(),
            catalogue: cached['catalogue'],
            queued: queued,
            loading: false,
            offline: true,
          ),
        );
      } else {
        emit(state.withQueue(queued));
      }
    } catch (_) {
      // Live requests still work if local storage is unavailable.
    }
    await refresh();
  }

  Future<void> refresh({bool background = false}) async {
    if (refreshing || isClosed) return;
    refreshing = true;
    try {
      final values = await Future.wait<dynamic>([
        api.list('/tickets'),
        api.call('/catalogue'),
        api.list('/announcements'),
        api.list('/forum'),
        api.call('/notifications'),
      ]);
      if (isClosed) return;
      final inbox = values[4] as Data;
      emit(
        ResidentDashboardState(
          tickets: values[0],
          catalogue: values[1],
          news: values[2],
          posts: values[3],
          alerts: (inbox['alerts'] as List).cast<Data>(),
          unreadAlerts: inbox['unread_count'] as int,
          hasOlderAlerts: inbox['has_more'] == true,
          queued: state.queued,
          loading: false,
        ),
      );
      try {
        await store?.saveDashboard(state.tickets, state.catalogue);
      } catch (_) {
        // Keep the latest live view when the cache cannot be written.
      }
    } catch (error) {
      if (isClosed) return;
      final offline = error is ApiFailure && error.canRetry;
      emit(
        ResidentDashboardState(
          tickets: state.tickets,
          catalogue: state.catalogue,
          news: state.news,
          posts: state.posts,
          alerts: state.alerts,
          unreadAlerts: state.unreadAlerts,
          hasOlderAlerts: state.hasOlderAlerts,
          queued: state.queued,
          loading: false,
          offline: offline,
          error: offline && state.catalogue.isNotEmpty
              ? 'Offline. Showing saved reports.'
              : error.toString(),
        ),
      );
      if (background) rethrow;
    } finally {
      refreshing = false;
    }
  }

  Future<void> updateQueue() async {
    final reports = await store?.pending();
    if (!isClosed && reports != null) emit(state.withQueue(reports));
  }

  Future<bool> sync({String? retry}) async {
    final local = store;
    final session = api.token;
    if (local == null || session == null || _syncing || isClosed) return false;
    if (retry == null && !state.queued.any((r) => r.error == null))
      return false;
    _syncing = true;
    var sent = false;
    try {
      for (final report in await local.pending()) {
        if (isClosed || api.token != session) break;
        if (retry == null ? report.error != null : report.nonce != retry)
          continue;
        try {
          final response = await api.call(
            '/tickets',
            data: report.data,
            nonce: report.nonce,
            photos: report.photos.map(XFile.new).toList(),
          );
          if (response['ticket']?['id'] == null) break;
          await local.remove(report);
          sent = true;
        } on ApiFailure catch (error) {
          if (error.canRetry || error.status == 401) break;
          await local.markFailed(report, error.message);
        }
      }
    } finally {
      _syncing = false;
      await updateQueue();
    }
    return sent;
  }
}
