// Faithful copy of the pure-Dart crypto in lib/utils.dart and lib/models/vault.dart
// of the Flutter app (without Flutter/GetX dependencies).
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:encrypt/encrypt.dart' show AESMode;
import 'package:pointycastle/api.dart' hide Digest;
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/digests/sha256.dart';

const PBKDF2_ITERATIONS = 210000;
const SALT_LENGTH = 16;
const KEY_MATERIAL_LENGTH = 96;
const GCM_NONCE_LENGTH = 12;
const GCM_MAGIC = [0x47, 0x43, 0x4D, 0x00];
const KDF_PBKDF2_HKDF = 'pbkdf2_hkdf';
const HKDF_INFO = 'paranoid_v2_key_material';
const ENC_CHECK_PLAINTEXT = 'paranoid_enc_check_v4';
const SYNC_KDF_SALT = 'paranoid_sync_v1_kdf_salt';

Uint8List randomBytes(int n) {
  final rng = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => rng.nextInt(256)));
}

Uint8List deriveKeyMaterial(String password, Uint8List salt,
    {int iterations = PBKDF2_ITERATIONS, int outputLength = KEY_MATERIAL_LENGTH}) {
  final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64));
  derivator.init(Pbkdf2Parameters(salt, iterations, outputLength));
  return derivator.process(Uint8List.fromList(utf8.encode(password)));
}

Uint8List hkdfExpand(Uint8List prk, List<int> info, int length) {
  const hashLen = 32;
  final n = (length + hashLen - 1) ~/ hashLen;
  final okm = BytesBuilder();
  var t = <int>[];
  for (var i = 1; i <= n; i++) {
    final hmac = Hmac(sha256, prk);
    t = hmac.convert([...t, ...info, i]).bytes;
    okm.add(t);
  }
  return Uint8List.fromList(okm.toBytes().sublist(0, length));
}

Uint8List deriveV2(String password, Uint8List salt, int iterations) {
  final prk = deriveKeyMaterial(password, salt, iterations: iterations, outputLength: 32);
  return hkdfExpand(prk, utf8.encode(HKDF_INFO), KEY_MATERIAL_LENGTH);
}

encrypt.Key _k(Uint8List b) => encrypt.Key(b);
encrypt.IV _n(Uint8List b) => encrypt.IV(Uint8List.fromList(b.sublist(0, GCM_NONCE_LENGTH)));

String encryptStringGcm(String source, encrypt.Key key, encrypt.IV nonce) {
  final e = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  return e.encrypt(source, iv: nonce).base64;
}

String decryptStringGcm(String source, encrypt.Key key, encrypt.IV nonce) {
  final e = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  return e.decrypt64(source, iv: nonce);
}

List<int> encryptBytesGcm(List<int> source, encrypt.Key key, encrypt.IV nonce) {
  final e = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  return e.encryptBytes(source, iv: nonce).bytes;
}

List<int> decryptBytesGcm(List<int> source, encrypt.Key key, encrypt.IV nonce) {
  final e = encrypt.Encrypter(encrypt.AES(key, mode: AESMode.gcm));
  return e.decryptBytes(encrypt.Encrypted(Uint8List.fromList(source)), iv: nonce);
}

String enc3(String source, Uint8List km) {
  final n1 = randomBytes(12), n2 = randomBytes(12), n3 = randomBytes(12);
  String enc = encryptStringGcm(source, _k(km.sublist(0, 32)), _n(n1));
  enc = encryptStringGcm(enc, _k(km.sublist(32, 64)), _n(n2));
  enc = encryptStringGcm(enc, _k(km.sublist(64, 96)), _n(n3));
  return 'gcm:${base64.encode(Uint8List.fromList([...n1, ...n2, ...n3]))}:$enc';
}

String dec3(String source, Uint8List km) {
  final after = source.substring(4);
  final idx = after.indexOf(':');
  final nb = base64.decode(after.substring(0, idx));
  final ct = after.substring(idx + 1);
  final n1 = _n(Uint8List.fromList(nb.sublist(0, 12)));
  final n2 = _n(Uint8List.fromList(nb.sublist(12, 24)));
  final n3 = _n(Uint8List.fromList(nb.sublist(24, 36)));
  String dec = decryptStringGcm(ct, _k(km.sublist(64, 96)), n3);
  dec = decryptStringGcm(dec, _k(km.sublist(32, 64)), n2);
  return decryptStringGcm(dec, _k(km.sublist(0, 32)), n1);
}

List<int> encBytes3(List<int> source, Uint8List km) {
  final n1 = randomBytes(12), n2 = randomBytes(12), n3 = randomBytes(12);
  List<int> enc = encryptBytesGcm(source, _k(km.sublist(0, 32)), _n(n1));
  enc = encryptBytesGcm(enc, _k(km.sublist(32, 64)), _n(n2));
  enc = encryptBytesGcm(enc, _k(km.sublist(64, 96)), _n(n3));
  return [...GCM_MAGIC, ...n1, ...n2, ...n3, ...enc];
}

List<int> decBytes3(List<int> source, Uint8List km) {
  final n1 = Uint8List.fromList(source.sublist(4, 16));
  final n2 = Uint8List.fromList(source.sublist(16, 28));
  final n3 = Uint8List.fromList(source.sublist(28, 40));
  final ct = source.sublist(40);
  List<int> dec = decryptBytesGcm(ct, _k(km.sublist(64, 96)), _n(n3));
  dec = decryptBytesGcm(dec, _k(km.sublist(32, 64)), _n(n2));
  return decryptBytesGcm(dec, _k(km.sublist(0, 32)), _n(n1));
}

String mkEncCheck(Uint8List km) {
  final nonce = randomBytes(12);
  final ct = encryptStringGcm(ENC_CHECK_PLAINTEXT, _k(km.sublist(0, 32)), _n(nonce));
  return 'gcm:${base64.encode(nonce)}:$ct';
}

bool verifyEncCheck(String enc, Uint8List km) {
  if (!enc.startsWith('gcm:')) return false;
  try {
    final parts = enc.split(':');
    final nonce = base64.decode(parts[1]);
    final pt = decryptStringGcm(parts.sublist(2).join(':'), _k(km.sublist(0, 32)),
        _n(Uint8List.fromList(nonce)));
    return pt == ENC_CHECK_PLAINTEXT;
  } catch (_) {
    return false;
  }
}

/// Same as hashSyncPassword() in utils.dart.
String hashSyncPassword(String password) {
  final salt = Uint8List.fromList(utf8.encode(SYNC_KDF_SALT));
  return base64.encode(deriveKeyMaterial(password, salt));
}

/// Same as the key derivation in SyncEngine.performSync().
Uint8List syncKeyMaterial(String syncHash) {
  final salt = Uint8List.fromList(utf8.encode(syncHash.substring(0, SALT_LENGTH)));
  return deriveKeyMaterial(syncHash, salt);
}
