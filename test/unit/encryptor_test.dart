import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';

void main() {
  group('CacheEncryptor', () {
    const key = 'abcdefghijklmnopqrstuvwxyz123456'; // 32 chars
    const salt = 'test_salt';
    const iterations = 1000; // low for tests

    late CacheEncryptor encryptor;

    setUp(() {
      encryptor = CacheEncryptor(
        userKey: key,
        salt: salt,
        iterations: iterations,
      );
    });

    test('encrypt returns non-empty ciphertext and iv', () {
      final result = encryptor.encrypt('hello world');
      expect(result.ciphertext, isNotEmpty);
      expect(result.iv, isNotEmpty);
    });

    test('decrypt recovers original plaintext', () {
      const plaintext = 'my secret response body';
      final result = encryptor.encrypt(plaintext);
      final decrypted = encryptor.decrypt(result.ciphertext, result.iv);
      expect(decrypted, equals(plaintext));
    });

    test('different encryptions produce different ciphertexts (random IV)', () {
      final r1 = encryptor.encrypt('same text');
      final r2 = encryptor.encrypt('same text');
      expect(r1.ciphertext, isNot(equals(r2.ciphertext)));
    });

    test('tampered ciphertext throws CacheDecryptionException', () {
      final result = encryptor.encrypt('data');
      expect(
        () => encryptor.decrypt('corrupted==', result.iv),
        throwsA(isA<CacheDecryptionException>()),
      );
    });

    test('wrong key throws CacheDecryptionException', () {
      const wrongKey = '12345678901234567890123456789012'; // 32 chars
      final result = encryptor.encrypt('data');
      final wrongEncryptor = CacheEncryptor(
        userKey: wrongKey,
        salt: salt,
        iterations: iterations,
      );
      expect(
        () => wrongEncryptor.decrypt(result.ciphertext, result.iv),
        throwsA(isA<CacheDecryptionException>()),
      );
    });
  });
}
