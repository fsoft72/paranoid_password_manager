import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/models/vault.dart';
import 'package:paranoid_password_manager/utils.dart';

/// Verifies the master-password-change fix: changing the password must
/// re-derive the key with a fresh salt and re-encrypt the vault, so the old
/// password stops unlocking and the new one starts unlocking.
///
/// The flow under test ([AppStore.changeMasterPassword] →
/// [Vault.checkMasterPassword]) is coupled to the global [appStore], the file
/// system, and `flutter_secure_storage`, so the test:
///   - mocks the secure-storage platform channel with an in-memory map, and
///   - points [appStore.appDirectory] at a throwaway temp directory.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String passwordA = 'CorrectHorse#1';
  const String passwordB = 'NewBatteryStaple#2';

  // In-memory backing store for the mocked secure-storage channel.
  final Map<String, String> secureStore = <String, String>{};
  const MethodChannel secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Directory tempDir;

  setUp(() {
    secureStore.clear();

    // Mock flutter_secure_storage so biometric / fast-unlock paths and the
    // wrong-password cleanup don't hit a real platform channel.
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

    tempDir = Directory.systemTemp.createTempSync('paranoid_mpw_test');
    appStore.appDirectory.value = tempDir;
    // Pre-create the vault subdir; saveVault() fires createVaultDir() without
    // awaiting it (see OPTIMIZE.md), which races the first file write.
    Directory('${tempDir.path}/Paranoid').createSync(recursive: true);

    // Keep the surface contained: no sync, no biometric. Fast unlock can stay
    // at its default (on) — its storage is the mocked channel above.
    appStore.syncEnabled.value = false;
    appStore.enableBiometric.value = false;

    // Start from a clean key state.
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// Simulates a fresh unlock attempt: wipe the cached key, type [candidate],
  /// and run the real verification against the on-disk `vault.meta`.
  Future<bool> attemptUnlock(Vault vault, String candidate) async {
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;
    appStore.setPassword(candidate);
    return vault.checkMasterPassword();
  }

  test('changing the master password swaps which password unlocks the vault', () async {
    final vault = appStore.getVault();

    // --- Initial vault creation under password A ---
    appStore.setPassword(passwordA);
    await appStore.deriveAndCacheKey(passwordA, generateSalt());
    await vault.saveVault(force: true);

    // Sanity: password A unlocks the freshly-created vault.
    expect(await attemptUnlock(vault, passwordA), isTrue,
        reason: 'password A should unlock the vault it created');

    // --- Change the master password to B (re-derives + re-encrypts) ---
    // Precondition mirrors a logged-in session: derived key is populated.
    await appStore.changeMasterPassword(passwordB);

    // --- The actual regression assertions ---
    expect(await attemptUnlock(vault, passwordA), isFalse,
        reason: 'old password must no longer unlock after a password change');

    expect(await attemptUnlock(vault, passwordB), isTrue,
        reason: 'new password must unlock after a password change');
  });

  test('password change writes a new salt to vault.meta', () async {
    final vault = appStore.getVault();

    appStore.setPassword(passwordA);
    await appStore.deriveAndCacheKey(passwordA, generateSalt());
    await vault.saveVault(force: true);

    final metaFile = File('${tempDir.path}/Paranoid/vault.meta');
    final saltBefore = (await metaFile.readAsString());

    await appStore.changeMasterPassword(passwordB);

    final saltAfter = (await metaFile.readAsString());
    expect(saltAfter, isNot(equals(saltBefore)),
        reason: 'vault.meta (salt + enc check) must change after a password change');
  });
}
