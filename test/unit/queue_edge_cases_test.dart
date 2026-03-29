import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  group('Queue edge cases', () {
    // ── Queue overflow ────────────────────────────────────────────────────
    test('throws QueueFullException when maxQueueSize exceeded', () {
      // maxConcurrent=0 so everything goes to pending
      final q = RequestQueue(maxConcurrent: 0, maxQueueSize: 2);
      q.enqueue(QueuedRequest<String>(
          id: '1', execute: () async => successResponse<String>()));
      q.enqueue(QueuedRequest<String>(
          id: '2', execute: () async => successResponse<String>()));

      expect(
        () => q.enqueue(QueuedRequest<String>(
            id: '3', execute: () async => successResponse<String>())),
        throwsA(isA<QueueFullException>()),
      );
    });

    test('QueueFullException message contains maxSize', () {
      const ex = QueueFullException(50);
      expect(ex.toString(), contains('50'));
    });

    // ── Already-cancelled token ───────────────────────────────────────────
    test('pre-cancelled token fails immediately without touching queue', () async {
      final q = RequestQueue(maxConcurrent: 2, maxQueueSize: 10);
      final token = CancellationToken()..cancel('pre-cancel');

      await expectLater(
        q.enqueue(QueuedRequest<String>(
          id: '1',
          cancelToken: token,
          execute: () async => successResponse<String>(),
        )),
        throwsA(isA<RequestCancelledException>()),
      );
      await q.dispose();
    });

    // ── Cancel during wait (pending) ──────────────────────────────────────
    test('cancel while request is pending removes it from queue', () async {
      final q = RequestQueue(maxConcurrent: 1, maxQueueSize: 10);
      final blocker = Completer<void>();
      final token = CancellationToken();

      // Fill the single slot
      unawaited(q.enqueue(QueuedRequest<String>(
        id: 'blocker',
        execute: () async {
          await blocker.future;
          return successResponse<String>();
        },
      )));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Enqueue a second — will be pending
      final f = q.enqueue(QueuedRequest<String>(
        id: 'pending',
        cancelToken: token,
        execute: () async => successResponse<String>(),
      ));

      token.cancel('user cancelled');
      blocker.complete();

      await expectLater(f, throwsA(isA<RequestCancelledException>()));
      await q.dispose();
    });

    // ── Queue timeout ─────────────────────────────────────────────────────────
    test('queueTimeout auto-cancels requests waiting too long', () async {
      final q = RequestQueue(
        maxConcurrent: 1,
        maxQueueSize: 10,
        queueTimeout: const Duration(milliseconds: 50),
      );
      final blocker = Completer<void>();

      // Fill the slot — ignore errors from dispose
      q
          .enqueue(QueuedRequest<String>(
            id: 'blocker',
            execute: () async {
              await blocker.future;
              return successResponse<String>();
            },
          ))
          .catchError((_) => successResponse<String>());

      await Future<void>.delayed(const Duration(milliseconds: 10));

      // This request should be cancelled by queueTimeout (50 ms)
      // Register expectation BEFORE any delays so the error is captured
      final f = q.enqueue(QueuedRequest<String>(
        id: 'timeout-candidate',
        execute: () async => successResponse<String>(),
      ));
      final expectation = expectLater(
        f,
        throwsA(isA<RequestCancelledException>()),
      );

      // Wait well past the 50 ms timeout before unblocking
      await Future<void>.delayed(const Duration(milliseconds: 150));
      blocker.complete();

      await expectation;
      await q.dispose();
    });

    // ── Priority ordering ─────────────────────────────────────────────────
    test('low priority is processed after normal', () async {
      final order = <String>[];
      final blocker = Completer<void>();
      final q = RequestQueue(maxConcurrent: 1, maxQueueSize: 10);

      // Block the slot
      unawaited(q.enqueue(QueuedRequest<String>(
        id: 'blocker',
        execute: () async {
          await blocker.future;
          return successResponse<String>();
        },
      )));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      unawaited(q.enqueue(QueuedRequest<String>(
        id: 'low',
        priority: RequestPriority.low,
        execute: () async {
          order.add('low');
          return successResponse<String>();
        },
      )));
      unawaited(q.enqueue(QueuedRequest<String>(
        id: 'normal',
        priority: RequestPriority.normal,
        execute: () async {
          order.add('normal');
          return successResponse<String>();
        },
      )));

      blocker.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await q.dispose();

      expect(order.first, equals('normal'));
    });

    // ── cancelAll clears pending ──────────────────────────────────────────
    test('cancelAll makes status show 0 pending', () async {
      final q = RequestQueue(maxConcurrent: 1, maxQueueSize: 10);
      final blocker = Completer<void>();

      // Fill the slot
      unawaited(q.enqueue(QueuedRequest<String>(
        id: 'blocker',
        execute: () async {
          await blocker.future;
          return successResponse<String>();
        },
      )).catchError((_) => successResponse<String>()));

      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Enqueue 2 pending
      unawaited(q.enqueue(QueuedRequest<String>(
        id: 'p1',
        execute: () async => successResponse<String>(),
      )).catchError((_) => successResponse<String>()));
      unawaited(q.enqueue(QueuedRequest<String>(
        id: 'p2',
        execute: () async => successResponse<String>(),
      )).catchError((_) => successResponse<String>()));

      q.cancelAll();
      blocker.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(q.status.pending, equals(0));
      await q.dispose();
    });

    // ── Pause/resume does not lose requests ───────────────────────────────
    test('paused queue processes requests after resume', () async {
      final q = RequestQueue(maxConcurrent: 2, maxQueueSize: 10);
      q.pause();

      var executed = false;
      final f = q.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async {
          executed = true;
          return successResponse<String>();
        },
      ));

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(executed, isFalse);

      q.resume();
      await f;
      expect(executed, isTrue);
      await q.dispose();
    });
  });
}
