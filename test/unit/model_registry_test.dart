import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';

void main() {
  setUp(() => ModelRegistry.instance.clear());
  tearDown(() => ModelRegistry.instance.clear());

  group('ModelRegistry', () {
    test('registers and retrieves a factory', () {
      ModelRegistry.instance.register<String>((json) => json.toString());
      expect(ModelRegistry.instance.isRegistered<String>(), isTrue);
    });

    test('factoryFor returns null for unregistered type', () {
      expect(ModelRegistry.instance.factoryFor<int>(), isNull);
    });

    test('parse returns typed value', () {
      ModelRegistry.instance.register<int>((json) => (json as num).toInt());
      expect(ModelRegistry.instance.parse<int>(42), equals(42));
    });

    test('unregister removes the factory', () {
      ModelRegistry.instance.register<double>((json) => json as double);
      ModelRegistry.instance.unregister<double>();
      expect(ModelRegistry.instance.isRegistered<double>(), isFalse);
    });

    test('clear removes all factories', () {
      ModelRegistry.instance.register<String>((json) => json.toString());
      ModelRegistry.instance.register<int>((json) => json as int);
      ModelRegistry.instance.clear();
      expect(ModelRegistry.instance.registeredTypes, isEmpty);
    });

    test('registeredTypes lists all types', () {
      ModelRegistry.instance.register<String>((json) => json.toString());
      ModelRegistry.instance.register<bool>((json) => json as bool);
      expect(ModelRegistry.instance.registeredTypes.length, equals(2));
    });

    test('parse returns null for unregistered type', () {
      expect(ModelRegistry.instance.parse<String>('hello'), isNull);
    });

    test('second register overwrites first', () {
      ModelRegistry.instance.register<String>((json) => 'first');
      ModelRegistry.instance.register<String>((json) => 'second');
      expect(ModelRegistry.instance.parse<String>(null), equals('second'));
    });
  });
}
