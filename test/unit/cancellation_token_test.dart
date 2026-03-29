import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';

void main() {
  group('CancellationToken', () {
    test('isCancelled is false by default', () {
      final token = CancellationToken();
      expect(token.isCancelled, isFalse);
    });

    test('cancel sets isCancelled to true', () {
      final token = CancellationToken();
      token.cancel();
      expect(token.isCancelled, isTrue);
    });

    test('cancel sets reason', () {
      final token = CancellationToken(tag: 'search');
      token.cancel('user navigated away');
      expect(token.reason, equals('user navigated away'));
    });

    test('throwIfCancelled throws RequestCancelledException when cancelled', () {
      final token = CancellationToken();
      token.cancel('done');
      expect(
        () => token.throwIfCancelled(),
        throwsA(isA<RequestCancelledException>()),
      );
    });

    test('onCancelled stream emits on cancel', () async {
      final token = CancellationToken();
      final emitted = token.onCancelled.first;
      token.cancel();
      await expectLater(emitted, completes);
    });

    test('multiple cancel calls are no-ops after first', () {
      final token = CancellationToken();
      token.cancel('first');
      token.cancel('second'); // should not throw
      expect(token.reason, equals('first'));
    });

    test('tag is stored correctly', () {
      final token = CancellationToken(tag: 'profile');
      expect(token.tag, equals('profile'));
    });
  });
}
