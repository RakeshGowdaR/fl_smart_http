import 'package:flutter/foundation.dart';
import '../config/fl_http_config.dart';
import '../models/fl_response.dart';
import 'http_interceptor.dart';

/// Pretty-print interceptor that logs every request and response.
///
/// Add to [FlHttpConfig.interceptors]:
/// ```dart
/// FlHttpConfig(
///   interceptors: [LoggingInterceptor()],
/// )
/// ```
class LoggingInterceptor extends HttpInterceptor {
  final FlLogLevel minLevel;
  final void Function(String message)? logger;

  const LoggingInterceptor({
    this.minLevel = FlLogLevel.verbose,
    this.logger,
  });

  void _log(String msg) {
    if (logger != null) {
      logger!(msg);
    } else {
      debugPrint(msg);
    }
  }

  @override
  Future<RequestContext> onRequest(RequestContext ctx) async {
    _log('→ ${ctx.method} ${ctx.uri}');
    if (ctx.headers.isNotEmpty) {
      _log('  Headers: ${ctx.headers}');
    }
    if (ctx.body != null) {
      _log('  Body: ${ctx.body}');
    }
    return ctx;
  }

  @override
  Future<ResponseContext> onResponse(ResponseContext ctx) async {
    _log('← ${ctx.response.statusCode} ${ctx.request.uri}');
    _log('  Body(${ctx.response.body.length}B): '
        '${ctx.response.body.length > 500 ? ctx.response.body.substring(0, 500) + "..." : ctx.response.body}');
    return ctx;
  }

  @override
  Future<FlResponse<T>?> onError<T>(
    RequestContext request,
    Object error,
    StackTrace stackTrace,
  ) async {
    _log('✗ ${request.method} ${request.uri} — ERROR: $error');
    return null;
  }
}
