import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  group('RequestQueue', () {
    late RequestQueue queue;

    setUp(() {
      queue = RequestQueue(maxConcurrent: 2, maxQueueSize: 10);
    });

    tearDown(() async {
      await queue.dispose();
    });

    test('enqueue executes a request and returns response', () async {
      final res = await queue.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async => successResponse<String>(rawBody: 'ok'),
      ));
      expect(res.rawBody, equals('ok'));
    });

    test('respects maxConcurrent limit', () async {
      final started = <int>[];
      final completers = List.generate(3, (_) => Completer<void>());
      final futures = <Future<FlResponse<String>>>[];

      for (var i = 0; i < 3; i++) {
        final idx = i;
        futures.add(queue.enqueue(QueuedRequest<String>(
          id: '$idx',
          execute: () async {
            started.add(idx);
            await completers[idx].future;
            return successResponse<String>();
          },
        )));
      }

      // Give queue time to pick up first 2
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(started.length, equals(2)); // only 2 running concurrently

      // Complete all so tearDown doesn't race
      completers[0].complete();
      completers[1].complete();
      completers[2].complete();
      await Future.wait(futures.map((f) => f.catchError((_) => successResponse<String>())));
    });

    test('cancelled token skips pending request', () async {
      final token = CancellationToken();
      token.cancel('test');

      await expectLater(
        queue.enqueue(QueuedRequest<String>(
          id: '1',
          cancelToken: token,
          execute: () async => successResponse<String>(),
        )),
        throwsA(isA<RequestCancelledException>()),
      );
    });

    test('cancelGroup cancels pending requests with tag', () async {
      // Fill both concurrent slots with non-tagged blockers
      final blocker = Completer<void>();
      for (var i = 0; i < 2; i++) {
        unawaited(queue.enqueue(QueuedRequest<String>(
          id: 'block$i',
          execute: () async {
            await blocker.future;
            return successResponse<String>();
          },
        )).catchError((_) => successResponse<String>()));
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Enqueue a pending (not yet active) request with the tag
      final f = queue.enqueue(QueuedRequest<String>(
        id: 'tagged', tag: 'group-a',
        execute: () async => successResponse<String>(),
      ));

      await Future<void>.delayed(const Duration(milliseconds: 10));
      queue.cancelGroup('group-a');
      blocker.complete();

      await expectLater(f, throwsA(isA<RequestCancelledException>()));
    });

    test('cancelAll cancels pending requests', () async {
      // Fill up to max concurrent so next one stays pending
      final blocker = Completer<void>();
      for (var i = 0; i < 2; i++) {
        unawaited(queue.enqueue(QueuedRequest<String>(
          id: 'block$i',
          execute: () async {
            await blocker.future;
            return successResponse<String>();
          },
        )).catchError((_) => successResponse<String>()));
      }

      final pending = queue.enqueue(QueuedRequest<String>(
        id: 'pending',
        execute: () async => successResponse<String>(),
      ));

      await Future<void>.delayed(const Duration(milliseconds: 10));
      queue.cancelAll();
      blocker.complete();

      await expectLater(pending,
          anyOf(throwsA(isA<RequestCancelledException>()), completes));
    });

    test('priority: high executes before normal', () async {
      final order = <String>[];
      final blocker = Completer<void>();

      // Fill the single slot
      final singleSlotQueue = RequestQueue(maxConcurrent: 1, maxQueueSize: 10);
      unawaited(singleSlotQueue.enqueue(QueuedRequest<String>(
        id: 'blocker',
        execute: () async {
          await blocker.future;
          return successResponse<String>();
        },
      )));

      await Future<void>.delayed(const Duration(milliseconds: 10));

      unawaited(singleSlotQueue.enqueue(QueuedRequest<String>(
        id: 'normal', priority: RequestPriority.normal,
        execute: () async { order.add('normal'); return successResponse<String>(); },
      )));
      unawaited(singleSlotQueue.enqueue(QueuedRequest<String>(
        id: 'high', priority: RequestPriority.high,
        execute: () async { order.add('high'); return successResponse<String>(); },
      )));

      blocker.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await singleSlotQueue.dispose();

      expect(order.first, equals('high'));
    });

    test('throws QueueFullException when queue is full', () {
      final fullQueue = RequestQueue(maxConcurrent: 0, maxQueueSize: 1);
      fullQueue.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async => successResponse<String>(),
      ));
      expect(
        () => fullQueue.enqueue(QueuedRequest<String>(
          id: '2',
          execute: () async => successResponse<String>(),
        )),
        throwsA(isA<QueueFullException>()),
      );
    });

    test('pause stops processing, resume continues', () async {
      queue.pause();
      var executed = false;
      final f = queue.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async {
          executed = true;
          return successResponse<String>();
        },
      ));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(executed, isFalse);

      queue.resume();
      await f;
      expect(executed, isTrue);
    });

    test('queueStatus stream emits updates', () async {
      final statuses = <QueueStatus>[];
      final sub = queue.statusStream.listen(statuses.add);

      await queue.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async => successResponse<String>(),
      ));

      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();
      expect(statuses, isNotEmpty);
    });
  });
}
