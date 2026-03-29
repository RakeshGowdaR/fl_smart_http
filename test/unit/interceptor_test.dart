import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  group('HttpInterceptor chain', () {
    test('LoggingInterceptor passes request through unchanged', () async {
      final interceptor = LoggingInterceptor();
      final ctx = RequestContext(
        method: 'GET',
        uri: Uri.parse('https://example.com/test'),
        headers: {'Authorization': 'Bearer token'},
      );
      final result = await interceptor.onRequest(ctx);
      expect(result.method, equals('GET'));
      expect(result.uri.toString(), contains('example.com'));
    });

    test('LoggingInterceptor passes response through unchanged', () async {
      final interceptor = LoggingInterceptor();
      final reqCtx = RequestContext(
        method: 'GET',
        uri: Uri.parse('https://example.com'),
        headers: {},
      );
      final res = fakeResponse('{"ok":true}');
      final resCtx = ResponseContext(request: reqCtx, response: res);
      final result = await interceptor.onResponse(resCtx);
      expect(result.response.statusCode, equals(200));
    });

    test('LoggingInterceptor.onError returns null (no recovery)', () async {
      final interceptor = LoggingInterceptor();
      final reqCtx = RequestContext(
        method: 'GET',
        uri: Uri.parse('https://example.com'),
        headers: {},
      );
      final result = await interceptor.onError<String>(
        reqCtx, Exception('fail'), StackTrace.empty,
      );
      expect(result, isNull);
    });

    test('custom interceptor can modify request headers', () async {
      final interceptor = _AppVersionInterceptor();
      final ctx = RequestContext(
        method: 'GET',
        uri: Uri.parse('https://example.com'),
        headers: {},
      );
      final result = await interceptor.onRequest(ctx);
      expect(result.headers['X-App-Version'], equals('1.0.0'));
    });

    test('AuthRefreshInterceptor does not interfere with 200 responses', () async {
      var refreshCalled = false;
      final interceptor = AuthRefreshInterceptor(
        onRefresh: () async {
          refreshCalled = true;
          return 'new-token';
        },
      );
      final reqCtx = RequestContext(
        method: 'GET', uri: Uri.parse('https://example.com'), headers: {},
      );
      final resCtx = ResponseContext(
        request: reqCtx,
        response: fakeResponse('ok', statusCode: 200),
      );
      await interceptor.onResponse(resCtx);
      expect(refreshCalled, isFalse);
    });

    test('AuthRefreshInterceptor calls onRefresh on 401', () async {
      var refreshCalled = false;
      final interceptor = AuthRefreshInterceptor(
        onRefresh: () async {
          refreshCalled = true;
          return 'new-token';
        },
      );
      final reqCtx = RequestContext(
        method: 'GET', uri: Uri.parse('https://example.com'), headers: {},
      );
      final resCtx = ResponseContext(
        request: reqCtx,
        response: fakeResponse('Unauthorized', statusCode: 401),
      );
      await interceptor.onResponse(resCtx);
      expect(refreshCalled, isTrue);
    });

    test('AuthRefreshInterceptor updates Authorization header after refresh', () async {
      final interceptor = AuthRefreshInterceptor(
        onRefresh: () async => 'fresh-token',
      );
      final reqCtx = RequestContext(
        method: 'GET', uri: Uri.parse('https://example.com'),
        headers: {'Authorization': 'Bearer old-token'},
      );
      final resCtx = ResponseContext(
        request: reqCtx,
        response: fakeResponse('Unauthorized', statusCode: 401),
      );
      await interceptor.onResponse(resCtx);
      expect(resCtx.request.headers['Authorization'],
          equals('Bearer fresh-token'));
    });

    test('AuthRefreshInterceptor stops after maxRefreshAttempts', () async {
      var callCount = 0;
      final interceptor = AuthRefreshInterceptor(
        onRefresh: () async { callCount++; return 'token'; },
        maxRefreshAttempts: 1,
      );
      final reqCtx = RequestContext(
        method: 'GET', uri: Uri.parse('https://example.com'), headers: {},
      );
      // First 401
      await interceptor.onResponse(ResponseContext(
        request: reqCtx,
        response: fakeResponse('', statusCode: 401),
      ));
      // Second 401 — should not refresh again
      await interceptor.onResponse(ResponseContext(
        request: reqCtx,
        response: fakeResponse('', statusCode: 401),
      ));
      expect(callCount, equals(1));
    });
  });
}

class _AppVersionInterceptor extends HttpInterceptor {
  @override
  Future<RequestContext> onRequest(RequestContext ctx) async {
    ctx.headers['X-App-Version'] = '1.0.0';
    return ctx;
  }
}
