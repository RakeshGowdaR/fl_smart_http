import 'dart:async';
import 'http_interceptor.dart';

/// Automatically refreshes an expired auth token and retries the original
/// request — transparently, without any changes at call sites.
///
/// ```dart
/// FlHttpConfig(
///   interceptors: [
///     AuthRefreshInterceptor(
///       onRefresh: () async {
///         final newToken = await authService.refreshToken();
///         return newToken;
///       },
///       isTokenExpiredResponse: (res) => res.statusCode == 401,
///     ),
///   ],
/// )
/// ```
class AuthRefreshInterceptor extends HttpInterceptor {
  /// Called when a 401 (or custom check) is detected.
  /// Return the new bearer token string (without "Bearer " prefix).
  final Future<String?> Function() onRefresh;

  /// Return true when the response indicates an expired/invalid token.
  /// Defaults to checking `statusCode == 401`.
  final bool Function(ResponseContext)? isTokenExpiredResponse;

  /// Maximum number of refresh attempts before giving up.
  final int maxRefreshAttempts;

  int _refreshAttempts = 0;
  bool _refreshing = false;
  final _waiters = <Completer<String?>>[];

  AuthRefreshInterceptor({
    required this.onRefresh,
    this.isTokenExpiredResponse,
    this.maxRefreshAttempts = 1,
  });

  bool _isExpired(ResponseContext ctx) {
    if (isTokenExpiredResponse != null) return isTokenExpiredResponse!(ctx);
    return ctx.response.statusCode == 401;
  }

  @override
  Future<ResponseContext> onResponse(ResponseContext ctx) async {
    if (!_isExpired(ctx)) {
      _refreshAttempts = 0;
      return ctx;
    }

    if (_refreshAttempts >= maxRefreshAttempts) {
      return ctx; // give up, let the caller handle 401
    }

    // Serialise multiple 401s — only one refresh at a time
    if (_refreshing) {
      final completer = Completer<String?>();
      _waiters.add(completer);
      final newToken = await completer.future;
      if (newToken != null) {
        ctx.request.headers['Authorization'] = 'Bearer $newToken';
      }
      return ctx;
    }

    _refreshing = true;
    _refreshAttempts++;
    try {
      final newToken = await onRefresh();
      for (final w in _waiters) {
        w.complete(newToken);
      }
      _waiters.clear();
      if (newToken != null) {
        ctx.request.headers['Authorization'] = 'Bearer $newToken';
      }
    } catch (e) {
      for (final w in _waiters) {
        w.complete(null);
      }
      _waiters.clear();
    } finally {
      _refreshing = false;
    }

    return ctx;
  }
}
