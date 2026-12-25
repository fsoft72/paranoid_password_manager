import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:paranoid_password_manager/config/env.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/version.dart';
import 'package:share_plus/share_plus.dart';

import 'data_migration.dart';
import 'form_template.dart';
import 'template_manager.dart';
import 'tombstone.dart';
import 'sync_manifest.dart';

import 'vault_entry.dart';
import '../utils.dart';

// ignore: constant_identifier_names
const SAVE_FORMAT = 4;

/// Fallback PBKDF2 iteration count for vaults saved before the iterations
/// field was added to vault.meta.  Do NOT change — must match the value that
/// was hardcoded when those vaults were created.
// ignore: constant_identifier_names
const LEGACY_PBKDF2_ITERATIONS = 600000;

/// Debounce delay for coalesced vault saves (milliseconds).
const SAVE_VAULT_DEBOUNCE_MS = 500;

/// Known plaintext constant used by format-4 encryption check (GCM).
const _ENC_CHECK_PLAINTEXT = 'paranoid_enc_check_v4';

/// Lowest on-disk vault format the current code can still decrypt.
///
/// Formats 1–3 are kept for one-shot migration to format 4 (PBKDF2 + GCM).
/// Sunset plan: when [APP_VERSION] reaches [LEGACY_DECRYPT_SUNSET_VERSION],
/// raise [MIN_SUPPORTED_VAULT_FORMAT] to 4 and delete:
///   - `buildKeyLegacy`, `encryptStringLegacy`, `decryptStringLegacy` in utils.dart
///   - `_dec3Legacy`, `_dec3Legacy2`, `_dec3Sic`, `_migrateToFormat2`,
///     `_verifyFormat1Password` in this file
///   - the format-1/2/3 branches inside [Vault.dec3].
/// Users on older vaults will need to install an intermediate version to
/// migrate before upgrading past the sunset.
// ignore: constant_identifier_names
const MIN_SUPPORTED_VAULT_FORMAT = 1;
// ignore: constant_identifier_names
const LEGACY_DECRYPT_SUNSET_VERSION = '3.0.0';

/// Runs tasks one at a time, in the order they were submitted. A failed task
/// fails only its own future and does not stop the following ones.
class _SerialQueue {
  Future<void> _tail = Future<void>.value();

  /// Runs [task] after every task submitted before it.
  Future<T> run<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }
}

/// Top-level function for [compute] - runs [enc3Payload].
String _enc3Isolate(Map<String, dynamic> params) {
  return enc3Payload(params['source'] as String, params['key'] as Uint8List);
}

/// Top-level function for [compute] - runs [dec3Payload].
String _dec3Isolate(Map<String, dynamic> params) {
  return dec3Payload(params['source'] as String, params['key'] as Uint8List);
}

/// Triple-encrypts [source] using AES-256-GCM with 3 keys from [keyMaterial].
///
/// The [keyMaterial] must be at least [KEY_MATERIAL_LENGTH] (96) bytes.
/// Output format: `gcm:base64(n1|n2|n3):ciphertext_base64`
/// The `gcm:` prefix distinguishes format 4 from older formats.
String enc3Payload(String source, Uint8List keyMaterial) {
  if (keyMaterial.length < KEY_MATERIAL_LENGTH) {
    throw ArgumentError('keyMaterial must be at least $KEY_MATERIAL_LENGTH bytes');
  }

  final n1 = generateNonce();
  final n2 = generateNonce();
  final n3 = generateNonce();

  final key1 = keyFromBytes(keyMaterial.sublist(0, 32));
  final key2 = keyFromBytes(keyMaterial.sublist(32, 64));
  final key3 = keyFromBytes(keyMaterial.sublist(64, 96));

  String enc = encryptStringGcm(source, key1, nonceFromBytes(n1));
  enc = encryptStringGcm(enc, key2, nonceFromBytes(n2));
  enc = encryptStringGcm(enc, key3, nonceFromBytes(n3));

  // Prepend concatenated nonces as base64
  final nonceBytes = Uint8List.fromList([...n1, ...n2, ...n3]);
  return 'gcm:${base64.encode(nonceBytes)}:$enc';
}

/// Triple-decrypts [source] using 3 AES keys derived from [keyMaterial].
///
/// Auto-detects the format:
/// - Format 4 (`gcm:` prefix): AES-256-GCM with 12-byte nonces
/// - Format 3 (`:` separator): AES-SIC with random 16-byte IVs
/// - Format 2 (no `:` separator): AES-SIC with key-derived IVs
///
/// Decryption is performed in reverse key order (key3 -> key2 -> key1).
String dec3Payload(String source, Uint8List keyMaterial) {
  if (keyMaterial.length < KEY_MATERIAL_LENGTH) {
    throw ArgumentError('keyMaterial must be at least $KEY_MATERIAL_LENGTH bytes');
  }

  if (source.startsWith('gcm:')) {
    // Format 4: GCM with 12-byte nonces
    return _dec3Gcm(source, keyMaterial);
  }

  // Pre-format-4 paths are scheduled for removal at
  // [LEGACY_DECRYPT_SUNSET_VERSION]; see top of file.
  final colonIdx = source.indexOf(':');
  if (colonIdx > 0) {
    // Format 3: SIC with random IVs
    zprint('warn: decrypting legacy format-3 vault; migrate to format 4');
    return _dec3Sic(source, colonIdx, keyMaterial);
  }

  // Format 2: SIC with key-derived IVs
  zprint('warn: decrypting legacy format-2 vault; migrate to format 4');
  return _dec3Legacy2(source, keyMaterial);
}

