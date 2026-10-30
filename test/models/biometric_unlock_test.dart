import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/utils.dart';

/// A biometric prompt must always lead to an unlock: it is never shown when
/// there is no stored key to unlock with.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secureStore = <String, String>{};
  var prompts = 0;
  const secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const localAuthChannel = MethodChannel('plugins.flutter.io/local_auth');

  /// What the app does on a cold start: nothing in memory, settings kept.
  void restartApp() {
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;
  }

  setUp(() async {
    secureStore.clear();
    prompts = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secureStorageChannel, (MethodCall call) async {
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
      }
      return null;
    });
    messenger.setMockMethodCallHandler(localAuthChannel, (MethodCall call) async {
      if (call.method != 'authenticate') return null;
      prompts++;
      return true;
    });

    appStore.supportsBiometric.value = true;
    appStore.enableBiometric.value = true;
    appStore.fastUnlockEnabled.value = true;
    appStore.isMasterPasswordSaved.value = false;
    restartApp();
  });

  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secureStorageChannel, null);
    messenger.setMockMethodCallHandler(localAuthChannel, null);
    appStore.enableBiometric.value = false;
    restartApp();
  });

  test('no stored key: no biometric prompt, straight to the password', () async {
    expect(await appStore.tryFastUnlock(), isFalse);
    expect(prompts, 0);
  });

  test('a stored key is unlocked with one prompt and no password', () async {
    await appStore.deriveAndCacheKey('CorrectHorse#1', generateSalt());
    final key = Uint8List.fromList(appStore.getDerivedKeyBytes());
    await appStore.persistUnlockKey();
    restartApp();

    expect(await appStore.tryFastUnlock(), isTrue);
    expect(prompts, 1);
    expect(appStore.derivedKeyBytes, key);
  });

  test('the fingerprint button appears as soon as its key is stored, and goes with it', () async {
    await appStore.deriveAndCacheKey('CorrectHorse#1', generateSalt());
    await appStore.persistUnlockKey();
    expect(appStore.isMasterPasswordSaved.value, isTrue);
    expect(await appStore.checkIsMasterPasswordSaved(), isTrue);

    await appStore.deleteMasterPassword();
    expect(appStore.isMasterPasswordSaved.value, isFalse);
    expect(await appStore.checkIsMasterPasswordSaved(), isFalse);
  });

  test('biometric login off: the key for the fingerprint button is not stored', () async {
    appStore.enableBiometric.value = false;
    await appStore.deriveAndCacheKey('CorrectHorse#1', generateSalt());
    await appStore.persistUnlockKey();
    expect(appStore.isMasterPasswordSaved.value, isFalse);
    expect(await appStore.checkIsMasterPasswordSaved(), isFalse);
  });
}
