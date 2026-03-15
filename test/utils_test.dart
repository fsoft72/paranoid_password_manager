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

  group('GCM string encrypt/decrypt', () {
    test('round-trip with derived key', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('password', salt, iterations: 1000);
      final key = keyFromBytes(km.sublist(0, 32));
      final nonce = generateNonce();

      final cipher = encryptStringGcm('hello world', key, nonceFromBytes(nonce));
      expect(cipher, isNot(equals('hello world')));
      final plain = decryptStringGcm(cipher, key, nonceFromBytes(nonce));
      expect(plain, equals('hello world'));
    });

    test('fails with wrong key', () {
      final salt1 = generateSalt();
      final salt2 = generateSalt();
      final km1 = deriveKeyMaterial('password', salt1, iterations: 1000);
      final km2 = deriveKeyMaterial('password', salt2, iterations: 1000);
      final key1 = keyFromBytes(km1.sublist(0, 32));
      final key2 = keyFromBytes(km2.sublist(0, 32));
      final nonce = generateNonce();

      final cipher = encryptStringGcm('secret', key1, nonceFromBytes(nonce));
      expect(
        () => decryptStringGcm(cipher, key2, nonceFromBytes(nonce)),
        throwsArgumentError,
      );
    });

    test('detects tampered ciphertext', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('password', salt, iterations: 1000);
      final key = keyFromBytes(km.sublist(0, 32));
      final nonce = generateNonce();

      final cipher = encryptStringGcm('secret data', key, nonceFromBytes(nonce));
      // Decode base64, flip a bit, re-encode
      final bytes = base64.decode(cipher);
      bytes[0] ^= 0xFF;
      final tampered = base64.encode(bytes);

      expect(
        () => decryptStringGcm(tampered, key, nonceFromBytes(nonce)),
        throwsArgumentError,
      );
    });
  });

  group('GCM bytes encrypt/decrypt', () {
    test('round-trip with derived key', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('password', salt, iterations: 1000);
      final key = keyFromBytes(km.sublist(0, 32));
      final nonce = generateNonce();

      final source = utf8.encode('byte data for GCM testing');
      final encrypted = encryptBytesGcm(source, key, nonceFromBytes(nonce));
      final decrypted = decryptBytesGcm(encrypted, key, nonceFromBytes(nonce));
      expect(decrypted, equals(source));
    });

    test('fails with wrong key', () {
      final salt1 = generateSalt();
      final salt2 = generateSalt();
      final km1 = deriveKeyMaterial('password', salt1, iterations: 1000);
      final km2 = deriveKeyMaterial('password', salt2, iterations: 1000);
      final key1 = keyFromBytes(km1.sublist(0, 32));
      final key2 = keyFromBytes(km2.sublist(0, 32));
      final nonce = generateNonce();

      final source = utf8.encode('secret bytes');
      final encrypted = encryptBytesGcm(source, key1, nonceFromBytes(nonce));
      expect(
        () => decryptBytesGcm(encrypted, key2, nonceFromBytes(nonce)),
        throwsArgumentError,
      );
    });

    test('detects tampered ciphertext (bit-flip)', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('password', salt, iterations: 1000);
      final key = keyFromBytes(km.sublist(0, 32));
      final nonce = generateNonce();

      final source = utf8.encode('integrity test data');
      final encrypted = encryptBytesGcm(source, key, nonceFromBytes(nonce));
      // Flip a bit in the ciphertext
      encrypted[0] ^= 0xFF;

      expect(
        () => decryptBytesGcm(encrypted, key, nonceFromBytes(nonce)),
        throwsArgumentError,
      );
    });
  });

  group('encBytes3 / decBytes3 (GCM)', () {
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

    test('output starts with GCM magic bytes', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('test data');
      final encrypted = encBytes3(source, km);

      expect(encrypted[0], equals(0x47)); // 'G'
      expect(encrypted[1], equals(0x43)); // 'C'
      expect(encrypted[2], equals(0x4D)); // 'M'
      expect(encrypted[3], equals(0x00)); // '\0'
    });

    test('output has 40-byte header (4 magic + 36 nonces)', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('test data');
      final encrypted = encBytes3(source, km);

      // Header: 4 magic + 3 * 12 nonces = 40 bytes
      expect(encrypted.length, greaterThan(40));

      // Decrypt should still produce original data
      final decrypted = decBytes3(encrypted, km);
      expect(decrypted, equals(source));
    });

    test('3 nonces in header are distinct', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('test data');
      final encrypted = encBytes3(source, km);

      final n1 = encrypted.sublist(4, 4 + 12);
      final n2 = encrypted.sublist(4 + 12, 4 + 24);
      final n3 = encrypted.sublist(4 + 24, 4 + 36);

      expect(n1, isNot(equals(n2)));
      expect(n2, isNot(equals(n3)));
      expect(n1, isNot(equals(n3)));
    });

    test('decryption fails with wrong key material', () {
      final salt1 = generateSalt();
      final salt2 = generateSalt();
      final km1 = deriveKeyMaterial('password1', salt1, iterations: 1000);
      final km2 = deriveKeyMaterial('password2', salt2, iterations: 1000);

      final source = utf8.encode('sensitive data');
      final encrypted = encBytes3(source, km1);

      expect(
        () => decBytes3(encrypted, km2),
        throwsArgumentError,
      );
    });

    test('detects tampered ciphertext', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      final source = utf8.encode('tamper test data');
      final encrypted = encBytes3(source, km);

      // Flip a bit in the ciphertext portion (after the 40-byte header)
      encrypted[42] ^= 0xFF;

      expect(
        () => decBytes3(encrypted, km),
        throwsArgumentError,
      );
    });
  });

  group('encBytes3 / decBytes3 backward compatibility', () {
    test('format-3 SIC data still decryptable by new decBytes3', () {
      final salt = generateSalt();
      final km = deriveKeyMaterial('mypassword', salt, iterations: 1000);

      // Manually create format-3 SIC data: [iv1(16)|iv2(16)|iv3(16)|ciphertext]
      final iv1 = generateIV();
      final iv2 = generateIV();
      final iv3 = generateIV();

      final source = utf8.encode('legacy format 3 data');
      List<int> enc = encryptBytes(source, keyFromBytes(km.sublist(0, 32)), ivFromBytes(iv1));
      enc = encryptBytes(enc, keyFromBytes(km.sublist(32, 64)), ivFromBytes(iv2));
      enc = encryptBytes(enc, keyFromBytes(km.sublist(64, 96)), ivFromBytes(iv3));

      final sicData = [...iv1, ...iv2, ...iv3, ...enc];

      // New decBytes3 should detect this as SIC format and decrypt correctly
      final decrypted = decBytes3(sicData, km);
      expect(decrypted, equals(source));
    });
  });

  group('hkdfExpand', () {
    test('produces KEY_MATERIAL_LENGTH bytes from 32-byte PRK', () {
      final salt = generateSalt();
      final prk = deriveKeyMaterial('password', salt, iterations: 1000, outputLength: 32);
      final expanded = hkdfExpand(prk, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);
      expect(expanded.length, equals(KEY_MATERIAL_LENGTH));
    });

    test('is deterministic for same inputs', () {
      final salt = generateSalt();
      final prk = deriveKeyMaterial('password', salt, iterations: 1000, outputLength: 32);
      final r1 = hkdfExpand(prk, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);
      final r2 = hkdfExpand(prk, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);
      expect(r1, equals(r2));
    });

    test('different info produces different output', () {
      final salt = generateSalt();
      final prk = deriveKeyMaterial('password', salt, iterations: 1000, outputLength: 32);
      final r1 = hkdfExpand(prk, utf8.encode('info_a'), KEY_MATERIAL_LENGTH);
      final r2 = hkdfExpand(prk, utf8.encode('info_b'), KEY_MATERIAL_LENGTH);
      expect(r1, isNot(equals(r2)));
    });

    test('different PRK produces different output', () {
      final prk1 = deriveKeyMaterial('pass1', generateSalt(), iterations: 1000, outputLength: 32);
      final prk2 = deriveKeyMaterial('pass2', generateSalt(), iterations: 1000, outputLength: 32);
      final r1 = hkdfExpand(prk1, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);
      final r2 = hkdfExpand(prk2, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);
      expect(r1, isNot(equals(r2)));
    });

    test('v2 KDF key material works with triple encryption', () {
      final salt = generateSalt();
      final prk = deriveKeyMaterial('password', salt, iterations: 1000, outputLength: 32);
      final km = hkdfExpand(prk, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);

      final source = utf8.encode('triple encryption with HKDF key');
      final encrypted = encBytes3(source, km);
      final decrypted = decBytes3(encrypted, km);
      expect(decrypted, equals(source));
    });

    test('v2 KDF produces different key material than direct PBKDF2', () {
      final salt = generateSalt();
      // Legacy: 96 bytes directly from PBKDF2
      final legacyKm = deriveKeyMaterial('password', salt, iterations: 1000, outputLength: KEY_MATERIAL_LENGTH);
      // V2: 32 bytes from PBKDF2 + HKDF-Expand
      final prk = deriveKeyMaterial('password', salt, iterations: 1000, outputLength: 32);
      final v2Km = hkdfExpand(prk, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);
      expect(v2Km, isNot(equals(legacyKm)));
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
