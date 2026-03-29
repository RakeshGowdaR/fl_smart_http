import 'dart:async';

/// Exception thrown when a request is cancelled via [CancellationToken].
class RequestCancelledException implements Exception {
  final String reason;
  const RequestCancelledException([this.reason = 'Request cancelled by caller']);

  @override
  String toString() => 'RequestCancelledException: $reason';
}

/// A token that can cancel one or more in-flight/pending requests.
///
/// Create one per request (or share across a group), then pass it as
/// `cancelToken` to any HTTP method. Call [cancel] to abort all requests
/// that reference this token.
///
/// ```dart
/// final token = CancellationToken();
///
/// final response = await http.get<User>(
///   endpoint: '/users/1',
///   cancelToken: token,
/// );
///
/// // Elsewhere:
/// token.cancel();
/// ```
class CancellationToken {
  final String? _tag;
  bool _isCancelled = false;
  String? _reason;
  final _controller = StreamController<void>.broadcast();

  CancellationToken({String? tag}) : _tag = tag;

  /// Optional group tag. Used by [FlSmartHttp.cancelGroup].
  String? get tag => _tag;

  /// Whether this token has been cancelled.
  bool get isCancelled => _isCancelled;

  /// The reason provided when [cancel] was called.
  String? get reason => _reason;

  /// A stream that emits once when the token is cancelled.
  Stream<void> get onCancelled => _controller.stream;

  /// Cancel all requests using this token.
  ///
  /// [reason] is available in [RequestCancelledException.reason].
  /// Safe to call multiple times — subsequent calls are no-ops.
  void cancel([String reason = 'Request cancelled by caller']) {
    if (_isCancelled) return;
    _isCancelled = true;
    _reason = reason;
    _controller.add(null);
    _controller.close();
  }

  /// Throw [RequestCancelledException] if already cancelled.
  void throwIfCancelled() {
    if (_isCancelled) {
      throw RequestCancelledException(_reason ?? 'Request cancelled by caller');
    }
  }
}
