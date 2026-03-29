import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mocktail/mocktail.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  group('ConnectivityMonitor', () {
    late MockConnectivity mockConn;

    setUp(() {
      mockConn = MockConnectivity();
    });

    test('isOnline is true when wifi connected', () async {
      when(() => mockConn.checkConnectivity())
          .thenAnswer((_) async => [ConnectivityResult.wifi]);
      when(() => mockConn.onConnectivityChanged)
          .thenAnswer((_) => const Stream.empty());

      final monitor = ConnectivityMonitor(connectivity: mockConn);
      await monitor.init();
      expect(monitor.isOnline, isTrue);
      monitor.dispose();
    });

    test('isOnline is true when mobile connected', () async {
      when(() => mockConn.checkConnectivity())
          .thenAnswer((_) async => [ConnectivityResult.mobile]);
      when(() => mockConn.onConnectivityChanged)
          .thenAnswer((_) => const Stream.empty());

      final monitor = ConnectivityMonitor(connectivity: mockConn);
      await monitor.init();
      expect(monitor.isOnline, isTrue);
      monitor.dispose();
    });

    test('isOnline is false when no connection', () async {
      when(() => mockConn.checkConnectivity())
          .thenAnswer((_) async => [ConnectivityResult.none]);
      when(() => mockConn.onConnectivityChanged)
          .thenAnswer((_) => const Stream.empty());

      final monitor = ConnectivityMonitor(connectivity: mockConn);
      await monitor.init();
      expect(monitor.isOnline, isFalse);
      monitor.dispose();
    });

    test('onChanged stream emits when connectivity changes', () async {
      // Use explicit type annotation to avoid named-constructor issue
      final StreamController<List<ConnectivityResult>> changeController =
          StreamController.broadcast();

      when(() => mockConn.checkConnectivity())
          .thenAnswer((_) async => [ConnectivityResult.wifi]);
      when(() => mockConn.onConnectivityChanged)
          .thenAnswer((_) => changeController.stream);

      final monitor = ConnectivityMonitor(connectivity: mockConn);
      await monitor.init();

      final events = <bool>[];
      final sub = monitor.onChanged.listen(events.add);

      // Simulate going offline
      changeController.add([ConnectivityResult.none]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(events, contains(false));

      await sub.cancel();
      await changeController.close();
      monitor.dispose();
    });

    test('checkNow updates isOnline', () async {
      when(() => mockConn.checkConnectivity())
          .thenAnswer((_) async => [ConnectivityResult.wifi]);
      when(() => mockConn.onConnectivityChanged)
          .thenAnswer((_) => const Stream.empty());

      final monitor = ConnectivityMonitor(connectivity: mockConn);
      await monitor.init();
      expect(monitor.isOnline, isTrue);

      // Simulate going offline on next check
      when(() => mockConn.checkConnectivity())
          .thenAnswer((_) async => [ConnectivityResult.none]);
      final result = await monitor.checkNow();
      expect(result, isFalse);
      expect(monitor.isOnline, isFalse);
      monitor.dispose();
    });

    test('isOnline true for ethernet and vpn connections', () async {
      for (final result in [
        ConnectivityResult.ethernet,
        ConnectivityResult.vpn,
      ]) {
        when(() => mockConn.checkConnectivity())
            .thenAnswer((_) async => [result]);
        when(() => mockConn.onConnectivityChanged)
            .thenAnswer((_) => const Stream.empty());

        final monitor = ConnectivityMonitor(connectivity: mockConn);
        await monitor.init();
        expect(monitor.isOnline, isTrue,
            reason: '$result should be treated as online');
        monitor.dispose();
      }
    });
  });
}
