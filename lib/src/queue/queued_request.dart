import 'dart:async';
import '../models/fl_response.dart';
import 'cancellation_token.dart';

/// Priority levels for queued requests.
enum RequestPriority {
  /// Processed before normal and low — use for user-facing critical data.
  high,

  /// Default priority level.
  normal,

  /// Processed last — use for background prefetches.
  low,
}

/// Internal status of a queued request.
enum QueuedRequestStatus {
  /// Waiting to be picked up by the executor.
  pending,

  /// Currently executing.
  active,

  /// Completed successfully.
  completed,

  /// Failed with an error.
  failed,

  /// Cancelled via [CancellationToken].
  cancelled,
}

/// Wraps a single HTTP request and its metadata for the request queue.
class QueuedRequest<T> {
  final String id;
  final String? tag;
  final RequestPriority priority;
  final CancellationToken? cancelToken;
  final Future<FlResponse<T>> Function() execute;
  final Completer<FlResponse<T>> _completer = Completer();
  final DateTime enqueuedAt = DateTime.now();

  QueuedRequestStatus _status = QueuedRequestStatus.pending;

  QueuedRequest({
    required this.id,
    required this.execute,
    this.tag,
    this.priority = RequestPriority.normal,
    this.cancelToken,
  });

  QueuedRequestStatus get status => _status;
  Future<FlResponse<T>> get future => _completer.future;
  bool get isCancelled => cancelToken?.isCancelled ?? false;

  Future<void> run() async {
    if (isCancelled) {
      _status = QueuedRequestStatus.cancelled;
      _completer.completeError(
        RequestCancelledException(cancelToken?.reason ?? 'Cancelled'),
      );
      return;
    }
    _status = QueuedRequestStatus.active;
    try {
      final result = await execute();
      _status = QueuedRequestStatus.completed;
      _completer.complete(result);
    } catch (e, st) {
      if (e is RequestCancelledException) {
        _status = QueuedRequestStatus.cancelled;
      } else {
        _status = QueuedRequestStatus.failed;
      }
      _completer.completeError(e, st);
    }
  }

  void cancel([String reason = 'Cancelled']) {
    if (_completer.isCompleted) return;
    _status = QueuedRequestStatus.cancelled;
    _completer.completeError(RequestCancelledException(reason));
  }
}

/// Snapshot of the queue at a given moment.
class QueueStatus {
  final int pending;
  final int active;
  final int completed;
  final int cancelled;

  const QueueStatus({
    required this.pending,
    required this.active,
    required this.completed,
    required this.cancelled,
  });

  int get total => pending + active + completed + cancelled;

  @override
  String toString() =>
      'QueueStatus(pending: $pending, active: $active, '
      'completed: $completed, cancelled: $cancelled)';
}
