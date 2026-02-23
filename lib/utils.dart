import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart';
import 'package:uuid/uuid.dart';
import 'package:encrypt/encrypt.dart' as encrypt;

// this function returns a unique string of 32 characters
String generateID() {
  var uuid = const Uuid();
  return uuid.v4();
}

Key buildKey(String masterPassword) {
  // use masterPassword to generate Key
  // convert masterPassword into md5 hash
  // convert md5 hash into 32 bytes
  final mp = md5.convert(utf8.encode(masterPassword)).bytes;
  final mp32 = mp.sublist(0, 16) + mp.sublist(0, 16).reversed.toList();
  final b64 = base64.encode(mp32);

  return encrypt.Key.fromBase64(b64);
}

IV buildIV(String masterPassword) {
  final mp = md5.convert(utf8.encode(masterPassword)).bytes;
  final mp16 = mp.sublist(0, 16);
  final b64 = base64.encode(mp16);

  return encrypt.IV.fromBase64(b64);
}

// Encrypt a string using AES and returns a string encrypted
String encryptString(String source, String masterPassword) {
  final key = buildKey(masterPassword);
  final iv = buildIV(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypter.encrypt(source, iv: iv);

  return encrypted.base64;
}

String decryptString(String source, String masterPassword) {
  final key = buildKey(masterPassword);
  final iv = buildIV(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final decrypted = encrypter.decrypt64(source, iv: iv);

  return decrypted;
}

// Encrypt bytes using AES and returns encrypted bytes
List<int> encryptBytes(List<int> source, String masterPassword) {
  final key = buildKey(masterPassword);
  final iv = buildIV(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypter.encryptBytes(source, iv: iv);

  return encrypted.bytes;
}

List<int> decryptBytes(List<int> source, String masterPassword) {
  final key = buildKey(masterPassword);
  final iv = buildIV(masterPassword);

  final encrypter = encrypt.Encrypter(encrypt.AES(key));
  final encrypted = encrypt.Encrypted(Uint8List.fromList(source));
  final decrypted = encrypter.decryptBytes(encrypted, iv: iv);

  return decrypted;
}

String toMD5(String source) {
  return md5.convert(utf8.encode(source)).toString();
}

/// Hashes a sync password to a 64-character hex string using SHA-256.
///
/// This is used as the encryption key for sync backups on Google Drive and FTP.
String hashSyncPassword(String password) {
  return sha256.convert(utf8.encode(password)).toString();
}

// Triple encryption for bytes using 3 parts of the password
List<int> encBytes3(List<int> source, String password) {
  // Convert password in md5
  String mp = toMD5(password);
  // split mp in 3 parts
  List<String> parts = [mp.substring(0, 8), mp.substring(8, 16), mp.substring(16, 32)];

  // encode the source with the 3 parts
  List<int> enc = encryptBytes(source, parts[0]);
  enc = encryptBytes(enc, parts[1]);
  enc = encryptBytes(enc, parts[2]);

  return enc;
}

// Triple decryption for bytes using 3 parts of the password
List<int> decBytes3(List<int> source, String password) {
  // Convert password in md5
  String mp = toMD5(password);
  // split mp in 3 parts
  List<String> parts = [mp.substring(0, 8), mp.substring(8, 16), mp.substring(16, 32)];

  // decode the source with the 3 parts
  List<int> dec = decryptBytes(source, parts[2]);
  dec = decryptBytes(dec, parts[1]);
  dec = decryptBytes(dec, parts[0]);

  return dec;
}
