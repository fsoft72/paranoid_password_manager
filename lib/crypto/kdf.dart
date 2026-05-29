// ignore_for_file: constant_identifier_names

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:pointycastle/api.dart' hide Digest;
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/digests/sha256.dart';

import 'constants.dart';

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

/// Top-level function for [compute] - deserializes params and runs PBKDF2.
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
/// - Each intermediate block sends a [double] (0.0-1.0) on [SendPort].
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
      sendPort.send(result); // final - sends the completed key
    }
  }
}

/// Progress record emitted by [deriveKeyMaterialWithProgress].
///
/// [progress] is 0.0-1.0. [key] is non-null only in the final event.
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

/// Fixed application-specific salt for the sync password KDF.
/// Must never change - altering this value invalidates all stored sync passwords.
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
