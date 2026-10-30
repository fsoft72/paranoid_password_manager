import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show Mac, SecretBox, SecretKeyData;
import 'package:cryptography/dart.dart' show DartAesGcm;
import 'package:encrypt/encrypt.dart' as encrypt;

import 'constants.dart';

/// AES-256-GCM implementation. The `encrypt` package (PointyCastle) produces
/// the same bytes, but its bit-by-bit GHASH is more than 10x slower: too slow
/// for a vault with thousands of entries.
final _AES_GCM = DartAesGcm.with256bits();

/// GCM authentication tag length in bytes.
// ignore: constant_identifier_names
const _GCM_TAG_LENGTH = 16;

/// Generates a cryptographically secure random IV of [IV_LENGTH] bytes.
///
/// Uses [Random.secure] to produce unpredictable random bytes
/// suitable for use as an AES initialization vector.
Uint8List generateIV() {
  final rng = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(IV_LENGTH, (_) => rng.nextInt(256)),
  );
}

/// Generates a cryptographically secure random GCM nonce of [GCM_NONCE_LENGTH] bytes.
///
/// Uses [Random.secure] to produce unpredictable random bytes
/// suitable for use as an AES-GCM nonce.
Uint8List generateNonce() {
  final rng = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(GCM_NONCE_LENGTH, (_) => rng.nextInt(256)),
  );
}

/// Wraps a [GCM_NONCE_LENGTH]-byte [Uint8List] as an [encrypt.IV] for GCM.
///
/// The [bytes] parameter must contain at least [GCM_NONCE_LENGTH] bytes.
encrypt.IV nonceFromBytes(Uint8List bytes) {
  return encrypt.IV(Uint8List.fromList(bytes.sublist(0, GCM_NONCE_LENGTH)));
}

/// Wraps a 32-byte [Uint8List] as an [encrypt.Key].
///
/// The [bytes] parameter must contain exactly 32 bytes (256-bit AES key).
encrypt.Key keyFromBytes(Uint8List bytes) {
  return encrypt.Key(bytes);
}

/// Wraps the first 16 bytes of a [Uint8List] as an [encrypt.IV].
///
/// The [bytes] parameter must contain at least 16 bytes.
encrypt.IV ivFromBytes(Uint8List bytes) {
  return encrypt.IV(Uint8List.fromList(bytes.sublist(0, 16)));
}

/// Encrypts a [source] string using AES with the given [key] and [iv].
///
/// Returns the encrypted data as a Base64-encoded string.
String encryptString(String source, encrypt.Key key, encrypt.IV iv) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypter.encrypt(source, iv: iv);

  return encrypted.base64;
}

/// Decrypts a Base64-encoded [source] string using AES with the given [key] and [iv].
///
/// Returns the original plaintext string.
String decryptString(String source, encrypt.Key key, encrypt.IV iv) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final decrypted = encrypter.decrypt64(source, iv: iv);

  return decrypted;
}

/// Encrypts a list of [source] bytes using AES with the given [key] and [iv].
///
/// Returns the encrypted data as a list of bytes.
List<int> encryptBytes(List<int> source, encrypt.Key key, encrypt.IV iv) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypter.encryptBytes(source, iv: iv);

  return encrypted.bytes;
}

/// Decrypts a list of [source] bytes using AES with the given [key] and [iv].
///
/// Returns the decrypted data as a list of bytes.
List<int> decryptBytes(List<int> source, encrypt.Key key, encrypt.IV iv) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypt.Encrypted(Uint8List.fromList(source));
  final decrypted = encrypter.decryptBytes(encrypted, iv: iv);

  return decrypted;
}

/// Encrypts a [source] string using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the encrypted data (ciphertext + 16-byte auth tag) as a Base64-encoded string.
/// The [nonce] must be 12 bytes.
String encryptStringGcm(String source, encrypt.Key key, encrypt.IV nonce) {
  return base64.encode(encryptBytesGcm(utf8.encode(source), key, nonce));
}

/// Decrypts a Base64-encoded [source] string using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the original plaintext string.
/// Throws [ArgumentError] if the authentication tag is invalid (tampered ciphertext or wrong key).
String decryptStringGcm(String source, encrypt.Key key, encrypt.IV nonce) {
  try {
    return utf8.decode(decryptBytesGcm(base64.decode(source), key, nonce));
  } on FormatException {
    throw ArgumentError('GCM authentication failed: ciphertext is tampered or key is wrong');
  }
}

/// Encrypts a list of [source] bytes using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the encrypted data (ciphertext + 16-byte auth tag) as a list of bytes.
/// The [nonce] must be 12 bytes.
List<int> encryptBytesGcm(List<int> source, encrypt.Key key, encrypt.IV nonce) {
  final box = _AES_GCM.encryptSync(source, secretKeyData: SecretKeyData(key.bytes), nonce: nonce.bytes);
  return box.concatenation(nonce: false);
}