/// Decrypts format-4 GCM data: `gcm:base64(n1|n2|n3):ciphertext`.
String _dec3Gcm(String source, Uint8List keyMaterial) {
  // Strip 'gcm:' prefix and split nonces from ciphertext
  final afterPrefix = source.substring(4);
  final colonIdx = afterPrefix.indexOf(':');
  final nonceBytes = base64.decode(afterPrefix.substring(0, colonIdx));
  final ciphertext = afterPrefix.substring(colonIdx + 1);

  final n1 = nonceFromBytes(Uint8List.fromList(nonceBytes.sublist(0, GCM_NONCE_LENGTH)));
  final n2 = nonceFromBytes(Uint8List.fromList(nonceBytes.sublist(GCM_NONCE_LENGTH, GCM_NONCE_LENGTH * 2)));
  final n3 = nonceFromBytes(Uint8List.fromList(nonceBytes.sublist(GCM_NONCE_LENGTH * 2, GCM_NONCE_LENGTH * 3)));

  final key3 = keyFromBytes(keyMaterial.sublist(64, 96));
  final key2 = keyFromBytes(keyMaterial.sublist(32, 64));
  final key1 = keyFromBytes(keyMaterial.sublist(0, 32));

  String dec = decryptStringGcm(ciphertext, key3, n3);
  dec = decryptStringGcm(dec, key2, n2);
  dec = decryptStringGcm(dec, key1, n1);
  return dec;
}

/// Decrypts format-3 SIC data: `base64(iv1|iv2|iv3):ciphertext`.
String _dec3Sic(String source, int colonIdx, Uint8List keyMaterial) {
  final ivBytes = base64.decode(source.substring(0, colonIdx));
  final ciphertext = source.substring(colonIdx + 1);

  final iv1 = ivFromBytes(Uint8List.fromList(ivBytes.sublist(0, IV_LENGTH)));
  final iv2 = ivFromBytes(Uint8List.fromList(ivBytes.sublist(IV_LENGTH, IV_LENGTH * 2)));
  final iv3 = ivFromBytes(Uint8List.fromList(ivBytes.sublist(IV_LENGTH * 2, IV_LENGTH * 3)));

  final key3 = keyFromBytes(keyMaterial.sublist(64, 96));
  final key2 = keyFromBytes(keyMaterial.sublist(32, 64));
  final key1 = keyFromBytes(keyMaterial.sublist(0, 32));

  String dec = decryptString(ciphertext, key3, iv3);
  dec = decryptString(dec, key2, iv2);
  dec = decryptString(dec, key1, iv1);
  return dec;
}

/// Decrypts format-2 SIC data with key-derived IVs (no separator).
String _dec3Legacy2(String source, Uint8List keyMaterial) {
  final key1 = keyFromBytes(keyMaterial.sublist(0, 32));
  final iv1 = ivFromBytes(keyMaterial.sublist(0, 16));
  final key2 = keyFromBytes(keyMaterial.sublist(32, 64));
  final iv2 = ivFromBytes(keyMaterial.sublist(32, 48));
  final key3 = keyFromBytes(keyMaterial.sublist(64, 96));
  final iv3 = ivFromBytes(keyMaterial.sublist(64, 80));

  String dec = decryptString(source, key3, iv3);
  dec = decryptString(dec, key2, iv2);
  dec = decryptString(dec, key1, iv1);
  return dec;
}

class Vault {
  final RxList<VaultEntry> _entries = <VaultEntry>[].obs;
  final TemplateManager _templateManager = TemplateManager();
  final List<Tombstone> _tombstones = [];
  SyncManifest _syncManifest = SyncManifest();

  // return the list of all the SecureRecord objects
  RxList<VaultEntry> get entries => _entries;
  RxList<FormTemplate> get templates => _templateManager.templates;
  List<Tombstone> get tombstones => _tombstones;
  SyncManifest get syncManifest => _syncManifest;
  TemplateManager get templateManager => _templateManager;

  Vault();

  FormTemplate addNewTemplate(String name, String? id) {
    return _templateManager.addNewTemplate(name, id);
  }

  // add a new SecureRecord object to the _secureRecords list
  void addEntry(VaultEntry entry) async {
    entry.touch();

    if (entry.id == '') {
      entry.id = generateID();
      _entries.add(entry);
    } else {
      // update the entry by id
      _entries.removeWhere((element) => element.id == entry.id);
      _entries.add(entry);
    }

    requestSaveVault();
  }

  Future<bool> delEntry(VaultEntry entry) async {
    _entries.removeWhere((element) => element.id == entry.id);
    _tombstones.add(Tombstone(
      id: entry.id,
      type: TOMBSTONE_TYPE_ENTRY,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    ));

    requestSaveVault();

    return true;
  }

  /// Every tag used by an entry, sorted and without duplicates.
  List<String> get allTags {
    final tags = <String>{for (final e in _entries) ...e.tags}.toList();
    tags.sort();
    return tags;
  }

  /// Returns the entries matching [query]. A plain list (not reactive): callers
  /// only iterate the result, so allocating an [RxList] per search is wasteful.
  List<VaultEntry> search(String query) {
    final result = <VaultEntry>[];
    for (var entry in _entries) {
      if (entry.match(query)) {
        result.add(entry);
      }
    }
    return result;
  }

