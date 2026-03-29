import 'dart:async';
import '../models/fl_response.dart';
import 'cancellation_token.dart';
import 'queued_request.dart';

/// Exception thrown when the request queue is full.
class QueueFullException implements Exception {
  final int maxSize;
  const QueueFullException(this.maxSize);

  @override
  String toString() => 'QueueFullException: Queue is at capacity ($maxSize). '
      'Increase maxQueueSize in FlHttpConfig or cancel pending requests.';
}

/// Manages queued HTTP requests with priority ordering, concurrency limits,
/// cancellation support, and optional persistence.
class RequestQueue {
  final int maxConcurrent;
  final int maxQueueSize;
  final Duration? queueTimeout;
  final bool deduplicateRequests;

  final List<QueuedRequest> _pending = [];
  final Set<QueuedRequest> _active = {};
  final StreamController<QueueStatus> _statusController =
      StreamController.broadcast();

  bool _paused = false;
  int _completedCount = 0;
  int _cancelledCount = 0;

  // Key → completer for request deduplication
  final Map<String, Completer<dynamic>> _dedupeMap = {};

  RequestQueue({
    this.maxConcurrent = 4,
    this.maxQueueSize = 100,
    this.queueTimeout,
    this.deduplicateRequests = false,
  });

  /// Real-time stream of queue statistics.
  Stream<QueueStatus> get statusStream => _statusController.stream;

  /// Current snapshot of queue status.
  QueueStatus get status => QueueStatus(
        pending: _pending.length,
        active: _active.length,
        completed: _completedCount,
        cancelled: _cancelledCount,
      );

  /// Pause queue processing. In-flight requests continue; new ones queue up.
  void pause() {
    _paused = true;
    _emit();
  }

  /// Resume queue processing.
  void resume() {
    _paused = false;
    _emit();
    _drain();
  }

  /// Enqueue a request. Returns a [Future] that completes with the response.
  ///
  /// Throws [QueueFullException] if the queue is at capacity.
  Future<FlResponse<T>> enqueue<T>(QueuedRequest<T> request) {
    // If the token is already cancelled, fail fast without touching the queue
    if (request.cancelToken?.isCancelled == true) {
      request.cancel(request.cancelToken?.reason ?? 'Cancelled');
      return request.future;
    }

    // Check deduplication
    if (deduplicateRequests) {
      final key = '${request.tag}:${request.id}';
      if (_dedupeMap.containsKey(key)) {
        return (_dedupeMap[key]! as Completer<FlResponse<T>>).future;
      }
      final completer = Completer<FlResponse<T>>();
      _dedupeMap[key] = completer;
      request.future.then(
        (v) {
          _dedupeMap.remove(key);
          if (!completer.isCompleted) completer.complete(v);
        },
        onError: (e, st) {
          _dedupeMap.remove(key);
          if (!completer.isCompleted) completer.completeError(e, st);
        },
      );
    }

    // Check capacity
    if (_pending.length + _active.length >= maxQueueSize) {
      throw QueueFullException(maxQueueSize);
    }

    // Watch for cancellation before execution starts
    request.cancelToken?.onCancelled.listen((_) {
      _pending.remove(request);
      request.cancel(request.cancelToken?.reason ?? 'Cancelled');
      _cancelledCount++;
      _emit();
    });

    // Apply queue timeout
    if (queueTimeout != null) {
      Future<void>.delayed(queueTimeout!).then((_) {
        if (request.status == QueuedRequestStatus.pending) {
          _pending.remove(request);
          request.cancel('Queue timeout after ${queueTimeout!.inSeconds}s');
          _cancelledCount++;
          _emit();
        }
      });
    }

    // Insert by priority (high first)
    final insertIdx = _pending.indexWhere(
      (r) => r.priority.index > request.priority.index,
    );
    if (insertIdx == -1) {
      _pending.add(request);
    } else {
      _pending.insert(insertIdx, request);
    }

    _emit();
    _drain();

    return request.future;
  }

  /// Cancel all requests with the given [tag].
  void cancelGroup(String tag) {
    final toCancel = _pending.where((r) => r.tag == tag).toList();
    for (final r in toCancel) {
      _pending.remove(r);
      r.cancel('Group "$tag" cancelled');
      _cancelledCount++;
    }
    // Also cancel active requests with the tag
    for (final r in _active.where((r) => r.tag == tag)) {
      r.cancel('Group "$tag" cancelled');
    }
    _emit();
  }

  /// Cancel all pending and in-flight requests.
  void cancelAll() {
    final count = _pending.length;
    for (final r in List.of(_pending)) {
      r.cancel('cancelAll() called');
    }
    _pending.clear();
    _cancelledCount += count;
    for (final r in Set.of(_active)) {
      r.cancel('cancelAll() called');
    }
    _emit();
  }

  void _drain() {
    if (_paused) return;
    while (_active.length < maxConcurrent && _pending.isNotEmpty) {
      final request = _pending.removeAt(0);
      if (request.isCancelled) {
        request.cancel(request.cancelToken?.reason ?? 'Cancelled');
        _cancelledCount++;
        _emit();
        continue;
      }
      _active.add(request);
      _emit();
      request.run().then((_) {
        _active.remove(request);
        _completedCount++;
        _emit();
        _drain();
      }).catchError((e) {
        _active.remove(request);
        if (e is RequestCancelledException) {
          _cancelledCount++;
        } else {
          _completedCount++;
        }
        _emit();
        _drain();
      });
    }
  }

  void _emit() {
    if (!_statusController.isClosed) {
      _statusController.add(status);
    }
  }

  Future<void> dispose() async {
    cancelAll();
    await _statusController.close();
    _dedupeMap.clear();
  }
}
