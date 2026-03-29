import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';

void main() {
  group('Cache migration', () {
    // FlCacheStore.migrateFrom uses Hive which needs a real filesystem.
    // These tests validate the migration contract using model-level checks
    // (the actual Hive I/O is an integration concern requiring a real device/emulator).

    test('CacheEntry from old box preserves all fields after map round-trip', () {
      final now = DateTime.now().toUtc();
      final old = CacheEntry(
        key: 'GET:abc123',
        body: '{"id":1}',
        statusCode: 200,
        headers: const {'content-type': 'application/json'},
        createdAt: now.subtract(const Duration(hours: 1)),
        expiresAt: now.add(const Duration(hours: 1)),
        isEncrypted: false,
        hitCount: 2,
      );
      final json = old.toJson();
      final restored = CacheEntry.fromJson(json);

      expect(restored.key, equals(old.key));
      expect(restored.body, equals(old.body));
      expect(restored.statusCode, equals(old.statusCode));
      expect(restored.hitCount, equals(old.hitCount));
      expect(restored.isEncrypted, equals(old.isEncrypted));
    });

    test('encrypted entry from old box preserves iv after round-trip', () {
      final now = DateTime.now().toUtc();
      final old = CacheEntry(
        key: 'GET:secure123',
        body: 'ciphertext==',
        statusCode: 200,
        headers: const {},
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
        isEncrypted: true,
        iv: 'randomIV==',
      );
      final restored = CacheEntry.fromJson(old.toJson());
      expect(restored.isEncrypted, isTrue);
      expect(restored.iv, equals('randomIV=='));
    });

    test('migrating unencrypted entry to encrypted box: re-encrypt flow', () {
      // Simulate: old plaintext body → encrypt with new key
      const key32 = 'abcdefghijklmnopqrstuvwxyz123456';
      final encryptor = CacheEncryptor(
          userKey: key32, salt: 'salt_v1', iterations: 100);

      const plainBody = '{"data":"hello"}';
      final result = encryptor.encrypt(plainBody);

      expect(result.ciphertext, isNotEmpty);
      expect(result.iv, isNotEmpty);

      // Verify we can decrypt it back
      expect(encryptor.decrypt(result.ciphertext, result.iv), equals(plainBody));
    });

    test('key rotation: old-key-encrypted entry re-encrypts with new key', () {
      const oldKey = 'abcdefghijklmnopqrstuvwxyz123456';
      const newKey = '12345678901234567890123456789012';
      final oldEnc = CacheEncryptor(
          userKey: oldKey, salt: 'salt', iterations: 100);
      final newEnc = CacheEncryptor(
          userKey: newKey, salt: 'salt', iterations: 100);

      const plaintext = '{"sensitive":"data"}';
      final old = oldEnc.encrypt(plaintext);

      // Simulate rotation
      final decrypted = oldEnc.decrypt(old.ciphertext, old.iv);
      final rotated = newEnc.encrypt(decrypted);

      // Should decrypt correctly with new key
      expect(newEnc.decrypt(rotated.ciphertext, rotated.iv), equals(plaintext));

      // Should NOT decrypt with old key
      expect(
        () => oldEnc.decrypt(rotated.ciphertext, rotated.iv),
        throwsA(isA<CacheDecryptionException>()),
      );
    });

    test('corrupt entry fails gracefully (fromJson throws on bad JSON)', () {
      expect(
        () => CacheEntry.fromJson('CORRUPTED{{NOT-JSON'),
        throwsA(anything),
      );
    });
  });
}
