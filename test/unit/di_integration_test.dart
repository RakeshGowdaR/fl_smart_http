import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  group('IFlSmartHttp DI interface', () {
    late MockFlSmartHttp mockHttp;

    setUpAll(() {
      registerFallbackValue(CancellationToken());
      registerFallbackValue(RequestPriority.normal);
    });

    setUp(() {
      mockHttp = MockFlSmartHttp();
    });

    test('mock returns success response for get', () async {
      when(() => mockHttp.get<String>(
            endpoint: any(named: 'endpoint'),
          )).thenAnswer((_) async => successResponse<String>(rawBody: 'hello'));

      final res = await mockHttp.get<String>(endpoint: '/test');
      expect(res.rawBody, equals('hello'));
    });

    test('mock returns failure response', () async {
      when(() => mockHttp.get<String>(
            endpoint: any(named: 'endpoint'),
          )).thenAnswer((_) async => failureResponse<String>(errorMessage: 'Not found'));

      final res = await mockHttp.get<String>(endpoint: '/missing');
      expect(res.isFailure, isTrue);
      expect(res.errorMessage, equals('Not found'));
    });

    test('mock verifies post was called with correct endpoint', () async {
      when(() => mockHttp.post<void>(endpoint: '/users', body: {'name': 'Alice'}))
          .thenAnswer((_) async => successResponse<void>());

      await mockHttp.post<void>(
        endpoint: '/users',
        body: {'name': 'Alice'},
      );

      verify(() => mockHttp.post<void>(
            endpoint: '/users',
            body: {'name': 'Alice'},
          )).called(1);
    });

    test('mock invalidate can be called', () async {
      when(() => mockHttp.invalidate(any()))
          .thenAnswer((_) async {});
      await mockHttp.invalidate('/users/1');
      verify(() => mockHttp.invalidate('/users/1')).called(1);
    });

    test('mock clearCache can be called', () async {
      when(() => mockHttp.clearCache()).thenAnswer((_) async {});
      await mockHttp.clearCache();
      verify(() => mockHttp.clearCache()).called(1);
    });

    test('mock isOnline returns value', () {
      when(() => mockHttp.isOnline).thenReturn(true);
      expect(mockHttp.isOnline, isTrue);
    });

    test('mock dispose can be called', () async {
      when(() => mockHttp.dispose()).thenAnswer((_) async {});
      await mockHttp.dispose();
      verify(() => mockHttp.dispose()).called(1);
    });

    test('mock diagnostics returns map', () {
      when(() => mockHttp.diagnostics()).thenReturn({'totalEntries': 0});
      expect(mockHttp.diagnostics()['totalEntries'], equals(0));
    });
  });
}
