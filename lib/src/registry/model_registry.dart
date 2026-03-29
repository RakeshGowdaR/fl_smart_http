/// A type alias for a function that constructs [T] from decoded JSON.
///
/// ```dart
/// // For a single object:
/// SmartRestCache.registerModel<User>(User.fromJson);
///
/// // For a list:
/// SmartRestCache.registerModel<List<User>>(
///   (json) => (json as List).map((e) => User.fromJson(e)).toList(),
/// );
/// ```
typedef FromJson<T> = T Function(dynamic json);

/// Global registry mapping runtime types to their JSON factory functions.
///
/// Registered once at app startup — callers never need to pass a [fromJson]
/// factory again unless they want a one-off override.
///
/// Thread-safe for reads; registration should only happen during init.
class ModelRegistry {
  ModelRegistry._();

  static final ModelRegistry _instance = ModelRegistry._();
  static ModelRegistry get instance => _instance;

  final Map<Type, Function> _factories = {};

  // ── Registration ──────────────────────────────────────────────────────────

  /// Register a JSON factory for type [T].
  ///
  /// ```dart
  /// ModelRegistry.instance.register<User>(User.fromJson);
  /// ModelRegistry.instance.register<List<User>>(
  ///   (json) => (json as List).map((e) => User.fromJson(e)).toList(),
  /// );
  /// ```
  void register<T>(FromJson<T> factory) {
    _factories[T] = factory;
  }

  /// Unregister a type (useful in tests).
  void unregister<T>() => _factories.remove(T);

  /// Clear all registered factories (useful in tests).
  void clear() => _factories.clear();

  // ── Resolution ────────────────────────────────────────────────────────────

  /// Whether a factory is registered for [T].
  bool isRegistered<T>() => _factories.containsKey(T);

  /// Retrieve the factory for [T], or null if not registered.
  FromJson<T>? factoryFor<T>() {
    final fn = _factories[T];
    if (fn == null) return null;
    return fn as FromJson<T>;
  }

  /// Parse [json] into [T] using the registered factory.
  /// Returns null if no factory is registered for [T].
  T? parse<T>(dynamic json) {
    final factory = factoryFor<T>();
    if (factory == null) return null;
    return factory(json);
  }

  /// All registered types (for diagnostics).
  List<Type> get registeredTypes => List.unmodifiable(_factories.keys);
}
