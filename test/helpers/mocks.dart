import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_smart_http/fl_smart_http.dart';

// ── Mock HTTP Client ──────────────────────────────────────────────────────────

class MockHttpClient extends Mock implements http.Client {}

// ── Mock Connectivity ─────────────────────────────────────────────────────────

class MockConnectivity extends Mock implements Connectivity {}

// ── Mock IFlSmartHttp (for DI tests) ─────────────────────────────────────────

class MockFlSmartHttp extends Mock implements IFlSmartHttp {}

// ── Fake RequestContext ───────────────────────────────────────────────────────

class FakeRequestContext extends Fake implements RequestContext {}

// ── Helpers ───────────────────────────────────────────────────────────────────

/// Build a fake successful [http.Response].
http.Response fakeResponse(
  String body, {
  int statusCode = 200,
  Map<String, String>? headers,
}) =>
    http.Response(body, statusCode,
        headers: headers ?? {'content-type': 'application/json'});

/// Build a minimal [FlResponse.success] for tests.
FlResponse<T> successResponse<T>({
  T? data,
  String rawBody = '{}',
  int statusCode = 200,
}) =>
    FlResponse<T>.success(
      statusCode: statusCode,
      rawBody: rawBody,
      headers: const {},
      source: DataSource.network,
      cacheKey: 'test-key',
      elapsed: Duration.zero,
      data: data,
    );

/// Build a minimal [FlResponse.failure] for tests.
FlResponse<T> failureResponse<T>({
  String errorMessage = 'error',
  int statusCode = -1,
}) =>
    FlResponse<T>.failure(
      cacheKey: 'test-key',
      elapsed: Duration.zero,
      errorMessage: errorMessage,
      statusCode: statusCode,
    );

/// Create a [CacheEntry] for tests.
CacheEntry fakeCacheEntry({
  String key = 'test-key',
  String body = '{"id":1}',
  int statusCode = 200,
  Duration ttl = const Duration(hours: 1),
  bool expired = false,
}) {
  final now = DateTime.now().toUtc();
  return CacheEntry(
    key: key,
    body: body,
    statusCode: statusCode,
    headers: const {},
    createdAt: expired ? now.subtract(ttl * 2) : now,
    expiresAt: expired ? now.subtract(const Duration(seconds: 1)) : now.add(ttl),
    isEncrypted: false,
  );
}