  /// The `vault` payload (local file, sync and backup) in [DATA_FORMAT].
  String entriesToJSON() {
    return jsonEncode({
      "format": DATA_FORMAT,
      "entries": _entries.map((e) => e.toJson()).toList(),
    });
  }

  bool vaultExists() {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/vault.meta');

    // check if the file exists
    if (!file.existsSync()) return false;

    appStore.vaultExists.value = true;

    return true;
  }

  /// Verifies the master password against the stored vault metadata.
  ///
  /// For format >= 4 (GCM), verifies by attempting GCM decryption of the
  /// encryption check token; if the auth tag validates and the plaintext
  /// matches [_ENC_CHECK_PLAINTEXT], the password is correct.
  /// For format 2-3 (SIC), derives the key and compares the deterministic
  /// encryption check token, then migrates to format 4.
  /// For format 1 (legacy MD5), verifies using the old scheme and then
  /// automatically migrates through to format 4.
  ///
  /// Returns `true` if the password is correct, `false` otherwise.
  Future<bool> checkMasterPassword() async {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/vault.meta');
    if (!file.existsSync()) return false;

    String json = await file.readAsString();
    Map<String, dynamic> map = jsonDecode(json);
    if (map['enc'] == null || map['enc'].isEmpty) return false;

    final format = map['format'] ?? 1;

    if (format >= 4 && map['salt'] != null) {
      // Format 4+: GCM authenticated encryption check
      final salt = Uint8List.fromList(base64.decode(map['salt']));
      // Read stored iteration count; default to legacy value for vaults saved before this field existed.
      final storedIterations = map['iterations'] as int? ?? LEGACY_PBKDF2_ITERATIONS;
      // Read KDF scheme; vaults without this field use the legacy 96-byte PBKDF2.
      final kdfScheme = map['kdf'] as String?;
      final useHkdf = kdfScheme == KDF_PBKDF2_HKDF;

      // Skip PBKDF2 when derived key was already restored from biometric storage.
      if (appStore.derivedKeyBytes == null) {
        await appStore.deriveAndCacheKey(
          appStore.getPassword(),
          salt,
          iterations: storedIterations,
          useHkdf: useHkdf,
        );
      }

      final verified = _verifyEncCheckGcm(map['enc']);
      if (!verified) {
        // The stored derived key may be stale (e.g. after a password change
        // pushed from another device). Flush every cached copy so the next
        // attempt re-runs PBKDF2 against the password the user types in.
        appStore.derivedKeyBytes = null;
        appStore.vaultSalt = null;
        if (appStore.enableBiometric.value) appStore.deleteMasterPassword();
        await appStore.clearFastUnlock();
        return false;
      }

      // Silently migrate KDF scheme and/or iteration count on next open,
      // but only if the master password is available (not a biometric-only session).
      final needsKdfMigration = !useHkdf;
      final needsIterMigration = storedIterations != PBKDF2_ITERATIONS;
      if ((needsKdfMigration || needsIterMigration) && appStore.getPassword().isNotEmpty) {
        await _migrateKdf();
        // Update biometric storage with the freshly derived key.
        await appStore.updateBiometricKey();
      }
      return true;
    } else if (format >= 2 && map['salt'] != null) {
      // Format 2-3: SIC — verify with legacy KDF, then migrate to format 4 + v2 KDF.
      final salt = Uint8List.fromList(base64.decode(map['salt']));
      await appStore.deriveAndCacheKey(appStore.getPassword(), salt, useHkdf: false);
      final dtInt = map['dt'];
      final enc = _mkEncCheckLegacy(dtInt);
      if (enc != map['enc']) return false;
      // Full migration: re-derive with v2 KDF + re-encrypt vault data as GCM.
      await _migrateKdf();
      return true;
    } else {
      // Legacy format 1: MD5 — verify then migrate
      return _checkAndMigrateLegacy(map);
    }
  }

  /// Verifies the master password using the legacy MD5 scheme,
  /// then migrates the vault to format 2 (PBKDF2) if successful.
  Future<bool> _checkAndMigrateLegacy(Map<String, dynamic> meta) async {
    final dtInt = meta['dt'];
    final dt = dtInt.toString();

    // Legacy verification: uses 4-char partial password + MD5
    final pwd = appStore.getPassword().substring(0, min(4, appStore.getPassword().length));
    final pwdMD5 = toMD5(pwd);
    final pwdMD5dt = pwdMD5 + dt;
    final randomized = toMD5(pwdMD5dt).substring(0, 16);

    final dtMD5 = md5.convert(utf8.encode(dt)).toString();
    // ignore: deprecated_member_use
    final enc = encryptStringLegacy(dtMD5, randomized);

    if (enc != meta['enc']) return false;

    // Password verified -- now migrate to PBKDF2
    await _migrateToFormat2();
    return true;
  }

