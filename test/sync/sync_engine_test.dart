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

/// Fixtures shared with desktop-rs.
const _FIXTURE_DIR = 'desktop-rs/fixtures/migration';

/// Sync password hash shared by the test device and the fake remote.
const _SYNC_HASH = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

/// In-memory backend: serves [remote] and records every upload.
class _FakeBackend implements SyncBackend {
  SyncPayload? remote;
  final List<SyncPayload> uploads = [];

  _FakeBackend(this.remote);

  @override
  Future<SyncManifest?> fetchRemoteManifest() async => remote?.manifest;

  @override
  Future<SyncPayload> fetchRemoteData() async {
    final r = remote;
    if (r == null) throw Exception('No remote data');
    return r;
  }

  @override
  Future<void> uploadData(SyncPayload payload) async => uploads.add(payload);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('unexpected backend call');
}

/// Runs [SyncEngine.performSync] against a [_FakeBackend] with a real vault in
/// a temporary directory: refusal of newer data and tie-break convergence.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final Map<String, String> secureStore = <String, String>{};
  const MethodChannel secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Directory tempDir;
  late Vault vault;
  late Uint8List syncKey;

  /// Bytes of every file of the local vault directory, by name.
  Map<String, List<int>> snapshot() {
    final dir = Directory('${tempDir.path}/Paranoid');
    return {
      for (final f in dir.listSync().whereType<File>()) f.uri.pathSegments.last: f.readAsBytesSync(),
    };
  }

  /// A remote payload holding [entries] (format 2 unless [vaultFormat] says otherwise).
  SyncPayload remoteWith(List<VaultEntry> entries, {int manifestFormat = DATA_FORMAT, int vaultFormat = DATA_FORMAT}) {
    final json = jsonEncode({'format': vaultFormat, 'entries': entries.map((e) => e.toJson()).toList()});
    return SyncPayload(
      encryptedVault: vault.enc3(json, syncKey),
      templatesJson: jsonEncode({'format': DATA_FORMAT, 'templates': []}),
      tombstonesJson: jsonEncode({'tombstones': []}),
      manifest: SyncManifest(version: 99, lastModified: 1, deviceId: 'other', format: manifestFormat),
    );
  }

  setUp(() async {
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
        }
        return null;
      },
    );

    tempDir = Directory.systemTemp.createTempSync('paranoid_sync_engine_test');
    appStore.appDirectory.value = tempDir;
    appStore.syncEnabled.value = false;
    appStore.enableBiometric.value = false;
    appStore.syncReplaceRemote.value = false;
    appStore.syncPasswordHash.value = _SYNC_HASH;
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;

    vault = appStore.getVault();
    vault.entries.clear();
    appStore.setPassword('CorrectHorse#1');
    await appStore.deriveAndCacheKey('CorrectHorse#1', generateSalt());
    await vault.saveVault(force: true);

    final salt = Uint8List.fromList(utf8.encode(_SYNC_HASH.substring(0, SALT_LENGTH)));
    syncKey = await deriveKeyMaterialAsync(_SYNC_HASH, salt);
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

  group('format 3 remote data', () {
    Future<void> expectRefused(SyncPayload remote) async {
      final local = VaultEntry(title: 'mine');
      vault.addEntry(local);
      await vault.saveVault(force: true);
      final before = snapshot();
      final entriesBefore = jsonEncode(vault.entries.map((e) => e.toJson()).toList());
      final backend = _FakeBackend(remote);
      final engine = SyncEngine()..setBackend(backend);

      await expectLater(
        engine.performSync(),
        throwsA(isA<SyncException>().having((e) => e.toString(), 'message', FORMAT_TOO_NEW_MESSAGE)),
      );

      expect(backend.uploads, isEmpty);
      expect(jsonEncode(vault.entries.map((e) => e.toJson()).toList()), entriesBefore);
      expect(snapshot(), before);
    }

    test('on the manifest: nothing uploaded, local data unchanged', () async {
      await expectRefused(remoteWith([VaultEntry(title: 'future')], manifestFormat: 3));
    });

    test('in the vault payload: nothing uploaded, local data unchanged', () async {
      await expectRefused(remoteWith([VaultEntry(title: 'future')], vaultFormat: 3));
    });
  });

  test('a local copy that wins the tie-break is uploaded', () async {
    final f = jsonDecode(File('$_FIXTURE_DIR/tiebreak.json').readAsStringSync()) as Map<String, dynamic>;
    final a = f['a'] as Map<String, dynamic>;
    final b = f['b'] as Map<String, dynamic>;
    final winner = f['winner'] == 'a' ? a : b;
    final loser = f['winner'] == 'a' ? b : a;
    vault.entries.add(VaultEntry.fromJson(winner));
    await vault.saveVault(force: true);
    final backend = _FakeBackend(remoteWith([VaultEntry.fromJson(loser)]));

    expect(await (SyncEngine()..setBackend(backend)).performSync(), isTrue);

    expect(backend.uploads, hasLength(1));
    final uploaded = jsonDecode(vault.dec3(backend.uploads.single.encryptedVault, syncKey)) as Map<String, dynamic>;
    expect((uploaded['entries'] as List).single, winner);
  });
}
