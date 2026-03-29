/// fl_smart_http — Secure entry point.
///
/// Use this import instead of `fl_smart_http.dart` when you want
/// encryption-aware helpers to be available. Both entry points export
/// the full public API; this file additionally re-exports
/// [CacheEncryptor], [CacheDecryptionException], and [EncryptionResult]
/// at the top level for convenience.
///
/// Encryption is handled via `pointycastle` which is bundled with the package.
///
/// ## Setup (encrypted cache)
/// ```dart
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
library;

// Re-export everything from the core library
export 'fl_smart_http.dart';
