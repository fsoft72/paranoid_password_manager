import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/sync/sync_backend.dart';
import 'package:paranoid_password_manager/sync/sync_engine.dart';

/// Backend stub: any call that touches the network is a test failure.
class _UnusedBackend implements SyncBackend {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('backend must not be used');
}

/// Covers the mandatory sync password: the "replace remote" flag on password
/// change and the engine refusing to sync without a password.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String hashA = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';
  const String hashB = 'f0e1d2c3b4a5968778695a4b3c2d1e0ff0e1d2c3b4a5968778695a4b3c2d1e0f';

  final Map<String, String> secureStore = <String, String>{};
  const MethodChannel secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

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
        }
        return null;
      },
    );
    appStore.syncPasswordHash.value = '';
    appStore.syncReplaceRemote.value = false;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorageChannel,
      null,
    );
  });

  group('setSyncPassword', () {
    test('first password does not mark the remote: it may hold data under the same password', () async {
      await appStore.setSyncPassword(hashA);

      expect(appStore.syncReplaceRemote.value, isFalse);
      expect(secureStore[SETTING_SYNC_REPLACE_REMOTE], isNull);
    });

    test('a different password persists the flag', () async {
      await appStore.setSyncPassword(hashA);

      await appStore.setSyncPassword(hashB);

      expect(secureStore[SETTING_SYNC_REPLACE_REMOTE], 'true');
    });

    test('saving the same password again does not mark the remote', () async {
      await appStore.setSyncPassword(hashA);
      await appStore.markRemoteReplaced();

      await appStore.setSyncPassword(hashA);

      expect(appStore.syncReplaceRemote.value, isFalse);
    });

    test('a different password marks the remote again', () async {
      await appStore.setSyncPassword(hashA);
      await appStore.markRemoteReplaced();

      await appStore.setSyncPassword(hashB);

      expect(appStore.syncReplaceRemote.value, isTrue);
    });

    test('markRemoteReplaced clears the flag and persists it', () async {
      await appStore.setSyncPassword(hashA);
      await appStore.setSyncPassword(hashB);

      await appStore.markRemoteReplaced();

      expect(appStore.syncReplaceRemote.value, isFalse);
      expect(secureStore[SETTING_SYNC_REPLACE_REMOTE], 'false');
    });
  });

  group('decideReplaceRemote', () {
    test('pushes when there is no remote data', () {
      expect(
        decideReplaceRemote(remoteExists: false, remoteReadable: false, localEmpty: true),
        ReplaceRemoteAction.push,
      );
    });

    test('merges when the remote is already readable with the current password', () {
      expect(
        decideReplaceRemote(remoteExists: true, remoteReadable: true, localEmpty: true),
        ReplaceRemoteAction.merge,
      );
    });

    test('refuses to overwrite remote data with an empty vault', () {
      expect(
        decideReplaceRemote(remoteExists: true, remoteReadable: false, localEmpty: true),
        ReplaceRemoteAction.refuse,
      );
    });

    test('replaces an unreadable remote with a non-empty vault', () {
      expect(
        decideReplaceRemote(remoteExists: true, remoteReadable: false, localEmpty: false),
        ReplaceRemoteAction.push,
      );
    });
  });

  group('SyncEngine.performSync', () {
    test('throws the required-password message when no sync password is set', () async {
      final engine = SyncEngine()..setBackend(_UnusedBackend());

      await expectLater(
        engine.performSync(),
        throwsA(isA<SyncException>().having((e) => e.toString(), 'message', SYNC_PASSWORD_REQUIRED_MESSAGE)),
      );
    });
  });
}
