import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/models/data_migration.dart';
import 'package:paranoid_password_manager/models/sync_manifest.dart';
import 'package:paranoid_password_manager/models/vault.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';
import 'package:paranoid_password_manager/sync/sync_backend.dart';
import 'package:paranoid_password_manager/sync/sync_engine.dart';
import 'package:paranoid_password_manager/sync/sync_scheduler.dart';
import 'package:paranoid_password_manager/utils.dart';

const _SYNC_HASH = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

/// A remote that keeps what is uploaded, as Drive does, and can fail.
class _FlakyBackend implements SyncBackend {
  SyncPayload? remote;
  int uploads = 0;

  /// Thrown by every request when set.
  Object? failure;

  /// Breaks uploads after the data files, before the manifest.
  bool cutUploads = false;

  /// Runs while the manifest is being fetched.
  void Function()? duringCheck;

  @override
  Future<SyncManifest?> fetchRemoteManifest() async {
    if (failure != null) throw failure!;
    duringCheck?.call();
    final json = remote?.manifest.toJsonString();
    return json == null ? null : SyncManifest.fromJsonString(json);
  }

  @override
  Future<SyncPayload> fetchRemoteData() async {
    if (failure != null) throw failure!;
    final r = remote;
    if (r == null) throw Exception('No remote data');
    return r;
  }

  @override
  Future<void> uploadData(SyncPayload payload) async {
    if (failure != null) throw failure!;
    uploads++;
    remote = SyncPayload(
      encryptedVault: payload.encryptedVault,
      templatesJson: payload.templatesJson,
      tombstonesJson: payload.tombstonesJson,
      manifest: cutUploads ? remote!.manifest : SyncManifest.fromJsonString(payload.manifest.toJsonString()),
      encryptedOtp: payload.encryptedOtp,
      encryptedWorkspaces: payload.encryptedWorkspaces,
    );
    if (cutUploads) throw const SocketException('connection reset');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('unexpected backend call');
}

/// A sync must never look successful when it was not, and must always recover.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secureStore = <String, String>{};
  const secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Directory tempDir;
  late Vault vault;
  late Uint8List syncKey;
  late _FlakyBackend backend;
  late SyncEngine engine;

  /// The remote as another device would have written it, holding [entries].
  SyncPayload otherDeviceWrote(List<VaultEntry> entries, {int version = 50}) {
    final json = jsonEncode({'format': DATA_FORMAT, 'entries': entries.map((e) => e.toJson()).toList()});
    return SyncPayload(
      encryptedVault: vault.enc3(json, syncKey),
      templatesJson: vault.templateManager.toPayloadJson(),
      tombstonesJson: jsonEncode({'tombstones': []}),
      manifest: SyncManifest(version: version, lastModified: 1, deviceId: 'other', format: DATA_FORMAT),
    );
  }

  List<String> remoteTitles() {
    final plain = vault.dec3(backend.remote!.encryptedVault, syncKey);
    return [for (final e in jsonDecode(plain)['entries'] as List) e['__title'] as String];
  }

  setUp(() async {
    secureStore.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorageChannel,
      (MethodCall call) async {
        final args = (call.arguments as Map?) ?? const {};
        if (call.method == 'write') secureStore[args['key'] as String] = args['value'] as String;
        if (call.method == 'read') return secureStore[args['key'] as String];
        if (call.method == 'delete') secureStore.remove(args['key'] as String);
        return null;
      },
    );

    tempDir = Directory.systemTemp.createTempSync('paranoid_sync_robustness_test');
    appStore.appDirectory.value = tempDir;
    appStore.syncEnabled.value = false;
    appStore.enableBiometric.value = false;
    appStore.syncReplaceRemote.value = false;
    appStore.syncPasswordHash.value = _SYNC_HASH;
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;

    vault = appStore.getVault();
    vault.entries.clear();
    vault.tombstones.clear();
    appStore.otpVault.clear();
    appStore.workspaceVault.clear();
    appStore.setPassword('CorrectHorse#1');
    await appStore.deriveAndCacheKey('CorrectHorse#1', generateSalt());
    await vault.saveVault(force: true);

    final salt = Uint8List.fromList(utf8.encode(_SYNC_HASH.substring(0, SALT_LENGTH)));
    syncKey = await deriveKeyMaterialAsync(_SYNC_HASH, salt);

    backend = _FlakyBackend();
    engine = SyncEngine()..setBackend(backend);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorageChannel,
      null,
    );
    vault.entries.clear();
    appStore.syncPasswordHash.value = '';
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<void> addAndSave(String title) async {
    vault.addEntry(VaultEntry(title: title));
    await vault.saveVault(force: true, notifySync: false);
  }