  /// Migrates a format-1 vault to format 4 (PBKDF2 + GCM).
  ///
  /// Generates a new salt, derives PBKDF2 key material, re-encrypts
  /// vault entries with GCM, and saves updated metadata.
  Future<void> _migrateToFormat2() async {
    final directory = appStore.appDirectory.value;
    final password = appStore.getPassword();

    // Generate new salt and derive PBKDF2 key material
    final salt = generateSalt();
    await appStore.deriveAndCacheKey(password, salt);

    // Re-encrypt vault entries if they exist
    final encFile = File('${directory.path}/Paranoid/vault.enc');
    if (await encFile.exists()) {
      final encJSON = await encFile.readAsString();
      final plainJSON = _dec3Legacy(encJSON, password);
      final newEncJSON = await enc3Async(plainJSON, appStore.getDerivedKeyBytes());
      final tmpFile = File('${directory.path}/Paranoid/vault.enc.tmp');
      await tmpFile.writeAsString(newEncJSON);
      await tmpFile.rename('${directory.path}/Paranoid/vault.enc');
    }

    // Save new vault.meta with salt and format 4
    await saveMeta();
    zprint('=== Vault migrated from format 1 to format 4 (PBKDF2 + GCM)');
  }

  /// Every on-disk encrypted vault file that must be re-keyed during a KDF
  /// migration. Each is encrypted with the derived key material, so all of
  /// them have to be rewritten with the new key — missing one leaves it
  /// orphaned under the old key and undecryptable on the next load.
  static const List<String> _ENCRYPTED_VAULT_FILES = [
    'vault.enc',
    'templates.enc',
    'tombstones.enc',
    'otp.enc',
    'workspaces.enc',
  ];

  /// Re-encrypts a single `Paranoid/[relPath]` file in place: decrypts it with
  /// [oldKey] and re-encrypts with [newKey] via an atomic `.tmp` + rename.
  /// No-op if the file does not exist.
  Future<void> _reEncryptFile(String relPath, Uint8List oldKey, Uint8List newKey) async {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/$relPath');
    if (!await file.exists()) return;

    final plain = await dec3Async(await file.readAsString(), oldKey);
    final reEncrypted = await enc3Async(plain, newKey);
    final tmp = File('${directory.path}/Paranoid/$relPath.tmp');
    await tmp.writeAsString(reEncrypted);
    await tmp.rename('${directory.path}/Paranoid/$relPath');
  }

  /// Migrates the vault to the v2 KDF scheme (PBKDF2 + HKDF-Expand) and/or
  /// the current [PBKDF2_ITERATIONS] recommendation.
  ///
  /// Re-derives a new key with a fresh salt, [PBKDF2_ITERATIONS], and
  /// HKDF-Expand, then re-encrypts every file in [_ENCRYPTED_VAULT_FILES]
  /// with the new key. Called automatically when an existing vault is opened
  /// with an outdated KDF scheme or iteration count.
  Future<void> _migrateKdf() async {
    final oldKeyBytes = appStore.getDerivedKeyBytes();
    final newSalt = generateSalt();

    // Re-derive key with v2 KDF scheme (PBKDF2 + HKDF) and current iterations.
    await appStore.deriveAndCacheKey(appStore.getPassword(), newSalt, useHkdf: true);
    final newKeyBytes = appStore.getDerivedKeyBytes();

    // Re-encrypt every on-disk encrypted vault file with the new key.
    for (final relPath in _ENCRYPTED_VAULT_FILES) {
      await _reEncryptFile(relPath, oldKeyBytes, newKeyBytes);
    }

    await saveMeta();
    zprint('=== Vault: Migrated to PBKDF2+HKDF KDF with $PBKDF2_ITERATIONS iterations');
  }

  /// Creates an encryption check token using AES-256-GCM.
  ///
  /// Encrypts [_ENC_CHECK_PLAINTEXT] with a random nonce and the first 32 bytes
  /// of the PBKDF2-derived key material. Output: `gcm:base64(nonce):ciphertext`.
  /// The GCM auth tag embedded in the ciphertext serves as both integrity check
  /// and password verification — wrong key or tampered data will fail decryption.
  String mkEncCheck() {
    final keyBytes = appStore.getDerivedKeyBytes();
    final key = keyFromBytes(keyBytes.sublist(0, 32));
    final nonce = generateNonce();
    final ciphertext = encryptStringGcm(_ENC_CHECK_PLAINTEXT, key, nonceFromBytes(nonce));
    return 'gcm:${base64.encode(nonce)}:$ciphertext';
  }

  /// Verifies a format-4 GCM encryption check token.
  ///
  /// Attempts to decrypt the token with the derived key; returns true if
  /// the GCM auth tag validates and the plaintext matches [_ENC_CHECK_PLAINTEXT].
  bool _verifyEncCheckGcm(String enc) {
    if (!enc.startsWith('gcm:')) return false;
    try {
      final parts = enc.split(':');
      if (parts.length < 3) return false;
      final nonce = base64.decode(parts[1]);
      final ciphertext = parts.sublist(2).join(':');
      final keyBytes = appStore.getDerivedKeyBytes();
      final key = keyFromBytes(keyBytes.sublist(0, 32));
      final plaintext = decryptStringGcm(ciphertext, key, nonceFromBytes(Uint8List.fromList(nonce)));
      return plaintext == _ENC_CHECK_PLAINTEXT;
    } catch (e) {
      // GCM auth tag mismatch → wrong password
      return false;
    }
  }

  /// Creates a legacy (format 2/3) encryption check token from a timestamp.
  ///
  /// Used only during migration from format 2/3 to format 4. Uses SIC mode
  /// with key-derived IV for deterministic comparison.
  String _mkEncCheckLegacy(dynamic dtInt) {
    final dt = dtInt.toString();
    final dtMD5 = md5.convert(utf8.encode(dt)).toString();
    final keyBytes = appStore.getDerivedKeyBytes();
    final key = keyFromBytes(keyBytes.sublist(0, 32));
    final iv = ivFromBytes(keyBytes.sublist(0, 16));
    return encryptString(dtMD5, key, iv);
  }

