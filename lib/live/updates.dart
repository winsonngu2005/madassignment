part of 'resident.dart';

/// Only the current route polls. Paused screens catch up when visible again.
mixin LiveUpdates<T extends StatefulWidget> on State<T> {
  ResidentApi get updatesApi;
  bool get updatesPaused;
  Future<void> reloadVisibleData();
  Future<bool> onServerReachable() async => false;

  Timer? _timer;
  late final AppLifecycleListener _lifecycle;
  bool _checking = false;
  String? _revision;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _revision = null;
        _checkChanges();
      },
    );
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _checkChanges());
  }

  bool get _visible =>
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ModalRoute.isCurrentOf(context) == true &&
      !updatesPaused;

  Future<void> _checkChanges() async {
    if (_checking || !_visible) return;
    _checking = true;
    try {
      final next = await updatesApi.call('/changes') as String;
      if (!_visible) return;
      final synced = await onServerReachable();
      if (!_visible || (!synced && next == _revision)) return;
      await reloadVisibleData();
      if (_visible) _revision = next;
    } catch (_) {
      // Keep the last successful view during a connection interruption.
      _revision = null;
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}
