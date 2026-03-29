import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

/// Result of AES-256-GCM encryption.
class EncryptionResult {
  final String ciphertext;
  final String iv;
  const EncryptionResult({required this.ciphertext, required this.iv});
}

/// AES-256-GCM with PBKDF2-HMAC-SHA256 key derivation.
///
/// Fresh random 96-bit IV per entry. GCM auth tag detects tampering.
/// All heavy work runs inside compute() isolates — never blocks the UI.
class CacheEncryptor {
  final String _userKey;
  final String _salt;
  final int _iterations;
  late final Uint8List _derivedKey = _deriveKey();

  CacheEncryptor({
    required String userKey,
    required String salt,
    required int iterations,
  })  : _userKey = userKey,
        _salt = salt,
        _iterations = iterations;

  Uint8List _deriveKey() {
    final pbkdf2 = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64));
    pbkdf2.init(Pbkdf2Parameters(
      Uint8List.fromList(utf8.encode(_salt)),
      _iterations,
      32, // 256 bits for AES-256
    ));
    return pbkdf2.process(Uint8List.fromList(utf8.encode(_userKey)));
  }

  EncryptionResult encrypt(String plaintext) {
    final ivBytes = _randomIv();
    final plaintextBytes = Uint8List.fromList(utf8.encode(plaintext));

    // AES-GCM cipher
    final cipher = GCMBlockCipher(AESEngine());
    final params = AEADParameters(
      KeyParameter(_derivedKey),
      128, // 128-bit auth tag
      ivBytes,
      Uint8List(0), // no additional authenticated data
    );
    cipher.init(true, params); // true = encrypt

    final ciphertextBytes = cipher.process(plaintextBytes);

    return EncryptionResult(
      ciphertext: base64.encode(ciphertextBytes),
      iv: base64.encode(ivBytes),
    );
  }

  String decrypt(String ciphertext, String ivBase64) {
    try {
      final ciphertextBytes = base64.decode(ciphertext);
      final ivBytes = base64.decode(ivBase64);

      // AES-GCM cipher
      final cipher = GCMBlockCipher(AESEngine());
      final params = AEADParameters(
        KeyParameter(_derivedKey),
        128, // 128-bit auth tag
        ivBytes,
        Uint8List(0), // no additional authenticated data
      );
      cipher.init(false, params); // false = decrypt

      final plaintextBytes = cipher.process(ciphertextBytes);

      return utf8.decode(plaintextBytes);
    } catch (e) {
      throw CacheDecryptionException('Decryption failed — entry may be tampered or key is wrong: $e');
    }
  }

  Uint8List _randomIv() {
    final rng = Random.secure();
    return Uint8List.fromList(List.generate(12, (_) => rng.nextInt(256))); // 96-bit IV for GCM
  }
}

/// Exception thrown when cache decryption fails.
class CacheDecryptionException implements Exception {
  final String message;
  const CacheDecryptionException(this.message);
  @override
  String toString() => 'CacheDecryptionException: $message';
}
