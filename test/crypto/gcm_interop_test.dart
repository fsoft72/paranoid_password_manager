import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/vault.dart';
import 'package:paranoid_password_manager/utils.dart';

/// Vault written by the previous implementation, shared with desktop-rs.
const _FIXTURE_DIR = 'desktop-rs/fixtures/flutter_vault';

Uint8List _bytes(int length, int seed) => Uint8List.fromList(List.generate(length, (i) => (i * 31 + seed) & 0xFF));
Uint8List _hex(String s) =>
    Uint8List.fromList([for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

/// The AES-256-GCM primitives must stay byte compatible with the `encrypt`
/// package that wrote every existing vault (and with desktop-rs).
void main() {
  final key = encrypt.Key(_bytes(32, 7));
  final nonce = encrypt.IV(_bytes(12, 3));
  final legacy = encrypt.Encrypter(encrypt.AES(key, mode: encrypt.AESMode.gcm));

  test('NIST AES-256-GCM vector (test case 14)', () {
    final out = encryptBytesGcm(Uint8List(16), encrypt.Key(Uint8List(32)), encrypt.IV(Uint8List(12)));
    expect(out, _hex('cea7403d4d606b6e074ec5d3baf39d18d0d1c8a799996bf0265b98b5d48ab919'));
  });

  for (final length in [0, 1, 15, 16, 17, 1000]) {
    test('same bytes as the encrypt package, $length chars', () {
      final plain = 'x' * length;
      final previous = legacy.encrypt(plain, iv: nonce).base64;
      expect(encryptStringGcm(plain, key, nonce), previous);
      expect(decryptStringGcm(previous, key, nonce), plain);
      expect(legacy.decrypt64(encryptStringGcm(plain, key, nonce), iv: nonce), plain);
    });
  }

  test('multi-byte text round-trips', () {
    const plain = 'perché è così - 日本語 🔐';
    expect(decryptStringGcm(encryptStringGcm(plain, key, nonce), key, nonce), plain);
  });

  test('tampered data, wrong key and truncated data are rejected', () {
    final enc = encryptBytesGcm(utf8.encode('secret'), key, nonce);
    final tampered = List<int>.from(enc)..[0] ^= 1;
    expect(() => decryptBytesGcm(tampered, key, nonce), throwsArgumentError);
    expect(() => decryptBytesGcm(enc, encrypt.Key(_bytes(32, 9)), nonce), throwsArgumentError);
    expect(() => decryptBytesGcm(enc.sublist(0, 10), key, nonce), throwsArgumentError);
    expect(() => decryptStringGcm('not base64!', key, nonce), throwsArgumentError);
  });

  test('reads the vault fixture written by the previous implementation', () {
    final expected = jsonDecode(File('$_FIXTURE_DIR/expected.json').readAsStringSync()) as Map<String, dynamic>;
    final keyMaterial = _hex(expected['derivedKeyHex'] as String);
    final plain = Vault().dec3(File('$_FIXTURE_DIR/vault.enc').readAsStringSync(), keyMaterial);
    expect(jsonDecode(plain), jsonDecode(File('$_FIXTURE_DIR/vault.json').readAsStringSync()));
  });
}
