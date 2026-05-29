import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/models/vault.dart';
import 'package:paranoid_password_manager/utils.dart';

/// Verifies the KDF migration ([Vault] `_migrateKdf`, reached via
/// [Vault.checkMasterPassword]) re-encrypts *every* on-disk vault file under
/// the new key — including `templates.enc`, which the pre-dedup migration
/// forgot and left orphaned under the old key.
///
/// A vault saved with the legacy (non-HKDF) KDF is faked on disk, then opened;
/// the migration must leave all files decryptable with the freshly derived key.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String password = 'CorrectHorse#1';

  final Map<String, String> secureStore = <String, String>{};
  const MethodChannel secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Directory tempDir;

  setUp(() {
    secureStore.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorageChannel,
      (MethodCall call) async {
        final args = (call.arguments as Map?) ?? const {};
        switch (call.method) {
          case 'write':
            secureStore[args['key'] as String] = args['value'] as String;
            return null;
          case 'read':
            return secureStore[args['key'] as String];
          case 'delete':
            secureStore.remove(args['key'] as String);
            return null;
          case 'containsKey':
            return secureStore.containsKey(args['key'] as String);
          case 'readAll':
            return Map<String, String>.from(secureStore);
          case 'deleteAll':
            secureStore.clear();
            return null;
        }
        return null;
      },
    );

    tempDir = Directory.systemTemp.createTempSync('paranoid_kdf_test');
    appStore.appDirectory.value = tempDir;
    appStore.syncEnabled.value = false;
    appStore.enableBiometric.value = false;
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('KDF migration re-encrypts every vault file (incl. templates.enc)', () async {
    final vault = appStore.getVault();
    final paranoidPath = '${tempDir.path}/Paranoid';

    // --- Fake an old vault: legacy (non-HKDF) 96-byte PBKDF2 key on disk ---
    final oldSalt = generateSalt();
    appStore.setPassword(password);
    await appStore.deriveAndCacheKey(password, oldSalt, useHkdf: false);

    // Encrypted payloads written with the old key (writeEncryptedFile uses the
    // currently-derived key material).
    const contents = <String, String>{
      'vault.enc': '{"entries":[]}',
      'templates.enc': '{"templates":[]}',
      'tombstones.enc': '{"tombstones":[]}',
      'otp.enc': '{"otpEntries":[]}',
      'workspaces.enc': '{"workspaces":[]}',
    };
    for (final entry in contents.entries) {
      await vault.writeEncryptedFile(entry.key, entry.value);
    }

    // Hand-write a meta WITHOUT the `kdf` field so checkMasterPassword takes
    // the legacy path and then triggers a KDF migration to PBKDF2+HKDF.
    final metaJson = jsonEncode({
      'version': '2.0.1',
      'dt': 1,
      'enc': vault.mkEncCheck(0), // GCM enc-check under the old key
      'format': 4,
      'salt': base64.encode(oldSalt),
      'iterations': PBKDF2_ITERATIONS,
      // 'kdf' intentionally omitted -> legacy 96-byte PBKDF2 derivation
    });
    await File('$paranoidPath/vault.meta').writeAsString(metaJson);

    final templatesBefore = await File('$paranoidPath/templates.enc').readAsString();

    // --- Open the vault: derives legacy key, verifies, then migrates KDF ---
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;
    appStore.setPassword(password);

    expect(await vault.checkMasterPassword(), isTrue,
        reason: 'legacy password should verify before migration');

    // After migration the cached key is the new PBKDF2+HKDF key.
    final newKey = appStore.getDerivedKeyBytes();

    // templates.enc must have been rewritten and be readable with the new key.
    final templatesAfter = await File('$paranoidPath/templates.enc').readAsString();
    expect(templatesAfter, isNot(equals(templatesBefore)),
        reason: 'templates.enc must be re-encrypted during KDF migration');

    // Every encrypted file must decrypt cleanly under the new key.
    for (final entry in contents.entries) {
      final enc = await File('$paranoidPath/${entry.key}').readAsString();
      expect(vault.dec3(enc, newKey), equals(entry.value),
          reason: '${entry.key} must be decryptable with the migrated key');
    }

    // Meta must now advertise the HKDF scheme so it won't re-migrate.
    final newMeta = jsonDecode(await File('$paranoidPath/vault.meta').readAsString());
    expect(newMeta['kdf'], equals(KDF_PBKDF2_HKDF));
  });
}
