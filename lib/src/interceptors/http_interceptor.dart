import 'package:http/http.dart' as http;
import '../models/fl_response.dart';

/// Context passed to interceptors for a request.
class RequestContext {
  String method;
  Uri uri;
  Map<String, String> headers;
  Object? body;

  RequestContext({
    required this.method,
    required this.uri,
    required this.headers,
    this.body,
  });
}

/// Context passed to interceptors for a response.
class ResponseContext {
  final RequestContext request;
  final http.Response response;

  const ResponseContext({required this.request, required this.response});
}

/// Abstract base class for fl_smart_http interceptors.
///
/// Implement one or more of [onRequest], [onResponse], [onError] to intercept
/// the HTTP lifecycle. Add instances to [FlHttpConfig.interceptors].
///
/// ```dart
/// class MyInterceptor extends HttpInterceptor {
///   @override
///   Future<RequestContext> onRequest(RequestContext ctx) async {
///     ctx.headers['X-App-Version'] = '2.0.0';
///     return ctx;
///   }
/// }
/// ```
abstract class HttpInterceptor {
  const HttpInterceptor();

  /// Called before each request is sent. Modify and return [ctx] to alter
  /// the outgoing request (headers, body, URI, etc.)
  Future<RequestContext> onRequest(RequestContext ctx) async => ctx;

  /// Called after each successful response. Return a modified [ResponseContext]
  /// to transform the response seen by the caller.
  Future<ResponseContext> onResponse(ResponseContext ctx) async => ctx;

  /// Called when an error occurs (network, timeout, etc.)
  /// Return a [FlResponse] to recover from the error, or rethrow/throw to
  /// propagate it.
  Future<FlResponse<T>?> onError<T>(
    RequestContext request,
    Object error,
    StackTrace stackTrace,
  ) async =>
      null;
}
