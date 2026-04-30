import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart';
import 'package:flutter/foundation.dart' hide Key;
import 'package:uuid/uuid.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:pointycastle/api.dart' hide Digest;
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/digests/sha256.dart';

/// Number of PBKDF2 iterations for key derivation.
/// OWASP 2023 recommendation for PBKDF2-HMAC-SHA256 is 210,000.
const PBKDF2_ITERATIONS = 210000;

/// Length of cryptographic salt in bytes.
const SALT_LENGTH = 16;

/// Length of derived key material in bytes (3 x 32-byte keys for triple encryption).
const KEY_MATERIAL_LENGTH = 96;

/// Length of initialization vector in bytes.
const IV_LENGTH = 16;

/// Length of GCM nonce in bytes (96-bit, per NIST SP 800-38D).
const GCM_NONCE_LENGTH = 12;

/// AES-256 key size in bytes.
const AES_KEY_SIZE_BYTES = 32;

/// Magic bytes identifying GCM-encrypted data: ASCII "GCM\0".
const GCM_MAGIC = [0x47, 0x43, 0x4D, 0x00];

/// KDF scheme identifier for the v2 key derivation: PBKDF2 (32 bytes) + HKDF-Expand.
///
/// Stored in `vault.meta` so the app knows which derivation path to use.
/// Vaults without this field use the legacy scheme (96-byte direct PBKDF2).
const KDF_PBKDF2_HKDF = 'pbkdf2_hkdf';

/// HKDF-Expand context string for v2 key derivation.
///
/// This value is baked into every v2-derived key — changing it would
/// invalidate all vaults saved with the v2 scheme.
const HKDF_INFO = 'paranoid_v2_key_material';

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

// ---------------------------------------------------------------------------
// Block-level PBKDF2 with progress reporting
// ---------------------------------------------------------------------------

/// SHA-256 digest output size in bytes.
const _SHA256_SIZE = 32;

/// Computes one 32-byte PBKDF2-HMAC-SHA256 block (RFC 2898 §5.2).
///
/// [blockIndex] is 1-based. Each block is independent, enabling per-block
/// progress reporting without redundant recomputation.
Uint8List _pbkdf2Block(String password, Uint8List salt, int iterations, int blockIndex) {
  final keyBytes = Uint8List.fromList(utf8.encode(password));

  // Append big-endian block index to salt: S || INT(i)
  final saltBlock = Uint8List(salt.length + 4);
  saltBlock.setRange(0, salt.length, salt);
  saltBlock[salt.length + 0] = (blockIndex >> 24) & 0xFF;
  saltBlock[salt.length + 1] = (blockIndex >> 16) & 0xFF;
  saltBlock[salt.length + 2] = (blockIndex >> 8) & 0xFF;
  saltBlock[salt.length + 3] = blockIndex & 0xFF;

  // U_1 = HMAC(password, salt || INT(i))
  final hmac = HMac(SHA256Digest(), 64)..init(KeyParameter(keyBytes));
  hmac.update(saltBlock, 0, saltBlock.length);
  final u = Uint8List(_SHA256_SIZE);
  hmac.doFinal(u, 0);

  final xor = Uint8List.fromList(u);

  // U_n = HMAC(password, U_{n-1});  xor all U values
  for (int i = 1; i < iterations; i++) {
    hmac.update(u, 0, u.length);
    hmac.doFinal(u, 0);
    for (int j = 0; j < _SHA256_SIZE; j++) {
      xor[j] ^= u[j];
    }
  }

  return xor;
}

/// Top-level isolate entry point used by [deriveKeyMaterialWithProgress].
///
/// Computes PBKDF2 one 32-byte block at a time and sends progress updates:
/// - Each intermediate block sends a [double] (0.0–1.0) on [SendPort].
/// - After the last block the final [Uint8List] key is sent.
void _deriveKeyMaterialProgressIsolate(Map<String, dynamic> params) {
  final password = params['password'] as String;
  final salt = params['salt'] as Uint8List;
  final iterations = params['iterations'] as int;
  final outputLength = params['outputLength'] as int;
  final sendPort = params['sendPort'] as SendPort;

  const blockSize = _SHA256_SIZE;
  final numBlocks = (outputLength + blockSize - 1) ~/ blockSize;
  final result = Uint8List(outputLength);

  for (int i = 0; i < numBlocks; i++) {
    final blockBytes = _pbkdf2Block(password, salt, iterations, i + 1);
    final start = i * blockSize;
    final end = min(start + blockSize, outputLength);
    result.setRange(start, end, blockBytes.sublist(0, end - start));

    final progress = (i + 1) / numBlocks;
    if (i < numBlocks - 1) {
      sendPort.send(progress); // intermediate progress
    } else {
      sendPort.send(result); // final — sends the completed key
    }
  }
}

/// Progress record emitted by [deriveKeyMaterialWithProgress].
///
/// [progress] is 0.0–1.0. [key] is non-null only in the final event.
typedef KdfProgressEvent = ({double progress, Uint8List? key});