  /// Saves vault metadata (version, timestamp, encryption check, salt, format)
  /// to disk as `vault.meta`.
  ///
  /// Throws [StateError] if the vault salt has not been set on [appStore].
  Future<bool> saveMeta() async {
    final directory = appStore.appDirectory.value;
    final dtInt = DateTime.now().millisecondsSinceEpoch;
    final enc = mkEncCheck();
    final salt = appStore.vaultSalt;
    if (salt == null) throw StateError('Vault salt not set');

    final json = jsonEncode({
      "version": APP_VERSION,
      "dt": dtInt,
      "enc": enc,
      "format": SAVE_FORMAT,
      "salt": base64.encode(salt),
      "iterations": PBKDF2_ITERATIONS,
      "kdf": KDF_PBKDF2_HKDF,
    });

    await createVaultDir();

    final file = File('${directory.path}/Paranoid/vault.meta.tmp');
    await file.writeAsString(json);
    await file.rename('${directory.path}/Paranoid/vault.meta');

    return true;
  }

  /// Triple-encrypts [source] on the calling isolate; see [enc3Payload].
  /// Blocks for seconds on a large vault: the app uses [enc3Async].
  String enc3(String source, Uint8List keyMaterial) => enc3Payload(source, keyMaterial);

  /// Triple-decrypts [source] on the calling isolate; see [dec3Payload].
  /// Blocks for seconds on a large vault: the app uses [dec3Async].
  String dec3(String source, Uint8List keyMaterial) => dec3Payload(source, keyMaterial);

  /// [enc3] in a background isolate, so that the UI stays responsive.
  ///
  /// [keyMaterial] is copied right away: [AppStore.lockSession] zeroes the live
  /// buffer in place, and the data must never be encrypted under a wiped key.
  Future<String> enc3Async(String source, Uint8List keyMaterial) {
    final key = Uint8List.fromList(keyMaterial);
    return compute(_enc3Isolate, {'source': source, 'key': key});
  }

  /// [dec3] in a background isolate, so that the UI stays responsive.
  ///
  /// [keyMaterial] is copied right away, see [enc3Async].
  Future<String> dec3Async(String source, Uint8List keyMaterial) {
    final key = Uint8List.fromList(keyMaterial);
    return compute(_dec3Isolate, {'source': source, 'key': key});
  }

  /// @deprecated Legacy triple-decryption using MD5 keys. For format-1 migration only.
  String _dec3Legacy(String source, String masterPassword) {
    String mp = toMD5(masterPassword);
    List<String> parts = [mp.substring(0, 8), mp.substring(8, 16), mp.substring(16, 32)];
    // ignore: deprecated_member_use
    String dec = decryptStringLegacy(source, parts[2]);
    // ignore: deprecated_member_use
    dec = decryptStringLegacy(dec, parts[1]);
    // ignore: deprecated_member_use
    dec = decryptStringLegacy(dec, parts[0]);
    return dec;
  }

  Future<bool> entriesSave(bool force) async {
    zprint("=== entriesSave $force");
    final directory = appStore.appDirectory.value;
    String json = entriesToJSON();

    // Save the entries in a plain JSON file if the user wants it,
    // otherwise remove any stale plaintext copy left from a previous run.
    final plainPath = '${directory.path}/Paranoid/vault.json';
    if (appStore.saveJSON.value == true || DEBUG_MODE) {
      final file = File('$plainPath.tmp');
      await file.writeAsString(json);
      await file.rename(plainPath);
    } else {
      final stale = File(plainPath);
      if (await stale.exists()) await stale.delete();
    }

    // Save the entries in an encrypted file
    await writeEncryptedFile('vault.enc', json);

    return true;
  }

  Future<bool> createVaultDir() async {
    final directory = appStore.appDirectory.value;

    // create the Paranoid directory if it doesn't exist
    final paranoidDir = Directory('${directory.path}/Paranoid');
    if (!await paranoidDir.exists()) await paranoidDir.create();

    return true;
  }

  /// Encrypts [plainJson] with the current derived key and atomically writes
  /// it to `Paranoid/[relPath]` via `.tmp` + rename. The Paranoid directory
  /// is created if missing.
  ///
  /// Writes are queued, so two writes of the same file can neither collide on
  /// the `.tmp` nor land in the wrong order. The key is read now: what is
  /// written is the data of this call, under the key active at this call.
  Future<void> writeEncryptedFile(String relPath, String plainJson) async {
    final key = Uint8List.fromList(appStore.getDerivedKeyBytes());
    return _fileWrites.run(() async {
      final encrypted = await enc3Async(plainJson, key);
      await createVaultDir();
      final directory = appStore.appDirectory.value;
      final tmpFile = File('${directory.path}/Paranoid/$relPath.tmp');
      await tmpFile.writeAsString(encrypted);
      await tmpFile.rename('${directory.path}/Paranoid/$relPath');
    });
  }

  /// Marker present from the start of an upload until the remote is verified
  /// (same file as desktop-rs).
  File get _uploadMarker => File('${appStore.appDirectory.value.path}/Paranoid/sync_upload.pending');

  /// Records on disk that the remote is about to be written.
  Future<void> beginUpload() => _uploadMarker.writeAsString('1\n', flush: true);

  /// Clears the marker: the remote holds the whole upload.
  Future<void> finishUpload() async {
    if (await _uploadMarker.exists()) await _uploadMarker.delete();
  }

