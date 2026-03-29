# Changelog

All notable changes to `fl_smart_http` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-03-29

### Added
- **Core HTTP client** (`FlSmartHttp`) with singleton and isolated-instance factory (`FlSmartHttp.create`)
- **Five caching strategies**: `cacheFirst`, `networkFirst`, `staleWhileRevalidate`, `networkOnly`, `cacheOnly`
- **AES-256-GCM encrypted cache** via `enableEncryption` + `encryptionKey` in `FlHttpConfig`
- **PBKDF2-HMAC-SHA256 key derivation** with configurable salt and iterations
- **Offline support** — serve stale cache entries when device is offline (`serveStaleOnOffline`)
- **Request queue** with priority ordering (`RequestPriority.high/normal/low`), concurrency limits (`maxConcurrentRequests`), and queue size cap (`maxQueueSize`)
- **Cancellation tokens** (`CancellationToken`) — cancel individual, grouped, or all requests
- **Queue control** — `pauseQueue()`, `resumeQueue()`, real-time `queueStatus` stream
- **Interceptors** — `HttpInterceptor` base class, `LoggingInterceptor`, `AuthRefreshInterceptor`
- **Rate limiting** — `maxRequestsPerSecond` and `maxRequestsPerMinute` configuration
- **Model registry** — register `fromJson` factories once via `FlSmartHttp.registerModel<T>()`
- **Retry with exponential back-off** — configurable attempts, base delay, max delay, jitter
- **Server cache header support** — honours `Cache-Control: max-age`, `no-store`, `no-cache`
- **LRU cache eviction** — `maxCacheEntries` with `onCacheLimitWarning` callback
- **Cache migration** — `FlSmartHttp.migrateCache(oldBoxName, config)` for version upgrades
- **Cache prewarming** — `prewarm(endpoint, body)` to seed cache before first network call
- **Vary-header support** — per-user caching via `varyHeaders` config
- **DI interface** (`IFlSmartHttp`) for easy mocking in unit tests
- **Diagnostics** — `diagnostics()` returns cache stats, strategy, connectivity, queue state
- **Connectivity stream** — `connectivityStream` broadcasts online/offline transitions
- **Full `copyWith`** on `FlHttpConfig` for easy per-request or per-client overrides
- **`FlResponse<T>`** — unified type-safe response with `data`, `rawBody`, `source`, `elapsed`, `expiresAt`

### Changed
- Renamed from `smart_cache_http` → `fl_smart_http`
- `SmartRestCache` → `FlSmartHttp`
- `SmartCacheConfig` → `FlHttpConfig`
- `SmartResponse` → `FlResponse`
- `CacheLogLevel` → `FlLogLevel`
- Hive box name default: `'smart_cache_v1'` → `'fl_smart_http_v1'`
- Replaced `crypto` package SHA-256 with `pointycastle` (already a dependency)
- Replaced `mockito` with `mocktail` in dev dependencies (no code-gen required)

### Removed
- Removed `path_provider` dependency (unused)
- Removed `crypto` dependency (replaced by `pointycastle`)
- Removed `_FakeConfig` extension hack from internal client

[1.0.0]: https://github.com/RakeshGowdaR/fl_smart_http/releases/tag/v1.0.0
