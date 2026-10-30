import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/models/data_migration.dart';
import 'package:paranoid_password_manager/models/entry_field.dart';
import 'package:paranoid_password_manager/models/sync_manifest.dart';
import 'package:paranoid_password_manager/models/vault.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';
import 'package:paranoid_password_manager/otp/otp_entry.dart';
import 'package:paranoid_password_manager/sync/sync_backend.dart';
import 'package:paranoid_password_manager/sync/sync_engine.dart';
import 'package:paranoid_password_manager/utils.dart';

const _SYNC_HASH = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

/// Size of the large vault; a full crypto pass takes seconds on the UI thread
/// with a slow GCM, so a stall is far above [_MAX_STALL_MS].
const _LARGE_VAULT_ENTRIES = 3000;

/// Longest acceptable event loop stall. A frame is 16 ms; this is generous so
/// that a busy test machine cannot make the test flaky.
const _MAX_STALL_MS = 400;

/// In-memory backend serving a fixed remote and recording uploads.
class _FakeBackend implements SyncBackend {
  final SyncPayload remote;
  int uploads = 0;

  _FakeBackend(this.remote);

  @override
  Future<SyncManifest?> fetchRemoteManifest() async => remote.manifest;

  @override
  Future<SyncPayload> fetchRemoteData() async => remote;

  @override
  Future<void> uploadData(SyncPayload payload) async => uploads++;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('unexpected backend call');
}

VaultEntry _entry(int i) {
  final e = VaultEntry(title: 'Entry $i');
  e.fields['username'] = EntryField(label: 'Username', value: 'user$i@example.com');
  e.fields['password'] = EntryField(label: 'Password', type: 'password', value: 'S3cret!$i-xyzABCDEF');
  e.fields['url'] = EntryField(label: 'URL', type: 'url', value: 'https://www.example$i.com/login');
  e.fields['notes'] = EntryField(label: 'Notes', value: 'A free form note of moderate length for $i');
  return e;
}

/// Runs [action] and returns the longest gap seen by a fast periodic timer,
/// that is, how long the event loop (the UI thread in the app) was blocked.
Future<int> _longestStallMs(Future<void> Function() action) async {
  final clock = Stopwatch()..start();
  var last = 0;
  var longest = 0;
  final timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
    final now = clock.elapsedMilliseconds;
    if (now - last > longest) longest = now - last;
    last = now;
  });
  await action();
  // Lets the timer observe a stall at the very end of the action.
  await Future<void>.delayed(const Duration(milliseconds: 20));
  timer.cancel();
  return longest;
}

/// Saving and syncing a large vault must not block the UI thread, and the work
/// moved off it must not lose data when it interleaves with user actions.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secureStore = <String, String>{};
  const secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Directory tempDir;
  late Vault vault;
  late Uint8List syncKey;

  SyncPayload remoteWith(List<VaultEntry> entries, {List<OtpEntry> otp = const []}) {
    final json = jsonEncode({'format': DATA_FORMAT, 'entries': entries.map((e) => e.toJson()).toList()});
    return SyncPayload(
      encryptedVault: vault.enc3(json, syncKey),
      templatesJson: jsonEncode({'format': DATA_FORMAT, 'templates': []}),
      tombstonesJson: jsonEncode({'tombstones': []}),
      manifest: SyncManifest(version: 99, lastModified: 1, deviceId: 'other', format: DATA_FORMAT),
      encryptedOtp: vault.enc3(jsonEncode({'otpEntries': otp.map((e) => e.toJson()).toList()}), syncKey),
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
        }
        return null;
      },
    );

    tempDir = Directory.systemTemp.createTempSync('paranoid_responsiveness_test');
    appStore.appDirectory.value = tempDir;
    appStore.syncEnabled.value = false;
    appStore.enableBiometric.value = false;
    appStore.syncReplaceRemote.value = false;
    appStore.syncPasswordHash.value = _SYNC_HASH;
    appStore.derivedKeyBytes = null;
    appStore.vaultSalt = null;

    vault = appStore.getVault();
    vault.entries.clear();
    appStore.otpVault.clear();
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
    appStore.otpVault.clear();
    appStore.syncPasswordHash.value = '';
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('a large vault does not block the event loop', () {
    setUp(() {
      vault.entries.addAll(List.generate(_LARGE_VAULT_ENTRIES, _entry));
    });

    test('saving', () async {
      final stall = await _longestStallMs(() => vault.saveVault(force: true));
      expect(stall, lessThan(_MAX_STALL_MS));
    });

    test('reading the encrypted vault', () async {
      await vault.saveVault(force: true);
      final stall = await _longestStallMs(() => vault.readEncryptedFile('vault.enc'));
      expect(stall, lessThan(_MAX_STALL_MS));
    });

    test('a full sync', () async {
      await vault.saveVault(force: true);
      final backend = _FakeBackend(remoteWith(List.generate(_LARGE_VAULT_ENTRIES, _entry)));
      final engine = SyncEngine()..setBackend(backend);
      final stall = await _longestStallMs(() async {
        expect(await engine.performSync(), isTrue);
      });
      expect(backend.uploads, 1);
      expect(stall, lessThan(_MAX_STALL_MS));
    });
  });

  test('concurrent saves do not fail and the last state wins on disk', () async {
    vault.entries.addAll(List.generate(200, _entry));
    final saves = <Future<void>>[];
    for (var i = 0; i < 5; i++) {
      vault.entries.add(VaultEntry(title: 'added $i'));
      saves.add(vault.saveVault(force: true));
    }
    await Future.wait(saves);

    final onDisk = await vault.readEncryptedFile('vault.enc');
    expect((jsonDecode(onDisk!)['entries'] as List).length, 205);
    final leftovers = Directory('${tempDir.path}/Paranoid').listSync().where((f) => f.path.endsWith('.tmp'));
    expect(leftovers, isEmpty);
  });

  test('a failed save does not stop the following ones', () async {
    final key = appStore.derivedKeyBytes;
    appStore.derivedKeyBytes = null;
    await expectLater(vault.saveVault(force: true), throwsStateError);
    appStore.derivedKeyBytes = key;

    vault.entries.add(VaultEntry(title: 'after failure'));
    await vault.saveVault(force: true);
    expect((jsonDecode((await vault.readEncryptedFile('vault.enc'))!)['entries'] as List).length, 1);
  });

  test('locking while encrypting never writes under a wiped key', () async {
    vault.entries.addAll(List.generate(200, _entry));
    final key = Uint8List.fromList(appStore.getDerivedKeyBytes());

    final write = vault.writeEncryptedFile('probe.enc', 'still readable');
    // What lockSession does: zero the live buffer in place.
    appStore.derivedKeyBytes!.fillRange(0, appStore.derivedKeyBytes!.length, 0);
    await write;

    final raw = File('${tempDir.path}/Paranoid/probe.enc').readAsStringSync();
    expect(vault.dec3(raw, key), 'still readable');
  });

  test('an entry added while a sync is running is not lost', () async {
    vault.entries.addAll(List.generate(200, _entry));
    await vault.saveVault(force: true);
    final engine = SyncEngine()..setBackend(_FakeBackend(remoteWith(List.generate(200, _entry))));

    var finished = false;
    final sync = engine.performSync().whenComplete(() => finished = true);
    final added = <String>[];
    while (!finished) {
      final e = VaultEntry(title: 'typed during sync ${added.length}');
      vault.entries.add(e);
      added.add(e.id);
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await sync;

    final ids = vault.entries.map((e) => e.id).toSet();
    expect(added.where((id) => !ids.contains(id)), isEmpty);
  });
}
