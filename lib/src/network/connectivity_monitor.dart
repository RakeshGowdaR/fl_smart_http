import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';

/// Tracks real-time device connectivity.
class ConnectivityMonitor {
  final Connectivity _conn;
  final StreamController<bool> _controller = StreamController.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _isOnline = true;

  ConnectivityMonitor({Connectivity? connectivity})
      : _conn = connectivity ?? Connectivity();

  Future<void> init() async {
    final results = await _conn.checkConnectivity();
    _isOnline = _hasConnection(results);
    _sub = _conn.onConnectivityChanged.listen((results) {
      final online = _hasConnection(results);
      if (online != _isOnline) {
        _isOnline = online;
        _controller.add(_isOnline);
      }
    });
  }

  void dispose() {
    _sub?.cancel();
    _controller.close();
  }

  bool get isOnline => _isOnline;
  Stream<bool> get onChanged => _controller.stream;

  Future<bool> checkNow() async {
    final results = await _conn.checkConnectivity();
    _isOnline = _hasConnection(results);
    return _isOnline;
  }

  bool _hasConnection(List<ConnectivityResult> results) => results.any((r) =>
      r == ConnectivityResult.mobile ||
      r == ConnectivityResult.wifi ||
      r == ConnectivityResult.ethernet ||
      r == ConnectivityResult.vpn);
}