/// Decrypts a list of [source] bytes using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the decrypted data as a list of bytes.
/// Throws [ArgumentError] if the authentication tag is invalid (tampered ciphertext or wrong key).
List<int> decryptBytesGcm(List<int> source, encrypt.Key key, encrypt.IV nonce) {
  if (source.length < _GCM_TAG_LENGTH) {
    throw ArgumentError('GCM authentication failed: ciphertext is tampered or key is wrong');
  }
  final tagStart = source.length - _GCM_TAG_LENGTH;
  final box = SecretBox(source.sublist(0, tagStart), nonce: nonce.bytes, mac: Mac(source.sublist(tagStart)));
  try {
    return _AES_GCM.decryptSync(box, secretKeyData: SecretKeyData(key.bytes));
  } catch (e) {
    throw ArgumentError('GCM authentication failed: ciphertext is tampered or key is wrong');
  }
}

/// Triple-encrypts [source] bytes using AES-256-GCM with 3 keys from [keyMaterial].
///
/// The [keyMaterial] must be at least [KEY_MATERIAL_LENGTH] (96) bytes.
/// It is split into 3 x 32-byte keys. A random 12-byte nonce is generated
/// for each encryption layer.
///
/// Output format: `[GCM_MAGIC(4) | n1(12) | n2(12) | n3(12) | ciphertext]`
///
/// Throws [ArgumentError] if [keyMaterial] is shorter than 96 bytes.
List<int> encBytes3(List<int> source, Uint8List keyMaterial) {
  if (keyMaterial.length < KEY_MATERIAL_LENGTH) {
    throw ArgumentError('keyMaterial must be at least $KEY_MATERIAL_LENGTH bytes, got ${keyMaterial.length}');
  }

  final n1 = generateNonce();
  final n2 = generateNonce();
  final n3 = generateNonce();

  List<int> enc = encryptBytesGcm(source, keyFromBytes(keyMaterial.sublist(0, 32)), nonceFromBytes(n1));
  enc = encryptBytesGcm(enc, keyFromBytes(keyMaterial.sublist(32, 64)), nonceFromBytes(n2));
  enc = encryptBytesGcm(enc, keyFromBytes(keyMaterial.sublist(64, 96)), nonceFromBytes(n3));

  return [...GCM_MAGIC, ...n1, ...n2, ...n3, ...enc];
}

/// Triple-decrypts [source] bytes using 3 keys derived from [keyMaterial].
///
/// Auto-detects format:
/// - First 4 bytes == GCM_MAGIC -> format 4 GCM (12-byte nonces at offset 4)
/// - Otherwise -> format 3 SIC (16-byte IVs at offset 0)
///
/// The [keyMaterial] must be at least [KEY_MATERIAL_LENGTH] (96) bytes.
/// Decryption is performed in reverse key order (key3 -> key2 -> key1).
///
/// Throws [ArgumentError] if [keyMaterial] is shorter than 96 bytes or
/// if GCM authentication fails.
List<int> decBytes3(List<int> source, Uint8List keyMaterial) {
  if (keyMaterial.length < KEY_MATERIAL_LENGTH) {
    throw ArgumentError('keyMaterial must be at least $KEY_MATERIAL_LENGTH bytes, got ${keyMaterial.length}');
  }

  // Check for GCM magic bytes
  if (source.length >= 4 &&
      source[0] == GCM_MAGIC[0] &&
      source[1] == GCM_MAGIC[1] &&
      source[2] == GCM_MAGIC[2] &&
      source[3] == GCM_MAGIC[3]) {
    // Format 4: GCM with 12-byte nonces
    final n1 = Uint8List.fromList(source.sublist(4, 4 + GCM_NONCE_LENGTH));
    final n2 = Uint8List.fromList(source.sublist(4 + GCM_NONCE_LENGTH, 4 + GCM_NONCE_LENGTH * 2));
    final n3 = Uint8List.fromList(source.sublist(4 + GCM_NONCE_LENGTH * 2, 4 + GCM_NONCE_LENGTH * 3));
    final ciphertext = source.sublist(4 + GCM_NONCE_LENGTH * 3);

    List<int> dec = decryptBytesGcm(ciphertext, keyFromBytes(keyMaterial.sublist(64, 96)), nonceFromBytes(n3));
    dec = decryptBytesGcm(dec, keyFromBytes(keyMaterial.sublist(32, 64)), nonceFromBytes(n2));
    dec = decryptBytesGcm(dec, keyFromBytes(keyMaterial.sublist(0, 32)), nonceFromBytes(n1));
    return dec;
  }

  // Format 3: SIC with 16-byte IVs (backward compatibility)
  return _decBytes3Sic(source, keyMaterial);
}

/// Decrypts format-3 SIC data: `[iv1(16) | iv2(16) | iv3(16) | ciphertext]`.
List<int> _decBytes3Sic(List<int> source, Uint8List keyMaterial) {
  final iv1 = Uint8List.fromList(source.sublist(0, IV_LENGTH));
  final iv2 = Uint8List.fromList(source.sublist(IV_LENGTH, IV_LENGTH * 2));
  final iv3 = Uint8List.fromList(source.sublist(IV_LENGTH * 2, IV_LENGTH * 3));
  final ciphertext = source.sublist(IV_LENGTH * 3);

  List<int> dec = decryptBytes(ciphertext, keyFromBytes(keyMaterial.sublist(64, 96)), ivFromBytes(iv3));
  dec = decryptBytes(dec, keyFromBytes(keyMaterial.sublist(32, 64)), ivFromBytes(iv2));
  dec = decryptBytes(dec, keyFromBytes(keyMaterial.sublist(0, 32)), ivFromBytes(iv1));

  return dec;
}
