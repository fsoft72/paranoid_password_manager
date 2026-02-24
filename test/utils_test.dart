import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/utils.dart';

void main() {
  group('generateSalt', () {
    test('returns SALT_LENGTH bytes', () {
      final salt = generateSalt();
      expect(salt.length, equals(SALT_LENGTH));
    });

    test('generates different salts on each call', () {
      final salt1 = generateSalt();
      final salt2 = generateSalt();
      expect(salt1, isNot(equals(salt2)));
    });
  });

  group('deriveKeyMaterial', () {
    test('returns KEY_MATERIAL_LENGTH bytes by default', () {
      final salt = generateSalt();
      final result = deriveKeyMaterial('testpassword', salt);
      expect(result.length, equals(KEY_MATERIAL_LENGTH));
    });

    test('same password + salt produces same output (deterministic)', () {
      final salt = generateSalt();
      final r1 = deriveKeyMaterial('testpassword', salt);
      final r2 = deriveKeyMaterial('testpassword', salt);
      expect(r1, equals(r2));
    });

    test('different salt produces different output', () {
      final salt1 = generateSalt();
      final salt2 = generateSalt();
      final r1 = deriveKeyMaterial('testpassword', salt1);
      final r2 = deriveKeyMaterial('testpassword', salt2);
      expect(r1, isNot(equals(r2)));
    });

    test('different password produces different output', () {
      final salt = generateSalt();
      final r1 = deriveKeyMaterial('password1', salt);
      final r2 = deriveKeyMaterial('password2', salt);
      expect(r1, isNot(equals(r2)));
    });

    test('custom output length', () {
      final salt = generateSalt();
      final result = deriveKeyMaterial('test', salt, outputLength: 32);
      expect(result.length, equals(32));
    });

    // Use low iterations for speed in tests
    test('respects custom iteration count', () {
      final salt = generateSalt();
      final r1 = deriveKeyMaterial('test', salt, iterations: 1);
      final r2 = deriveKeyMaterial('test', salt, iterations: 2);
      expect(r1, isNot(equals(r2)));
    });
  });

  group('encryptString / decryptString round-trip', () {
    test('encrypts and decrypts correctly with derived key', () {
      final salt = generateSalt();
      // Use low iterations for test speed
      final km = deriveKeyMaterial('password', salt, iterations: 1000);
      final key = keyFromBytes(km.sublist(0, 32));
      final iv = ivFromBytes(km.sublist(0, 16));

      final cipher = encryptString('hello world', key, iv);
      expect(cipher, isNot(equals('hello world')));
      final plain = decryptString(cipher, key, iv);
      expect(plain, equals('hello world'));
    });

    test('different keys produce different ciphertext', () {
      final salt1 = generateSalt();
      final salt2 = generateSalt();
      final km1 = deriveKeyMaterial('password', salt1, iterations: 1000);
      final km2 = deriveKeyMaterial('password', salt2, iterations: 1000);

      final key1 = keyFromBytes(km1.sublist(0, 32));
      final iv1 = ivFromBytes(km1.sublist(0, 16));
      final key2 = keyFromBytes(km2.sublist(0, 32));
      final iv2 = ivFromBytes(km2.sublist(0, 16));

      final cipher1 = encryptString('hello', key1, iv1);
      final cipher2 = encryptString('hello', key2, iv2);
      expect(cipher1, isNot(equals(cipher2)));
    });
  });

  group('encryptBytes / decryptBytes round-trip', () {
    test('round-trip with derived key', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('password', salt, iterations: 1000);
      final key = keyFromBytes(km.sublist(0, 32));
      final iv = ivFromBytes(km.sublist(0, 16));

      final source = utf8.encode('byte data for testing');
      final encrypted = encryptBytes(source, key, iv);
      final decrypted = decryptBytes(encrypted, key, iv);
      expect(decrypted, equals(source));
    });
  });

  group('encBytes3 / decBytes3', () {
    test('round-trip with 96-byte key material', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('secret data for triple encryption testing');
      final encrypted = encBytes3(source, km);
      final decrypted = decBytes3(encrypted, km);
      expect(decrypted, equals(source));
    });

    test('throws ArgumentError on short key material', () {
      expect(
        () => encBytes3([1, 2, 3], Uint8List(32)),
        throwsArgumentError,
      );
      expect(
        () => decBytes3([1, 2, 3], Uint8List(32)),
        throwsArgumentError,
      );
    });

    test('encrypting same data twice produces different ciphertext', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('identical data');
      final enc1 = encBytes3(source, km);
      final enc2 = encBytes3(source, km);
      expect(enc1, isNot(equals(enc2)));
    });

    test('output has 48-byte IV prefix', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('test data');
      final encrypted = encBytes3(source, km);

      // Encrypted output must be at least 48 bytes longer than a zero-IV encryption
      expect(encrypted.length, greaterThan(48));

      // Decrypt should still produce original data
      final decrypted = decBytes3(encrypted, km);
      expect(decrypted, equals(source));
    });

    test('first 48 bytes contain 3 distinct IVs', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('test data');
      final encrypted = encBytes3(source, km);

      final iv1 = encrypted.sublist(0, 16);
      final iv2 = encrypted.sublist(16, 32);
      final iv3 = encrypted.sublist(32, 48);

      // IVs should be different from each other (cryptographically random)
      expect(iv1, isNot(equals(iv2)));
      expect(iv2, isNot(equals(iv3)));
      expect(iv1, isNot(equals(iv3)));
    });
  });

  group('legacy functions', () {
    test('legacy string encrypt/decrypt round-trip', () {
      // ignore: deprecated_member_use
      final cipher = encryptStringLegacy('test data', 'mypassword');
      // ignore: deprecated_member_use
      final plain = decryptStringLegacy(cipher, 'mypassword');
      expect(plain, equals('test data'));
    });

    test('legacy bytes triple encrypt/decrypt round-trip', () {
      final source = utf8.encode('legacy byte data');
      // ignore: deprecated_member_use
      final enc = encBytes3Legacy(source, 'pass');
      // ignore: deprecated_member_use
      final dec = decBytes3Legacy(enc, 'pass');
      expect(dec, equals(source));
    });

    test('new and legacy produce different output (different KDF)', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('password', salt, iterations: 1000);
      final key = keyFromBytes(km.sublist(0, 32));
      final iv = ivFromBytes(km.sublist(0, 16));

      final newCipher = encryptString('hello', key, iv);
      // ignore: deprecated_member_use
      final legacyCipher = encryptStringLegacy('hello', 'password');
      expect(newCipher, isNot(equals(legacyCipher)));
    });
  });
}
