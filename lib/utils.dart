import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart';
import 'package:flutter/foundation.dart' hide Key;
import 'package:uuid/uuid.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/digests/sha256.dart';

/// Number of PBKDF2 iterations for key derivation (OWASP 2023 recommendation).
const PBKDF2_ITERATIONS = 600000;

/// Length of cryptographic salt in bytes.
const SALT_LENGTH = 16;

/// Length of derived key material in bytes (3 x 32-byte keys for triple encryption).
const KEY_MATERIAL_LENGTH = 96;

/// Length of initialization vector in bytes.
const IV_LENGTH = 16;

/// Generates a unique ID string using UUID v4.
String generateID() {
  var uuid = const Uuid();
  return uuid.v4();
}

/// Generates a cryptographically secure random salt of [SALT_LENGTH] bytes.
///
/// Uses [Random.secure] to produce unpredictable random bytes
/// suitable for use as a PBKDF2 salt.
Uint8List generateSalt() {
  final rng = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(SALT_LENGTH, (_) => rng.nextInt(256)),
  );
}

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

/// Derives key material from a [password] and [salt] using PBKDF2-HMAC-SHA256.
///
/// Returns [outputLength] bytes of derived key material.
/// The [iterations] parameter controls the computational cost
/// (defaults to [PBKDF2_ITERATIONS]).
Uint8List deriveKeyMaterial(
  String password,
  Uint8List salt, {
  int iterations = PBKDF2_ITERATIONS,
  int outputLength = KEY_MATERIAL_LENGTH,
}) {
  final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64));
  derivator.init(Pbkdf2Parameters(salt, iterations, outputLength));
  return derivator.process(Uint8List.fromList(utf8.encode(password)));
}

/// Runs [deriveKeyMaterial] in a background isolate to avoid blocking the UI.
///
/// Accepts the same parameters as [deriveKeyMaterial]. Use this from the main
/// isolate whenever PBKDF2 derivation would otherwise freeze the UI thread.
Future<Uint8List> deriveKeyMaterialAsync(
  String password,
  Uint8List salt, {
  int iterations = PBKDF2_ITERATIONS,
  int outputLength = KEY_MATERIAL_LENGTH,
}) {
  return compute(_deriveKeyMaterialIsolate, {
    'password': password,
    'salt': salt,
    'iterations': iterations,
    'outputLength': outputLength,
  });
}

