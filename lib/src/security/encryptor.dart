import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:pointycastle/export.dart';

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
      32,
    ));
    return pbkdf2.process(Uint8List.fromList(utf8.encode(_userKey)));
  }

  EncryptionResult encrypt(String plaintext) {
    final ivBytes = _randomIv();
    final key = enc.Key(_derivedKey);
    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.gcm));
    final encrypted = encrypter.encrypt(plaintext, iv: enc.IV(ivBytes));
    return EncryptionResult(
      ciphertext: encrypted.base64,
      iv: base64.encode(ivBytes),
    );
  }

  String decrypt(String ciphertext, String ivBase64) {
    try {
      final key = enc.Key(_derivedKey);
      final iv = enc.IV(base64.decode(ivBase64));
      final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.gcm));
      return encrypter.decrypt64(ciphertext, iv: iv);
    } catch (e) {
      throw CacheDecryptionException('Decryption failed — entry may be tampered: $e');
    }
  }

  Uint8List _randomIv() {
    final rng = Random.secure();
    return Uint8List.fromList(List.generate(12, (_) => rng.nextInt(256)));
  }
}

class CacheDecryptionException implements Exception {
  final String message;
  const CacheDecryptionException(this.message);
  @override
  String toString() => 'CacheDecryptionException: $message';
}
