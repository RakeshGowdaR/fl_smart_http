import '../config/fl_http_config.dart';
import '../models/fl_response.dart';
import '../queue/cancellation_token.dart';
import '../queue/queued_request.dart';

/// Abstract interface for [FlSmartHttp].
///
/// Use this type in your DI container and test mocks so that you can
/// substitute a [MockFlSmartHttp] without touching production code.
///
/// ```dart
/// // In tests:
/// class MockFlSmartHttp extends Mock implements IFlSmartHttp {}
///
/// // In DI:
/// GetIt.I.registerSingleton<IFlSmartHttp>(FlSmartHttp.instance);
/// ```
abstract class IFlSmartHttp {
  // ── HTTP Methods ──────────────────────────────────────────────────────────

  Future<FlResponse<T>> get<T>({
    required String endpoint,
    String? token,
    Map<String, String>? queryParams,
    bool cacheResponse,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority,
  });

  Future<FlResponse<T>> post<T>({
    required String endpoint,
    String? token,
    Object? body,
    bool cacheResponse,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority,
  });

  Future<FlResponse<T>> put<T>({
    required String endpoint,
    String? token,
    Object? body,
    bool cacheResponse,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority,
  });

  Future<FlResponse<T>> patch<T>({
    required String endpoint,
    String? token,
    Object? body,
    bool cacheResponse,
    int? retryPolicy,
    Duration? cacheDuration,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority,
  });

  Future<FlResponse<T>> delete<T>({
    required String endpoint,
    String? token,
    Map<String, String>? queryParams,
    Map<String, String>? extraHeaders,
    int? retryPolicy,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority,
  });

  // ── Cache Management ──────────────────────────────────────────────────────

  Future<void> invalidate(String endpoint, {String method});
  Future<int> invalidateByPrefix(String prefix);
  Future<void> clearCache();
  Future<void> prewarm(
    String endpoint,
    String responseBody, {
    int statusCode,
    Map<String, String> headers,
    Duration? duration,
  });
  Future<int> rotateEncryptionKey({required String oldKey});

  // ── Queue Control ─────────────────────────────────────────────────────────

  void cancelGroup(String tag);
  void cancelAll();
  void pauseQueue();
  void resumeQueue();
  Stream<QueueStatus> get queueStatus;

  // ── Diagnostics & Connectivity ────────────────────────────────────────────

  Map<String, dynamic> diagnostics();
  Stream<bool> get connectivityStream;
  bool get isOnline;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  Future<void> dispose();
}
