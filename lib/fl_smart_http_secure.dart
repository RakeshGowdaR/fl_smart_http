/// fl_smart_http — Secure entry point.
///
/// Use this import instead of `fl_smart_http.dart` when you want
/// encryption-aware helpers to be available. Both entry points export
/// the full public API; this file additionally re-exports
/// [CacheEncryptor], [CacheDecryptionException], and [EncryptionResult]
/// at the top level for convenience, and documents that you need both
/// `encrypt: ^5.0.3` and `pointycastle: ^3.9.1` in your `pubspec.yaml`.
///
/// ## Setup (encrypted cache)
/// ```dart
/// // pubspec.yaml — ensure both optional deps are present:
/// //   encrypt: ^5.0.3
/// //   pointycastle: ^3.9.1
///
/// import 'package:fl_smart_http/fl_smart_http_secure.dart';
///
/// await FlSmartHttp.init(
///   baseUrl: 'https://api.example.com',
///   config: FlHttpConfig(
///     enableEncryption: true,
///     encryptionKey: 'your-32-character-secret-key!!!!',
///   ),
/// );
/// ```
library fl_smart_http_secure;

// Re-export everything from the core library
export 'fl_smart_http.dart';
