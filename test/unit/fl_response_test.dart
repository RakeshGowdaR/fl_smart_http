import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  group('FlResponse', () {
    test('isSuccess true for 2xx', () {
      final r = successResponse<String>(statusCode: 200);
      expect(r.isSuccess, isTrue);
    });

    test('isFailure true for non-2xx', () {
      final r = failureResponse<String>(statusCode: 404);
      expect(r.isFailure, isTrue);
    });

    test('isFromCache true for cache source', () {
      final r = FlResponse<String>.success(
        statusCode: 200, rawBody: '{}', headers: const {},
        source: DataSource.cache, cacheKey: 'k', elapsed: Duration.zero,
      );
      expect(r.isFromCache, isTrue);
    });

    test('isStale true for staleCache source', () {
      final r = FlResponse<String>.success(
        statusCode: 200, rawBody: '{}', headers: const {},
        source: DataSource.staleCache, cacheKey: 'k', elapsed: Duration.zero,
      );
      expect(r.isStale, isTrue);
    });

    test('isFromCache false for network source', () {
      final r = successResponse<String>();
      expect(r.isFromCache, isFalse);
    });

    test('json getter decodes rawBody', () {
      final r = successResponse<String>(rawBody: '{"key":"value"}');
      expect(r.json, isA<Map>());
      expect(r.json['key'], equals('value'));
    });

    test('json getter returns null for invalid JSON', () {
      final r = successResponse<String>(rawBody: 'not-json');
      expect(r.json, isNull);
    });

    test('mapData applies factory and returns typed response', () {
      final r = successResponse<dynamic>(rawBody: '{"id":42}');
      final mapped = r.mapData<int>((j) => (j['id'] as int));
      expect(mapped.data, equals(42));
    });

    test('mapData returns error response on factory exception', () {
      final r = successResponse<dynamic>(rawBody: '{"id":42}');
      final mapped = r.mapData<int>((j) => throw Exception('fail'));
      expect(mapped.errorMessage, contains('Model parsing failed'));
    });

    test('failure factory sets statusCode and errorMessage', () {
      final r = failureResponse<String>(statusCode: -1, errorMessage: 'Offline');
      expect(r.statusCode, equals(-1));
      expect(r.errorMessage, equals('Offline'));
    });
  });
}
