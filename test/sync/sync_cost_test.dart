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
import 'package:paranoid_password_manager/utils.dart';

const _SYNC_HASH = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

/// A remote that keeps what is uploaded, as Drive does, and counts transfers.
class _CountingBackend implements SyncBackend {
  SyncPayload? remote;
  int downloads = 0;
  int uploads = 0;

  /// Runs while an upload is in progress.
  void Function()? duringUpload;

  @override
  Future<SyncManifest?> fetchRemoteManifest() async {
    final json = remote?.manifest.toJsonString();
    return json == null ? null : SyncManifest.fromJsonString(json);
  }

  @override
  Future<SyncPayload> fetchRemoteData() async {
    downloads++;
    final r = remote;
    if (r == null) throw Exception('No remote data');
    return r;
  }

  @override
  Future<void> uploadData(SyncPayload payload) async {
    uploads++;
    duringUpload?.call();
    remote = SyncPayload(
      encryptedVault: payload.encryptedVault,
      templatesJson: payload.templatesJson,
      tombstonesJson: payload.tombstonesJson,
      manifest: SyncManifest.fromJsonString(payload.manifest.toJsonString()),
      encryptedOtp: payload.encryptedOtp,
      encryptedWorkspaces: payload.encryptedWorkspaces,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('unexpected backend call');
}

/// Syncing must transfer only what is needed: same rules as desktop-rs `plan_sync`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secureStore = <String, String>{};
  const secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Directory tempDir;
  late Vault vault;
  late Uint8List syncKey;
  late _CountingBackend backend;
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

    tempDir = Directory.systemTemp.createTempSync('paranoid_sync_cost_test');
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

    backend = _CountingBackend();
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

  group('planSync', () {
    SyncManifest m(int v, [String device = 'a']) =>
        SyncManifest(version: v, lastModified: v, deviceId: device, format: DATA_FORMAT);

    test('no remote: push', () {
      expect(planSync(local: m(1), remote: null, base: null), SyncPlan.pushOnly);
    });
    test('same manifest: nothing to do', () {
      expect(planSync(local: m(3), remote: m(3), base: null), SyncPlan.upToDate);
    });
    test('remote still the last one seen: push without downloading', () {
      expect(planSync(local: m(4), remote: m(3), base: m(3)), SyncPlan.pushOnly);
    });
    test('remote changed: merge', () {
      expect(planSync(local: m(4), remote: m(5), base: m(3)), SyncPlan.merge);
      expect(planSync(local: m(4), remote: m(3), base: null), SyncPlan.merge);
    });
    test('same version from another device is not the same data', () {
      expect(planSync(local: m(3, 'a'), remote: m(3, 'b'), base: null), SyncPlan.merge);
    });
  });

  test('a local change after a sync is pushed without downloading the remote', () async {
    backend.remote = otherDeviceWrote([VaultEntry(title: 'theirs')]);
    expect(await engine.performSync(), isTrue);
    expect(backend.downloads, 1);

    vault.addEntry(VaultEntry(title: 'mine'));
    await vault.saveVault(force: true);
    expect(await engine.performSync(), isTrue);

    expect(backend.downloads, 1);
    expect(remoteTitles(), containsAll(['theirs', 'mine']));
  });

  test('nothing changed: no transfer at all', () async {
    vault.addEntry(VaultEntry(title: 'mine'));
    await vault.saveVault(force: true);
    expect(await engine.performSync(), isTrue);
    final uploads = backend.uploads;

    expect(await engine.performSync(), isTrue);
    expect(backend.downloads, 0);
    expect(backend.uploads, uploads);
  });

  test('pulling what another device wrote uploads nothing and adopts its manifest', () async {
    final theirs = VaultEntry(title: 'theirs');
    backend.remote = otherDeviceWrote([theirs]);

    expect(await engine.performSync(), isTrue);

    expect(backend.uploads, 0);
    expect(vault.entries.single.id, theirs.id);
    expect(vault.syncManifest.version, 50);
    expect(vault.syncManifest.deviceId, 'other');
    // The adopted data is really on disk.
    final onDisk = jsonDecode((await vault.readEncryptedFile('vault.enc'))!);
    expect((onDisk['entries'] as List).single['__id'], theirs.id);
  });

  test('two devices stop re-uploading to each other', () async {
    backend.remote = otherDeviceWrote([VaultEntry(title: 'theirs')]);
    expect(await engine.performSync(), isTrue);
    expect(await engine.performSync(), isTrue);
    expect(await engine.performSync(), isTrue);
    expect(backend.uploads, 0);
    expect(backend.downloads, 1);
  });

  test('a merge with something new on both sides uploads the union', () async {
    vault.addEntry(VaultEntry(title: 'mine'));
    await vault.saveVault(force: true);
    backend.remote = otherDeviceWrote([VaultEntry(title: 'theirs')]);

    expect(await engine.performSync(), isTrue);

    expect(backend.uploads, 1);
    expect(remoteTitles(), containsAll(['theirs', 'mine']));
  });

  test('a local tombstone is not a pure pull', () async {
    final e = VaultEntry(title: 'gone');
    vault.addEntry(e);
    await vault.saveVault(force: true);
    await vault.delEntry(e);
    await vault.saveVault(force: true);
    backend.remote = otherDeviceWrote([]);

    expect(await engine.performSync(), isTrue);

    expect(backend.uploads, 1);
    expect(jsonDecode(backend.remote!.tombstonesJson)['tombstones'], hasLength(1));
  });

  test('a save during the upload is pushed by the next sync, not lost', () async {
    vault.addEntry(VaultEntry(title: 'first'));
    await vault.saveVault(force: true);
    expect(await engine.performSync(), isTrue);

    vault.addEntry(VaultEntry(title: 'second'));
    await vault.saveVault(force: true);
    // The manifest bumps while the previous version is on its way.
    backend.duringUpload = () => vault.syncManifest.bump();
    expect(await engine.performSync(), isTrue);
    backend.duringUpload = null;
    expect(backend.remote!.manifest.version, lessThan(vault.syncManifest.version));

    vault.addEntry(VaultEntry(title: 'third'));
    await vault.saveVault(force: true);
    expect(await engine.performSync(), isTrue);
    expect(remoteTitles(), containsAll(['first', 'second', 'third']));
  });

  test('the sync key is derived once per session and dropped with it', () async {
    final clock = Stopwatch()..start();
    await engine.syncKey(_SYNC_HASH);
    final first = clock.elapsedMilliseconds;
    clock.reset();
    final key = await engine.syncKey(_SYNC_HASH);
    expect(clock.elapsedMilliseconds, lessThan(first ~/ 10));
    expect(key, syncKey);

    final held = key;
    engine.clearSession();
    expect(held.every((b) => b == 0), isTrue);
    expect(await engine.syncKey(_SYNC_HASH), syncKey);
  });

  test('a new sync password gets its own key', () async {
    final a = Uint8List.fromList(await engine.syncKey(_SYNC_HASH));
    final b = await engine.syncKey('z$_SYNC_HASH');
    expect(b, isNot(a));
  });
}