  List<String> localTitles() => [for (final e in vault.entries) e.title];

  group('engine', () {
    test('an interrupted upload is completed after a restart', () async {
      await engine.performSync();
      final before = backend.remote!.manifest.copy();
      await addAndSave('new key');
      backend.cutUploads = true;
      await expectLater(engine.performSync(), throwsA(isA<SocketException>()));
      backend.cutUploads = false;

      // The remote vault is already ours but its manifest is old: without a new
      // one the other devices would never notice the change.
      final restarted = SyncEngine()..setBackend(backend);
      expect(await restarted.performSync(), isTrue);
      expect(remoteTitles(), contains('new key'));
      expect(before.isOlderThan(backend.remote!.manifest), isTrue);
      expect(await vault.uploadInterrupted(), isFalse);
    });

    test('locking during a sync never uploads under the wiped key', () async {
      await engine.performSync();
      final uploads = backend.uploads;
      await addAndSave('secret');
      backend.duringCheck = () => engine.clearSession();
      await expectLater(engine.performSync(), throwsA(isA<SyncCancelledException>()));
      expect(backend.uploads, uploads);
    });
  });

  group('scheduler', () {
    late SyncScheduler scheduler;

    /// Waits until [test] holds.
    Future<void> waitFor(String what, bool Function() test) async {
      final clock = Stopwatch()..start();
      while (!test()) {
        if (clock.elapsed > const Duration(seconds: 15)) fail('timed out waiting for: $what');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    SyncStatus status() => appStore.syncStatus.value;

    setUp(() {
      appStore.syncEngine.setBackend(backend);
      appStore.syncEnabled.value = true;
      appStore.syncStatus.value = SyncStatus.idle;
      appStore.syncStatusMessage.value = '';
      scheduler = SyncScheduler();
    });

    tearDown(() {
      scheduler.stop();
      appStore.syncEnabled.value = false;
    });

    test('sync works again after the app went to background', () async {
      scheduler.start();
      await waitFor('first sync', () => status() == SyncStatus.synced);
      scheduler.pause();
      backend.remote = otherDeviceWrote([VaultEntry(title: 'from desktop')]);
      scheduler.onAppResumed();
      await waitFor('pull on resume', () => localTitles().contains('from desktop'));
    });

    test('a change still in the debounce is pushed when going to background', () async {
      scheduler.start();
      await waitFor('first sync', () => status() == SyncStatus.synced);
      await addAndSave('just typed');
      scheduler.notifyLocalChange();
      scheduler.pause();
      await waitFor('push', () => backend.uploads == 2);
      expect(remoteTitles(), contains('just typed'));
    });

    test('a change saved while in background is pushed at once', () async {
      scheduler.start();
      await waitFor('first sync', () => status() == SyncStatus.synced);
      scheduler.pause();
      await addAndSave('late save');
      scheduler.notifyLocalChange();
      await waitFor('push', () => backend.uploads == 2);
    });

    test('a stopped scheduler (locked vault) ignores resume and reports Sync Now', () async {
      scheduler.onAppResumed();
      expect(status(), SyncStatus.idle);
      scheduler.forceSyncNow();
      expect(status(), SyncStatus.error);
      expect(backend.uploads, 0);
    });

    test('an error stays until a sync succeeds', () async {
      backend.failure = Exception('invalid_grant');
      scheduler.start();
      await waitFor('error', () => status() == SyncStatus.error);
      await Future<void>.delayed(const Duration(seconds: 9));
      expect(status(), SyncStatus.error);
      expect(appStore.syncStatusMessage.value, SIGN_IN_AGAIN_MESSAGE);

      backend.failure = null;
      scheduler.forceSyncNow();
      await waitFor('recovery', () => status() == SyncStatus.synced);
      expect(appStore.syncStatusMessage.value, isEmpty);
    });

    test('no network is reported as offline', () async {
      backend.failure = const SocketException('down');
      scheduler.start();
      await waitFor('offline', () => status() == SyncStatus.offline);
    });

    test('Sync Now confirms also when there is nothing to transfer', () async {
      scheduler.start();
      await waitFor('first sync', () => status() == SyncStatus.synced);
      await waitFor('banner cleared', () => status() == SyncStatus.idle);
      scheduler.forceSyncNow();
      await waitFor('confirmation', () => status() == SyncStatus.synced);
      expect(backend.uploads, 1);
    });
  });
}
