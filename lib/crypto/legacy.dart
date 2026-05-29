import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart';
import 'package:encrypt/encrypt.dart' as encrypt;

// ===========================================================================
// Legacy functions - retained for migration from MD5-based key derivation.
//
// This whole file is scheduled for deletion at the 3.0.0 legacy-decrypt
// sunset (see MIN_SUPPORTED_VAULT_FORMAT / LEGACY_DECRYPT_SUNSET_VERSION in
// lib/models/vault.dart), together with the format-1/2/3 branches in Vault.
// ===========================================================================

/// Converts a [source] string to its MD5 hex digest.
String toMD5(String source) {
  return md5.convert(utf8.encode(source)).toString();
}

/// Builds an AES key from a master password using MD5.
///
/// @deprecated Use deriveKeyMaterial with PBKDF2 instead.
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
/// @deprecated Use ivFromBytes with PBKDF2-derived material instead.
/// This function is retained only for legacy data migration.
@Deprecated('Use ivFromBytes with PBKDF2-derived material instead')
IV buildIVLegacy(String masterPassword) {
  final mp = md5.convert(utf8.encode(masterPassword)).bytes;
  final mp16 = mp.sublist(0, 16);
  final b64 = base64.encode(mp16);

  return encrypt.IV.fromBase64(b64);
}

/// Encrypts a [source] string using AES with an MD5-derived key from [masterPassword].
///
/// @deprecated Use encryptString with PBKDF2-derived key and IV instead.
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
/// @deprecated Use decryptString with PBKDF2-derived key and IV instead.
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
/// @deprecated Use encryptBytes with PBKDF2-derived key and IV instead.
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
/// @deprecated Use decryptBytes with PBKDF2-derived key and IV instead.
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
/// @deprecated Use encBytes3 with PBKDF2-derived keyMaterial instead.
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
/// @deprecated Use decBytes3 with PBKDF2-derived keyMaterial instead.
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