/// Derives key material block-by-block in a background isolate, streaming
/// progress updates so the UI can show a real progress indicator.
///
/// Emits one [KdfProgressEvent] per PBKDF2 block (3 events for 96-byte output).
/// The final event has [KdfProgressEvent.key] set to the completed key material.
Stream<KdfProgressEvent> deriveKeyMaterialWithProgress(
  String password,
  Uint8List salt, {
  int iterations = PBKDF2_ITERATIONS,
  int outputLength = KEY_MATERIAL_LENGTH,
}) async* {
  final receivePort = ReceivePort();
  await Isolate.spawn(
    _deriveKeyMaterialProgressIsolate,
    {
      'password': password,
      'salt': salt,
      'iterations': iterations,
      'outputLength': outputLength,
      'sendPort': receivePort.sendPort,
    },
  );

  await for (final message in receivePort) {
    if (message is Uint8List) {
      yield (progress: 1.0, key: message);
      receivePort.close();
      break;
    } else if (message is double) {
      yield (progress: message, key: null);
    }
  }
}

/// HKDF-Expand (RFC 5869 §2.3) using HMAC-SHA256.
///
/// Expands a pseudorandom key [prk] into [length] bytes of key material
/// using the given [info] context bytes. The [prk] should be at least
/// 32 bytes (e.g. a single PBKDF2-HMAC-SHA256 block).
///
/// Used in the v2 KDF scheme to efficiently derive 96 bytes of triple-key
/// material from a single 32-byte PBKDF2 output, cutting KDF time by 3x.
Uint8List hkdfExpand(Uint8List prk, List<int> info, int length) {
  const hashLen = _SHA256_SIZE;
  final n = (length + hashLen - 1) ~/ hashLen;
  if (n > 255) throw ArgumentError('HKDF-Expand: requested length too large');

  final okm = BytesBuilder();
  var t = <int>[];

  for (var i = 1; i <= n; i++) {
    final hmac = Hmac(sha256, prk);
    t = hmac.convert([...t, ...info, i]).bytes;
    okm.add(t);
  }

  return Uint8List.fromList(okm.toBytes().sublist(0, length));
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

/// Encrypts a [source] string using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the encrypted data (ciphertext + 16-byte auth tag) as a Base64-encoded string.
/// The [nonce] must be 12 bytes.
String encryptStringGcm(String source, encrypt.Key key, encrypt.IV nonce) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  final encrypted = encrypter.encrypt(source, iv: nonce);
  return encrypted.base64;
}

/// Decrypts a Base64-encoded [source] string using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the original plaintext string.
/// Throws [ArgumentError] if the authentication tag is invalid (tampered ciphertext or wrong key).
String decryptStringGcm(String source, encrypt.Key key, encrypt.IV nonce) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  try {
    return encrypter.decrypt64(source, iv: nonce);
  } catch (e) {
    throw ArgumentError('GCM authentication failed: ciphertext is tampered or key is wrong');
  }
}

/// Encrypts a list of [source] bytes using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the encrypted data (ciphertext + 16-byte auth tag) as a list of bytes.
/// The [nonce] must be 12 bytes.
List<int> encryptBytesGcm(List<int> source, encrypt.Key key, encrypt.IV nonce) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  final encrypted = encrypter.encryptBytes(source, iv: nonce);
  return encrypted.bytes;
}

/// Decrypts a list of [source] bytes using AES-256-GCM with the given [key] and [nonce].
///
/// Returns the decrypted data as a list of bytes.
/// Throws [ArgumentError] if the authentication tag is invalid (tampered ciphertext or wrong key).
List<int> decryptBytesGcm(List<int> source, encrypt.Key key, encrypt.IV nonce) {
  final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  final encrypted = encrypt.Encrypted(Uint8List.fromList(source));
  try {
    return encrypter.decryptBytes(encrypted, iv: nonce);
  } catch (e) {
    throw ArgumentError('GCM authentication failed: ciphertext is tampered or key is wrong');
  }
}

/// Converts a [source] string to its MD5 hex digest.
String toMD5(String source) {
  return md5.convert(utf8.encode(source)).toString();
}

/// Fixed application-specific salt for the sync password KDF.
/// Must never change — altering this value invalidates all stored sync passwords.
const _SYNC_KDF_SALT = 'paranoid_sync_v1_kdf_salt';

/// Derives a sync password token using PBKDF2-HMAC-SHA256.
///
/// Uses a fixed application-specific salt so both devices can reproduce the
/// same token from the same password (required for cross-device sync).
/// Returns a base64-encoded string of [KEY_MATERIAL_LENGTH] bytes.
///
/// Parameters:
///   - [password]: the raw sync password entered by the user.
Future<String> hashSyncPassword(String password) async {
  final salt = Uint8List.fromList(utf8.encode(_SYNC_KDF_SALT));
  final keyMaterial = await deriveKeyMaterialAsync(password, salt);
  return base64.encode(keyMaterial);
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
/// - First 4 bytes == GCM_MAGIC → format 4 GCM (12-byte nonces at offset 4)
/// - Otherwise → format 3 SIC (16-byte IVs at offset 0)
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