  /// True when the last upload never completed: the remote may hold new data
  /// under an old manifest, so its manifest cannot be trusted.
  Future<bool> uploadInterrupted() => _uploadMarker.exists();

  /// Reads `Paranoid/[relPath]` and decrypts it with the current derived key.
  /// Returns null if the file does not exist.
  Future<String?> readEncryptedFile(String relPath) async {
    final directory = appStore.appDirectory.value;
    final encFile = File('${directory.path}/Paranoid/$relPath');
    if (!await encFile.exists()) return null;
    final encrypted = await encFile.readAsString();
    return dec3Async(encrypted, appStore.getDerivedKeyBytes());
  }

  /// Serializes the encrypted file writes, see [writeEncryptedFile].
  final _SerialQueue _fileWrites = _SerialQueue();

  /// Serializes whole [saveVault] runs: they share `.tmp` files and the manifest.
  final _SerialQueue _saves = _SerialQueue();

  Timer? _saveDebounce;

  /// Coalesces frequent save requests into a single debounced [saveVault] call
  /// 500 ms after the last request. Use for fire-and-forget saves on rapid
  /// edit bursts; use [saveVault] directly when you need to await completion.
  void requestSaveVault({bool force = false, bool notifySync = true}) {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: SAVE_VAULT_DEBOUNCE_MS), () {
      saveVault(force: force, notifySync: notifySync);
    });
  }

  /// Saves the entire vault to disk.
  ///
  /// When [notifySync] is true (default), notifies the sync scheduler that
  /// local data has changed, triggering a debounced auto-push. Pass false
  /// when the save is triggered by the sync engine itself to avoid recursion.
  ///
  /// Saves run one at a time; each one writes the in-memory state found when
  /// its turn comes, so the last save always persists the latest data.
  ///
  /// [adoptManifest] replaces the local manifest instead of bumping it: used
  /// after a pull whose result equals the remote data, so that the local copy
  /// is marked as identical to the remote.
  Future<void> saveVault({bool force = false, bool notifySync = true, SyncManifest? adoptManifest}) {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    return _saves.run(() => _saveVaultNow(force: force, notifySync: notifySync, adoptManifest: adoptManifest));
  }

  /// The body of [saveVault]; only the [_saves] queue calls it.
  Future<void> _saveVaultNow({required bool force, required bool notifySync, SyncManifest? adoptManifest}) async {
    // Must be awaited: the saves below write into Paranoid/, so on a fresh
    // install the directory has to exist before the first write.
    await createVaultDir();
    // The vault before the templates: an interrupted save can then only leave
    // a new vault next to old templates, which decodes fine (each payload is
    // migrated by its own format). The reverse would relabel every migrated
    // value as `Field N`.
    await entriesSave(force);
    await _templateManager.save(force);
    await tombstonesSave();
    // Always save these vaults, even when empty: a recently-emptied list must
    // be persisted so a deletion (e.g. via tombstone replay) is not silently
    // re-resurrected on the next launch from a stale on-disk file.
    await appStore.otpVault.save(notifySync: false);
    await appStore.workspaceVault.save(notifySync: false);
    await saveMeta();

    // Every save bumps the sync manifest version, except a pure pull.
    if (adoptManifest != null) {
      _syncManifest = adoptManifest.copy();
    } else {
      _syncManifest.bump();
    }
    await _syncManifest.save();

    appStore.vaultExists.value = true;

    // Notify the sync scheduler so it can debounce an auto-push
    if (notifySync && appStore.syncEnabled.value) {
      appStore.syncScheduler.notifyLocalChange();
    }
  }

  // ---------------------------------------------------------------------------
  // Tombstones persistence
  // ---------------------------------------------------------------------------

  /// Serializes tombstones to a JSON string.
  String tombstonesToJson() {
    return jsonEncode({
      'tombstones': _tombstones.map((t) => t.toJson()).toList(),
    });
  }

  /// Saves tombstones to disk as AES-256-GCM encrypted data (ISSUE-13).
  ///
  /// The plain JSON is encrypted with the current derived key material and
  /// written to `tombstones.enc` via an atomic rename.
  Future<void> tombstonesSave() async {
    await writeEncryptedFile('tombstones.enc', tombstonesToJson());
  }

  /// Loads tombstones from disk, with transparent migration from plain JSON.
  ///
  /// Priority:
  /// 1. `tombstones.enc` — encrypted format (current).
  /// 2. `tombstones.json` — legacy plain JSON; migrated to encrypted on load.
  ///    The plain file is deleted after successful migration.
  Future<void> tombstonesLoad() async {
    final directory = appStore.appDirectory.value;

    final plainJson = await readEncryptedFile('tombstones.enc');
    if (plainJson != null) {
      tombstonesFromJson(plainJson);
      return;
    }

    // Legacy path: plain tombstones.json — migrate to encrypted.
    final legacyFile = File('${directory.path}/Paranoid/tombstones.json');
    if (!await legacyFile.exists()) return;

    final json = await legacyFile.readAsString();
    tombstonesFromJson(json);
    // Persist encrypted and remove the plain file.
    await tombstonesSave();
    await legacyFile.delete();
    zprint('=== Vault: migrated tombstones.json → tombstones.enc');
  }

  /// Parses tombstones from a JSON string.
  void tombstonesFromJson(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['tombstones'] as List<dynamic>? ?? [];

    _tombstones.clear();
    for (final item in list) {
      _tombstones.add(Tombstone.fromJson(item as Map<String, dynamic>));
    }
  }

  /// Adds a tombstone for a deleted template.
  void addTemplateTombstone(String templateId) {
    _tombstones.add(Tombstone(
      id: templateId,
      type: TOMBSTONE_TYPE_TEMPLATE,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  // Creates a zip containing the vault (in clear) and the templates
  Future<File?> createZip(String? password) async {
    final directory = appStore.appDirectory.value;
    String json = entriesToJSON();

    // first of all, save the vault
    await saveVault();

    final file = File('${directory.path}/Paranoid/vault.json.tmp');
    await file.writeAsString(json);

    // Build a plaintext templates.json on the fly (the on-disk copy is now
    // encrypted as templates.enc, but the zip is the in-clear backup).
    final templatesTmp = File('${directory.path}/Paranoid/templates.json.tmp');
    final templatesJson = _templateManager.toPayloadJson();
    await templatesTmp.writeAsString(templatesJson);

    // create the zip file
    try {
      final zipFile = File('${directory.path}/Paranoid/vault.zip.tmp');
      final encoder = ZipFileEncoder();
      encoder.create(zipFile.path);
      await encoder.addFile(File.fromUri(Uri.file('${directory.path}/Paranoid/vault.json.tmp')), 'vault.json');
      await encoder.addFile(templatesTmp, 'templates.json');

      // Include OTP entries in the backup if they exist
      if (appStore.otpVault.entries.isNotEmpty) {
        final otpFile = File('${directory.path}/Paranoid/otp.json.tmp');
        await otpFile.writeAsString(appStore.otpVault.toJson());
        await encoder.addFile(otpFile, 'otp.json');
        await otpFile.delete();
      }

      // Include workspaces in the backup if any exist
      if (appStore.workspaceVault.workspaces.isNotEmpty) {
        final wsFile = File('${directory.path}/Paranoid/workspaces.json.tmp');
        await wsFile.writeAsString(appStore.workspaceVault.toJson());
        await encoder.addFile(wsFile, 'workspaces.json');
        await wsFile.delete();
      }

      encoder.close();

      await file.delete();
      if (await templatesTmp.exists()) await templatesTmp.delete();

      if (password != null && password.isNotEmpty) {
        // Encrypt the zip file with the provided password using the triple encryption method
        return _encryptZipFile(zipFile, password);
      } else {
        // Return unencrypted zip
        return zipFile.rename('${directory.path}/Paranoid/vault.zip');
      }
    } catch (e) {
      alertDialog(title: 'Error', content: e.toString());
    }

    return null;
  }

  // Internal method to encrypt a zip file with triple encryption
  Future<File> _encryptZipFile(File zipFile, String password) async {
    final directory = appStore.appDirectory.value;
    final encryptedZip = File('${directory.path}/Paranoid/vault.enc.xzip.tmp');

    final salt = generateSalt();
    final keyMaterial = await deriveKeyMaterialAsync(password, salt);

    final zipBytes = await zipFile.readAsBytes();
    final encryptedBytes = encBytes3(zipBytes, keyMaterial);

    // Prepend the salt (16 bytes) to the encrypted data
    final output = <int>[...salt, ...encryptedBytes];

    await encryptedZip.writeAsBytes(output);
    await zipFile.delete();
    return encryptedZip.rename('${directory.path}/Paranoid/vault.enc.xzip');
  }

  Future<void> deleteBackup() async {
    final directory = appStore.appDirectory.value;

    // delete all zip and xzip files in directory
    final files = directory.listSync();
    for (var file in files) {
      if (file.path.endsWith('.zip') || file.path.endsWith('.xzip')) {
        await file.delete();
      }
    }
  }

  Future<void> backupExport(String? password) async {
    await deleteBackup();

    final File? zip = await createZip(password);

    if (zip == null) {
      alertDialog(title: 'Error', content: 'Error creating zip');
      return;
    }

    if (!IS_DESKTOP) {
      try {
        await SharePlus.instance.share(ShareParams(files: [XFile(zip.path)]));
        deleteBackup();
      } on PlatformException catch (e) {
        alertDialog(title: 'Share Error', content: e.message ?? 'An error occurred');
        zprint("=== ERROR: ${e.message}");
      } catch (e) {
        alertDialog(title: 'Share Error', content: e.toString());
        zprint("=== ERROR: ${e.toString()}");
      }
    } else {
      final location = await getSaveLocation(
        suggestedName: password != null && password.isNotEmpty ? 'paranoid-export.xzip' : 'paranoid-export.zip',
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'ZIP files',
            extensions: password != null && password.isNotEmpty ? ['xzip'] : ['zip'],
          ),
        ],
      );

      if (location == null) {
        await zip.delete();
        await deleteBackup();
        return;
      }

      // copy the file to the selected path
      await zip.copy(location.path);
      await zip.delete();
      await deleteBackup();
    }
  }

  Future<void> backupImport(String? password) async {
    final directory = appStore.appDirectory.value;

    final XFile? result = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'ZIP files',
          extensions: ['zip', 'xzip'],
        ),
      ],
    );

    if (result == null) return;

    try {
      File file = File(result.path);
      if (file.path.endsWith('.xzip')) {
        if (password == null || password.isEmpty) {
          alertDialog(title: 'Error', content: 'Password required for encrypted backup');
          return;
        }
        // Handle encrypted zip file
        file = await _decryptZipFile(file, password);
      } else {
        // For .zip files, just copy to temp location
        File zipFile = File('${directory.path}/Paranoid/vault.zip');
        await file.copy(zipFile.path);
        file = zipFile;
      }

      final decoder = ZipDecoder();
      final zip = decoder.decodeBytes(file.readAsBytesSync());

      // Decode vault.json + templates.json together (format 1 backups are
      // migrated with their own templates) before touching the vault.
      final templateFile = zip.firstWhere((file) => file.name == 'templates.json');
      final vaultFile = zip.firstWhere((file) => file.name == 'vault.json');
      final decoded = decodePayload(utf8.decode(vaultFile.content), utf8.decode(templateFile.content));

      // Templates are merged by id, entries are replaced.
      _templateManager.appendTemplates(decoded.templates);
      _entries.assignAll(decoded.entries);

      // Restore OTP entries if present in the backup
      try {
        final otpFile = zip.firstWhere((file) => file.name == 'otp.json');
        final otpJSON = utf8.decode(otpFile.content);
        appStore.otpVault.fromJson(otpJSON);
      } catch (_) {
        // otp.json not present in older backups — ignore
      }

      // Restore workspaces if present in the backup (optional section)
      try {
        final wsFile = zip.firstWhere((file) => file.name == 'workspaces.json');
        final wsJSON = utf8.decode(wsFile.content);
        appStore.workspaceVault.fromJson(wsJSON);
      } catch (_) {
        // workspaces.json not present in older backups — ignore
      }

      // Strip workspace IDs from imported entries that don't match any
      // restored workspace (Decision 9 / Section 10 of the design spec —
      // backups from older app versions or partial restores can leave
      // entries pointing at non-existent workspaces).
      final knownWsIds = appStore.workspaceVault.workspaces.map((w) => w.id).toSet();
      for (final entry in _entries) {
        entry.workspaceIds.removeWhere((id) => !knownWsIds.contains(id));
      }
      for (final entry in appStore.otpVault.entries) {
        entry.workspaceIds.removeWhere((id) => !knownWsIds.contains(id));
      }

      // save the vault (await so the success dialog only shows once persisted)
      await saveVault(force: true);

      // delete the zip file
      await file.delete();
      deleteBackup();

      alertDialog(title: 'Success', content: 'Backup imported successfully');
    } on DataFormatTooNewException catch (e) {
      alertDialog(title: 'Error', content: e.message);
      deleteBackup();
    } catch (e) {
      alertDialog(title: 'Error', content: 'Invalid backup file or wrong password');
      deleteBackup();
    }
  }

  // Internal method to decrypt a zip file with triple decryption
  Future<File> _decryptZipFile(File encryptedFile, String password) async {
    final directory = appStore.appDirectory.value;
    File encZipFile = File('${directory.path}/Paranoid/vault.enc.xzip');
    await encryptedFile.copy(encZipFile.path);

    final allBytes = await encZipFile.readAsBytes();

    // First SALT_LENGTH bytes are the salt
    final salt = Uint8List.fromList(allBytes.sublist(0, SALT_LENGTH));
    final encryptedBytes = allBytes.sublist(SALT_LENGTH);

    final keyMaterial = await deriveKeyMaterialAsync(password, salt);
    final decryptedBytes = decBytes3(encryptedBytes, keyMaterial);

    final decryptedZipFile = File('${directory.path}/Paranoid/vault.zip');
    await decryptedZipFile.writeAsBytes(decryptedBytes);
    await encZipFile.delete();
    return decryptedZipFile;
  }

  /// Loads templates, entries, tombstones, OTP entries, workspaces and the
  /// sync manifest from disk.
  ///
  /// Entries and templates are decoded together with [decodePayload]: format 1
  /// data is migrated and immediately saved in [DATA_FORMAT]. Data in a newer
  /// format throws [DataFormatTooNewException] before anything is changed.
  Future<void> loadVault() async {
    // Use derivedKeyBytes as the session-active check; the password is cleared
    // from memory after successful login (ISSUE-09).
    if (appStore.derivedKeyBytes == null) return;

    final templatesJson = await _templateManager.readRaw();
    final legacyTemplates = await _templateManager.hasOnlyLegacyFile();
    final vaultJson = await readEncryptedFile('vault.enc');
    final decoded = decodePayload(vaultJson, templatesJson);

    // Missing files keep what is in memory (e.g. the default templates).
    if (templatesJson != null) {
      _templateManager.loadDecoded(decoded.templates, fromLegacyFile: legacyTemplates);
    }
    if (vaultJson != null) _entries.assignAll(decoded.entries);

    await tombstonesLoad();
    await appStore.otpVault.load();
    await appStore.workspaceVault.load();
    await appStore.reconcileCurrentWorkspace();
    _syncManifest = await SyncManifest.load();

    if (decoded.migrated) {
      zprint('=== Vault: migrated entries/templates to data format $DATA_FORMAT');
      await saveVault(force: true, notifySync: false);
    }
  }

  FormTemplate? getTemplate(String id) {
    return _templateManager.getTemplate(id);
  }

  FormTemplate duplicateTemplate(FormTemplate template) {
    return _templateManager.duplicateTemplate(template);
  }

  void templateRemove(FormTemplate template) {
    addTemplateTombstone(template.id);
    return _templateManager.removeTemplate(template);
  }

  void templatesSave(bool force) async {
    await _templateManager.save(force);
  }
}