/// Top-level function for [compute] — deserializes params and runs PBKDF2.
Uint8List _deriveKeyMaterialIsolate(Map<String, dynamic> params) {
  return deriveKeyMaterial(
    params['password'] as String,
    params['salt'] as Uint8List,
    iterations: params['iterations'] as int,
    outputLength: params['outputLength'] as int,
  );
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

/// Builds an AES key from a master password using MD5.
///
/// @deprecated Use [deriveKeyMaterial] with PBKDF2 instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use deriveKeyMaterial with PBKDF2 instead')
Key buildKeyLegacy(String masterPassword) {
  final mp = md5.convert(utf8.encode(masterPassword)).bytes;
  final mp32 = mp.sublist(0, 16) + mp.sublist(0, 16).reversed.toList();
  final b64 = base64.encode(mp32);

  return encrypt.Key.fromBase64(b64);
}

/// Builds an AES IV from a master password using MD5.
///
/// @deprecated Use [ivFromBytes] with PBKDF2-derived material instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use ivFromBytes with PBKDF2-derived material instead')
IV buildIVLegacy(String masterPassword) {
  final mp = md5.convert(utf8.encode(masterPassword)).bytes;
  final mp16 = mp.sublist(0, 16);
  final b64 = base64.encode(mp16);

  return encrypt.IV.fromBase64(b64);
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

/// Converts a [source] string to its MD5 hex digest.
String toMD5(String source) {
  return md5.convert(utf8.encode(source)).toString();
}

/// Hashes a sync password to a 64-character hex string using SHA-256.
///
/// This is used as the encryption key for sync backups on Google Drive and FTP.
String hashSyncPassword(String password) {
  return sha256.convert(utf8.encode(password)).toString();
}

/// Triple-encrypts [source] bytes using 3 keys derived from [keyMaterial]
/// with cryptographically random IVs.
///
/// The [keyMaterial] must be at least [KEY_MATERIAL_LENGTH] (96) bytes.
/// It is split into 3 x 32-byte keys. A random 16-byte IV is generated
/// for each encryption layer and prepended to the output.
///
/// Output format: `[iv1(16) | iv2(16) | iv3(16) | ciphertext]`
///
/// Throws [ArgumentError] if [keyMaterial] is shorter than 96 bytes.
List<int> encBytes3(List<int> source, Uint8List keyMaterial) {
  if (keyMaterial.length < KEY_MATERIAL_LENGTH) {
    throw ArgumentError('keyMaterial must be at least $KEY_MATERIAL_LENGTH bytes, got ${keyMaterial.length}');
  }

  final iv1 = generateIV();
  final iv2 = generateIV();
  final iv3 = generateIV();

  List<int> enc = encryptBytes(source, keyFromBytes(keyMaterial.sublist(0, 32)), ivFromBytes(iv1));
  enc = encryptBytes(enc, keyFromBytes(keyMaterial.sublist(32, 64)), ivFromBytes(iv2));
  enc = encryptBytes(enc, keyFromBytes(keyMaterial.sublist(64, 96)), ivFromBytes(iv3));

  return [...iv1, ...iv2, ...iv3, ...enc];
}

/// Triple-decrypts [source] bytes using 3 keys derived from [keyMaterial]
/// with IVs extracted from the data prefix.
///
/// The [keyMaterial] must be at least [KEY_MATERIAL_LENGTH] (96) bytes.
/// Expects input format: `[iv1(16) | iv2(16) | iv3(16) | ciphertext]`
/// Decryption is performed in reverse key order (key3 -> key2 -> key1).
///
/// Throws [ArgumentError] if [keyMaterial] is shorter than 96 bytes.
List<int> decBytes3(List<int> source, Uint8List keyMaterial) {
  if (keyMaterial.length < KEY_MATERIAL_LENGTH) {
    throw ArgumentError('keyMaterial must be at least $KEY_MATERIAL_LENGTH bytes, got ${keyMaterial.length}');
  }

  // Extract the 3 IVs from the first 48 bytes
  final iv1 = Uint8List.fromList(source.sublist(0, IV_LENGTH));
  final iv2 = Uint8List.fromList(source.sublist(IV_LENGTH, IV_LENGTH * 2));
  final iv3 = Uint8List.fromList(source.sublist(IV_LENGTH * 2, IV_LENGTH * 3));
  final ciphertext = source.sublist(IV_LENGTH * 3);

  List<int> dec = decryptBytes(ciphertext, keyFromBytes(keyMaterial.sublist(64, 96)), ivFromBytes(iv3));
  dec = decryptBytes(dec, keyFromBytes(keyMaterial.sublist(32, 64)), ivFromBytes(iv2));
  dec = decryptBytes(dec, keyFromBytes(keyMaterial.sublist(0, 32)), ivFromBytes(iv1));

  return dec;
}

// ===========================================================================
// Legacy functions — retained for migration from MD5-based key derivation
// ===========================================================================

/// Encrypts a [source] string using AES with an MD5-derived key from [masterPassword].
///
/// @deprecated Use [encryptString] with PBKDF2-derived key and IV instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use encryptString with PBKDF2-derived key and IV instead')
String encryptStringLegacy(String source, String masterPassword) {
  // ignore: deprecated_member_use_from_same_package
  final key = buildKeyLegacy(masterPassword);
  // ignore: deprecated_member_use_from_same_package
  final iv = buildIVLegacy(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypter.encrypt(source, iv: iv);

  return encrypted.base64;
}

/// Decrypts a Base64-encoded [source] string using AES with an MD5-derived key from [masterPassword].
///
/// @deprecated Use [decryptString] with PBKDF2-derived key and IV instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use decryptString with PBKDF2-derived key and IV instead')
String decryptStringLegacy(String source, String masterPassword) {
  // ignore: deprecated_member_use_from_same_package
  final key = buildKeyLegacy(masterPassword);
  // ignore: deprecated_member_use_from_same_package
  final iv = buildIVLegacy(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final decrypted = encrypter.decrypt64(source, iv: iv);

  return decrypted;
}

/// Encrypts [source] bytes using AES with an MD5-derived key from [masterPassword].
///
/// @deprecated Use [encryptBytes] with PBKDF2-derived key and IV instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use encryptBytes with PBKDF2-derived key and IV instead')
List<int> encryptBytesLegacy(List<int> source, String masterPassword) {
  // ignore: deprecated_member_use_from_same_package
  final key = buildKeyLegacy(masterPassword);
  // ignore: deprecated_member_use_from_same_package
  final iv = buildIVLegacy(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypter.encryptBytes(source, iv: iv);

  return encrypted.bytes;
}

/// Decrypts [source] bytes using AES with an MD5-derived key from [masterPassword].
///
/// @deprecated Use [decryptBytes] with PBKDF2-derived key and IV instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use decryptBytes with PBKDF2-derived key and IV instead')
List<int> decryptBytesLegacy(List<int> source, String masterPassword) {
  // ignore: deprecated_member_use_from_same_package
  final key = buildKeyLegacy(masterPassword);
  // ignore: deprecated_member_use_from_same_package
  final iv = buildIVLegacy(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypt.Encrypted(Uint8List.fromList(source));
  final decrypted = encrypter.decryptBytes(encrypted, iv: iv);

  return decrypted;
}

/// Triple-encrypts [source] bytes using MD5-derived keys from [password].
///
/// @deprecated Use [encBytes3] with PBKDF2-derived keyMaterial instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use encBytes3 with PBKDF2-derived keyMaterial instead')
List<int> encBytes3Legacy(List<int> source, String password) {
  String mp = toMD5(password);
  List<String> parts = [mp.substring(0, 8), mp.substring(8, 16), mp.substring(16, 32)];

  // ignore: deprecated_member_use_from_same_package
  List<int> enc = encryptBytesLegacy(source, parts[0]);
  // ignore: deprecated_member_use_from_same_package
  enc = encryptBytesLegacy(enc, parts[1]);
  // ignore: deprecated_member_use_from_same_package
  enc = encryptBytesLegacy(enc, parts[2]);

  return enc;
}

/// Triple-decrypts [source] bytes using MD5-derived keys from [password].
///
/// @deprecated Use [decBytes3] with PBKDF2-derived keyMaterial instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use decBytes3 with PBKDF2-derived keyMaterial instead')
List<int> decBytes3Legacy(List<int> source, String password) {
  String mp = toMD5(password);
  List<String> parts = [mp.substring(0, 8), mp.substring(8, 16), mp.substring(16, 32)];

  // ignore: deprecated_member_use_from_same_package
  List<int> dec = decryptBytesLegacy(source, parts[2]);
  // ignore: deprecated_member_use_from_same_package
  dec = decryptBytesLegacy(dec, parts[1]);
  // ignore: deprecated_member_use_from_same_package
  dec = decryptBytesLegacy(dec, parts[0]);

  return dec;
}
