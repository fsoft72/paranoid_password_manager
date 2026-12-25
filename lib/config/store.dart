// ignore_for_file: constant_identifier_names

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:local_auth/local_auth.dart';
import 'package:no_screenshot/no_screenshot.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../models/form_template.dart';
import '../models/tombstone.dart';
import '../models/vault.dart';
import '../models/workspace_vault.dart';
import '../otp/otp_vault.dart';
import '../screens/master_password_screen.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_scheduler.dart';
import '../sync/google_drive_backend.dart';
import 'env.dart';
import 'secure_storage_options.dart';
import '../utils.dart';

/// Represents the current state of the background sync process.
enum SyncStatus {
  idle,
  checking,
  syncing,
  synced,
  error,
  offline,
  pendingPush,
}

/// Maximum login lockout delay in seconds (5-minute cap).
const LOGIN_LOCKOUT_CAP_SECONDS = 300;

/// Size of the fast-unlock wrapping key in bytes (AES-256).
const WRAP_KEY_SIZE_BYTES = 32;

const SETTING_SAVE_JSON = "saveJSON";
const SETTING_ENABLE_BIOMETRIC = "enableBiometric";
// Legacy key — kept only for migration cleanup; no longer written.
const SETTING_MASTER_PASSWORD = "masterPassword";
// Derived-key storage: stores PBKDF2 output + salt instead of the plaintext password.
const SETTING_DERIVED_KEY = "derivedKey";
const SETTING_DERIVED_SALT = "derivedSalt";
const SETTING_INACTIVITY_TIMEOUT = "inactivityTimeout";
const SETTING_SYNC_ENABLED = "syncEnabled";
const SETTING_SYNC_BACKEND = "syncBackend";
const SETTING_SYNC_REMOTE_PATH = "syncRemotePath";
const SETTING_LAST_SYNC_AT = "lastSyncAt";
// Set when the sync password changed and the remote must be replaced with local data.
const SETTING_SYNC_REPLACE_REMOTE = "syncReplaceRemote";
const SETTING_DEVICE_ID = "deviceId";
const SETTING_GOOGLE_CLIENT_ID = "googleClientId";
const SETTING_GOOGLE_CLIENT_SECRET = "googleClientSecret";
const SETTING_SYNC_PASSWORD = "syncPassword";
const SETTING_ALLOW_SCREENSHOTS = "allowScreenshots";
// Fast-unlock: cache the PBKDF2-derived key under Keystore/Keychain so the
// vault opens instantly on subsequent launches without re-running PBKDF2.
const SETTING_FAST_UNLOCK_ENABLED = "fastUnlockEnabled";
const SETTING_FAST_UNLOCK_WRAP_KEY = "fastUnlockWrapKey";
const SETTING_FAST_UNLOCK_BLOB = "fastUnlockBlob";
const SETTING_CURRENT_WORKSPACE_ID = "currentWorkspaceId";

class AppStore extends GetxController {
  Rx<Vault> vault = Rx<Vault>(Vault());
  RxString password = "".obs;
  Uint8List? derivedKeyBytes;
  Uint8List? vaultSalt;
  RxBool vaultExists = false.obs;
  RxString searchQuery = ''.obs;

  /// When not empty, the password list shows only the entries with this tag.
  RxString tagFilter = ''.obs;

  Rx<Directory> appDirectory = Rx<Directory>(Directory(""));
  RxBool supportsBiometric = false.obs;

  RxBool isMasterPasswordSaved = false.obs;

  // Config settings
  RxBool saveJSON = false.obs;
  RxBool enableBiometric = false.obs;
  RxInt inactivityTimeout = 0.obs;
  // Screenshots are blocked by default (FLAG_SECURE + app-switcher blur).
  // The user can opt-in via the Misc settings tab.
  RxBool allowScreenshots = false.obs;
  // Fast unlock: silently restore the derived key on launch. Default ON.
  RxBool fastUnlockEnabled = true.obs;

  // Sync state
  RxBool syncEnabled = false.obs;
  Rx<SyncStatus> syncStatus = SyncStatus.idle.obs;
  RxString syncStatusMessage = ''.obs;
  RxString syncBackendType = ''.obs;
  RxString syncRemotePath = ''.obs;

  /// Time of the last successful sync check or sync, in ms since epoch UTC (0 = never).
  RxInt lastSyncAt = 0.obs;

  /// True while the remote still holds data under a previous sync password.
  /// The next sync replaces it with local data, then clears this flag.
  RxBool syncReplaceRemote = false.obs;
  RxString deviceId = ''.obs;
  RxString googleClientId = ''.obs;
  RxString googleClientSecret = ''.obs;
  RxString syncPasswordHash = ''.obs;

  /// Key-derivation progress: 0.0 – 1.0; updated during PBKDF2 computation.
  RxDouble kdfProgress = 0.0.obs;

  // ---------------------------------------------------------------------------
  // Login rate-limiting (ISSUE-15)
  // ---------------------------------------------------------------------------

  /// Number of consecutive failed login attempts in this session.
  int _failedLoginAttempts = 0;

  /// The earliest time the user is allowed to attempt login again.
  /// Null means no current lockout.
  DateTime? _loginLockedUntil;

  /// Returns true when the user is temporarily locked out.
  /// Always false in [DEBUG_MODE] so development is not impeded.
  bool get isLoginLocked {
    if (DEBUG_MODE) return false;
    if (_loginLockedUntil == null) return false;
    return DateTime.now().isBefore(_loginLockedUntil!);
  }

  /// Time remaining until the lockout expires, or [Duration.zero] if not locked.
  Duration get loginLockRemaining {
    if (!isLoginLocked) return Duration.zero;
    return _loginLockedUntil!.difference(DateTime.now());
  }

  /// Records a failed login attempt and sets a progressive lockout delay.
  ///
  /// Delay schedule (seconds): 1, 2, 4, 8, 16, 32, 64, 128, 256, 300 (cap).
  /// Has no effect in [DEBUG_MODE].
  void recordFailedAttempt() {
    if (DEBUG_MODE) return;
    _failedLoginAttempts++;
    // 2^(n-1), capped at 300 s (5 min)
    final delaySecs = (1 << (_failedLoginAttempts - 1)).clamp(1, LOGIN_LOCKOUT_CAP_SECONDS);
    _loginLockedUntil = DateTime.now().add(Duration(seconds: delaySecs));
    zprint('=== Login: failed attempt $_failedLoginAttempts, locked for ${delaySecs}s');
  }

  /// Resets the failed-attempt counter on successful authentication.
  void recordSuccessfulLogin() {
    _failedLoginAttempts = 0;
    _loginLockedUntil = null;
  }

  /// The global OTP vault instance.
  final OtpVault otpVault = OtpVault();

  /// The global workspace vault instance.
  final WorkspaceVault workspaceVault = WorkspaceVault();

  /// Reactive ID of the currently-selected workspace.
  ///
  /// Empty string means "All" (no filter). Persisted locally per-device
  /// via [secureStorage]; not synced.
  RxString currentWorkspaceId = ''.obs;

  /// The global sync engine instance.
  final SyncEngine syncEngine = SyncEngine();

  /// The global sync scheduler for automatic background sync.
  late final SyncScheduler syncScheduler;

  // Primary secure store: a dedicated, single-backend file (see
  // [kSecureAndroidOptions]). Earlier versions used the default-options file
  // here, which a second instance poisoned by writing to it with a different
  // Android backend; values then failed to survive a cold start.
  final secureStorage = const FlutterSecureStorage(aOptions: kSecureAndroidOptions);
  // Dedicated storage slot for fast-unlock key material.
  //
  // Android: EncryptedSharedPreferences — AES-256-GCM at rest, backed by
  // an Android Keystore master key that is hardware-bound and non-exportable.
  // iOS:     Keychain with `first_unlock_this_device` — the item is usable
  // only after the first post-boot device unlock and is never included in
  // iCloud backups.
  //
  // This instance MUST live in its own Android SharedPreferences file. The
  // default `secureStorage` above uses the RSA/AES KeyStore backend
  // (encryptedSharedPreferences: false) while this one uses Jetpack's
  // EncryptedSharedPreferences. The two backends cannot read each other's
  // entries, so sharing a file makes one corrupt the other's values and throw
  // InvalidKeyException on read/write (those errors are swallowed elsewhere,
  // silently dropping settings like enableBiometric / fastUnlockEnabled).
  // A distinct `sharedPreferencesName` - not merely a separate Dart instance -
  // is what actually isolates the file.
  final FlutterSecureStorage _fastUnlockStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
      sharedPreferencesName: 'paranoid_fast_unlock',
    ),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  final LocalAuthentication auth = LocalAuthentication();

  Vault getVault() {
    return vault.value;
  }

  /// One-time migration from the legacy default-options secure-storage file to
  /// the dedicated [kSecureAndroidOptions] file.
  ///
  /// Older builds stored everything in the default file, which a second
  /// instance poisoned (two Android backends on one file) so values stopped
  /// surviving cold starts. We now use a fresh, single-backend file; this copies
  /// any still-readable data from the old file into it on the first launch after
  /// the update. On a poisoned install the old `readAll()` simply yields nothing
  /// (or throws and is skipped) and the app starts clean. Guarded by a flag so
  /// it runs only once. The fast-unlock blob is intentionally NOT migrated - it
  /// is re-created on the next successful unlock via [persistFastUnlock].
  Future<void> _migrateLegacySecureStorage() async {
    const flag = 'secure_store_migrated_v2';

    try {
      if (await secureStorage.read(key: flag) == 'true') return;
    } catch (_) {
      // A fresh file should never throw here; fall through and migrate anyway.
    }

    try {
      const legacy = FlutterSecureStorage();
      final legacyData = await legacy.readAll();
      var copied = 0;
      for (final entry in legacyData.entries) {
        if (entry.key == flag) continue;
        if (entry.key == SETTING_FAST_UNLOCK_WRAP_KEY) continue;
        if (entry.key == SETTING_FAST_UNLOCK_BLOB) continue;
        await secureStorage.write(key: entry.key, value: entry.value);
        copied++;
      }
      zprint('=== AppStore: migrated $copied legacy secure-storage keys');
    } catch (e) {
      zprint('=== AppStore: legacy secure-storage migration skipped: $e');
    }

    try {
      await secureStorage.write(key: flag, value: 'true');
    } catch (e) {
      zprint('=== AppStore: failed to set secure-storage migration flag: $e');
    }
  }

  /// Reads a raw string setting from [secureStorage], returning null if the
  /// key is absent or the read throws. Errors are logged, never propagated, so
  /// a single unreadable key cannot abort [init]. Callers apply their own
  /// default via `?? ...`.
  Future<String?> _readSetting(String key) async {
    try {
      return await secureStorage.read(key: key);
    } catch (e) {
      zprint('=== AppStore: failed to read $key: $e');
      return null;
    }
  }

  /// Writes a string setting to [secureStorage], swallowing and logging any
  /// error so a failed write never propagates to the caller.
  Future<void> _writeSetting(String key, String value) async {
    try {
      await secureStorage.write(key: key, value: value);
    } catch (e) {
      zprint('=== AppStore: failed to write $key: $e');
    }
  }

  Future<bool> init() async {
    syncScheduler = SyncScheduler();
    appDirectory.value = await getApplicationDocumentsDirectory();
    try {
      supportsBiometric.value = await auth.canCheckBiometrics;
      if (supportsBiometric.value) {
        List<BiometricType> availableBiometrics = await auth.getAvailableBiometrics();
        supportsBiometric.value = availableBiometrics.isNotEmpty;
      }
    } catch (e) {
      supportsBiometric.value = false;
    }

    // --- Load settings from secure storage ---
    // checkIsMasterPasswordSaved swallows its own errors, so no guard is needed.
    await _migrateLegacySecureStorage();
    saveJSON.value = await _readSetting(SETTING_SAVE_JSON) == 'true';
    enableBiometric.value = await _readSetting(SETTING_ENABLE_BIOMETRIC) == 'true';
    isMasterPasswordSaved.value = await checkIsMasterPasswordSaved();
    inactivityTimeout.value = int.tryParse(await _readSetting(SETTING_INACTIVITY_TIMEOUT) ?? '0') ?? 0;

    // Screenshot policy: default OFF (secure) when setting is absent.
    allowScreenshots.value = await _readSetting(SETTING_ALLOW_SCREENSHOTS) == 'true';
    await _applyScreenshotPolicy();

    // Fast-unlock preference: default ON. Any value other than "false" enables
    // it (an unreadable/absent key reads as null, which also keeps it ON).
    fastUnlockEnabled.value = await _readSetting(SETTING_FAST_UNLOCK_ENABLED) != 'false';

    // Silently restore the derived key if the user has fast unlock enabled.
    // Failure (stale cache, rotated Keystore key, etc.) is silent — the user
    // will see the MasterPasswordScreen on the next tick and enter the password.
    if (fastUnlockEnabled.value) {
      await tryFastUnlock();
    }

    // Sync settings
    syncEnabled.value = await _readSetting(SETTING_SYNC_ENABLED) == 'true';
    syncBackendType.value = await _readSetting(SETTING_SYNC_BACKEND) ?? '';
    syncRemotePath.value = await _readSetting(SETTING_SYNC_REMOTE_PATH) ?? 'ParanoidPasswordManager';
    lastSyncAt.value = int.tryParse(await _readSetting(SETTING_LAST_SYNC_AT) ?? '') ?? 0;
    syncReplaceRemote.value = await _readSetting(SETTING_SYNC_REPLACE_REMOTE) == 'true';
    // User-provided overrides from secure storage (may be empty)
    googleClientId.value = await _readSetting(SETTING_GOOGLE_CLIENT_ID) ?? '';
    googleClientSecret.value = await _readSetting(SETTING_GOOGLE_CLIENT_SECRET) ?? '';
    // Sync password (stored as SHA-256 hash, 64 chars)
    syncPasswordHash.value = await _readSetting(SETTING_SYNC_PASSWORD) ?? '';

    // Device ID: generate once and persist.
    String? storedDeviceId = await _readSetting(SETTING_DEVICE_ID);
    if (storedDeviceId == null || storedDeviceId.isEmpty) {
      storedDeviceId = const Uuid().v4();
      await _writeSetting(SETTING_DEVICE_ID, storedDeviceId);
    }
    deviceId.value = storedDeviceId;

    // Initialize sync backend if enabled
    if (syncEnabled.value && syncBackendType.value.isNotEmpty) {
      await _initSyncBackend();
    }

    currentWorkspaceId.value = await _readSetting(SETTING_CURRENT_WORKSPACE_ID) ?? '';

    return true;
  }

  /// Initializes the appropriate sync backend based on [syncBackendType].
  Future<void> _initSyncBackend() async {
    try {
      if (syncBackendType.value == 'google_drive') {
        final backend = GoogleDriveBackend();
        await backend.initialize({
          'remotePath': syncRemotePath.value,
          'clientId': effectiveClientId,
          'clientSecret': effectiveClientSecret,
        });
        syncEngine.setBackend(backend);
        zprint('=== AppStore: Google Drive backend initialized');
      }
      // Future backends can be added here (FTP, WebDAV, etc.)
    } catch (e) {
      zprint('=== AppStore: Failed to init sync backend: $e');
    }
  }

  /// Returns the effective Client ID: user override if set, otherwise .env value.
  String get effectiveClientId => googleClientId.value.isNotEmpty ? googleClientId.value : ENV_GOOGLE_CLIENT_ID;

  /// Returns the effective Client Secret: user override if set, otherwise .env value.
  String get effectiveClientSecret =>
      googleClientSecret.value.isNotEmpty ? googleClientSecret.value : ENV_GOOGLE_CLIENT_SECRET;

  /// Saves sync configuration to secure storage and initializes the backend.
  Future<void> setSyncConfig({
    required bool enabled,
    required String backend,
    required String remotePath,
    String? clientId,
    String? clientSecret,
  }) async {
    syncEnabled.value = enabled;
    syncBackendType.value = backend;
    syncRemotePath.value = remotePath;
    if (clientId != null) googleClientId.value = clientId;
    if (clientSecret != null) googleClientSecret.value = clientSecret;

    try {
      await secureStorage.write(key: SETTING_SYNC_ENABLED, value: enabled.toString());
      await secureStorage.write(key: SETTING_SYNC_BACKEND, value: backend);
      await secureStorage.write(key: SETTING_SYNC_REMOTE_PATH, value: remotePath);
      if (clientId != null) {
        await secureStorage.write(key: SETTING_GOOGLE_CLIENT_ID, value: clientId);
      }
      if (clientSecret != null) {
        await secureStorage.write(key: SETTING_GOOGLE_CLIENT_SECRET, value: clientSecret);
      }
    } catch (e) {
      zprint('=== AppStore: failed to write sync config: $e');
    }

    if (enabled && backend.isNotEmpty) {
      await _initSyncBackend();
      // Start (or restart) the background scheduler so manual "Sync Now",
      // autosync-on-change and periodic polling work immediately within this
      // session. Without this the scheduler stays in its initial _stopped
      // state until the next app launch, so sync only worked after a
      // close/reopen.
      syncScheduler.start();
    } else {
      syncScheduler.stop();
      syncEngine.setBackend(GoogleDriveBackend()); // Reset
      syncStatus.value = SyncStatus.idle;
      syncStatusMessage.value = '';
    }
  }

  /// Records "now" as the time of the last successful sync and persists it.
  Future<void> markSynced() async {
    lastSyncAt.value = DateTime.now().millisecondsSinceEpoch;
    await _writeSetting(SETTING_LAST_SYNC_AT, lastSyncAt.value.toString());
  }

  /// Saves the hashed sync password to secure storage.
  ///
  /// The [hashedPassword] should be a 64-char SHA-256 hex string.
  /// Pass an empty string to clear the sync password.
  ///
  /// Replacing a previously set, different password marks the remote for
  /// replacement: whatever the remote holds is encrypted with the previous key
  /// and cannot be merged. The first password on this device never does: the
  /// remote may already hold another device's data under it, and must be merged.
  Future<void> setSyncPassword(String hashedPassword) async {
    final previous = syncPasswordHash.value;
    final changed = hashedPassword.isNotEmpty && previous.isNotEmpty && hashedPassword != previous;
    syncPasswordHash.value = hashedPassword;
    try {
      await secureStorage.write(key: SETTING_SYNC_PASSWORD, value: hashedPassword);
    } catch (e) {
      zprint('=== AppStore: failed to write sync password: $e');
    }
    if (changed) {
      syncReplaceRemote.value = true;
      await _writeSetting(SETTING_SYNC_REPLACE_REMOTE, 'true');
    }
  }

  /// Clears the "replace remote" flag after the remote was re-written.
  Future<void> markRemoteReplaced() async {
    syncReplaceRemote.value = false;
    await _writeSetting(SETTING_SYNC_REPLACE_REMOTE, 'false');
  }

  /// Returns the stored sync password hash, or empty string if not set.
  String getSyncPasswordHash() {
    return syncPasswordHash.value;
  }

  void setSaveJSON(bool value) {
    saveJSON.value = value;

    try {
      secureStorage.write(key: SETTING_SAVE_JSON, value: value.toString());
    } catch (e) {
      zprint('=== AppStore: failed to write SETTING_SAVE_JSON: $e');
    }
  }

  /// Persists the screenshot policy and immediately applies it to the
  /// platform (FLAG_SECURE on Android, app-switcher blur on iOS).
  Future<void> setAllowScreenshots(bool value) async {
    allowScreenshots.value = value;
    try {
      await secureStorage.write(key: SETTING_ALLOW_SCREENSHOTS, value: value.toString());
    } catch (e) {
      zprint('=== AppStore: failed to write SETTING_ALLOW_SCREENSHOTS: $e');
    }
    await _applyScreenshotPolicy();
  }

  /// Applies [allowScreenshots] to the native platform.
  Future<void> _applyScreenshotPolicy() async {
    if (allowScreenshots.value) {
      await NoScreenshot.instance.screenshotOn();
    } else {
      await NoScreenshot.instance.screenshotOff();
    }
  }

  // ---------------------------------------------------------------------------
  // Fast unlock
  //
  // Threat model:
  //   - Attacker who steals a device backup / sandbox dump without the device
  //     being unlocked ⇒ gets only ciphertext. The wrapping key is bound to
  //     the platform secure enclave (Android Keystore / iOS Keychain) and is
  //     not exportable.
  //   - Attacker who steals `vault.enc` in isolation ⇒ PBKDF2 brute-force
  //     surface is unchanged (210k iterations, OWASP floor).
  //   - OS-level credential/biometric enrollment change ⇒ Keystore rotates the
  //     master key, unwrap fails, user falls back to master-password entry and
  //     the stale blob is cleared automatically.
  // ---------------------------------------------------------------------------

  /// Persists the fast-unlock toggle and clears the cached blob when disabled.
  ///
  /// When re-enabling mid-session, the current in-memory key material (if any)
  /// is persisted immediately so the next launch is already fast.
  Future<void> setFastUnlockEnabled(bool value) async {
    fastUnlockEnabled.value = value;
    try {
      await secureStorage.write(key: SETTING_FAST_UNLOCK_ENABLED, value: value.toString());
    } catch (e) {
      zprint('=== AppStore: failed to write SETTING_FAST_UNLOCK_ENABLED: $e');
    }
    if (value) {
      await persistFastUnlock();
    } else {
      await clearFastUnlock();
    }
  }

  /// Attempts to unwrap the cached derived key using the per-install wrapping
  /// key from the secure enclave. On success populates [derivedKeyBytes] and
  /// [vaultSalt]; the existing verify-check in [Vault.checkMasterPassword]
  /// will then skip PBKDF2.
  ///
  /// When biometric login is enabled, the unwrap is gated by a successful
  /// biometric prompt — otherwise the cache would let anyone who can unlock
  /// the device (e.g. with the PIN) open the vault, defeating the purpose of
  /// having biometric login enabled. Failure or cancellation aborts the
  /// fast-unlock path and the user falls through to [MasterPasswordScreen].
  ///
  /// Returns true on success. On any failure (missing blob, GCM auth tag
  /// mismatch, corrupted data, rotated Keystore master key) the stale blob
  /// is cleared and the method returns false.
  Future<bool> tryFastUnlock() async {
    if (!fastUnlockEnabled.value) return false;
    if (derivedKeyBytes != null) return true;

    // Nothing to unlock with: asking for a fingerprint would only lead to the
    // password screen anyway.
    final storedBlob = await _fastUnlockStorage.read(key: SETTING_FAST_UNLOCK_BLOB);
    if (storedBlob == null || storedBlob.isEmpty) return false;

    // Biometric gate: if the user enabled biometric login, require a successful
    // biometric authentication before unwrapping the cached key.
    if (enableBiometric.value && supportsBiometric.value) {
      try {
        final ok = await auth.authenticate(
          localizedReason: 'Authenticate to unlock your vault',
          options: const AuthenticationOptions(
            biometricOnly: true,
            stickyAuth: true,
          ),
        );
        if (!ok) {
          zprint('=== FastUnlock: biometric auth declined — falling back to password screen');
          return false;
        }
      } catch (e) {
        zprint('=== FastUnlock: biometric auth error ($e) — falling back to password screen');
        return false;
      }
    }

    try {
      final wrapKeyB64 = await _fastUnlockStorage.read(key: SETTING_FAST_UNLOCK_WRAP_KEY);
      final blob = await _fastUnlockStorage.read(key: SETTING_FAST_UNLOCK_BLOB);
      if (wrapKeyB64 == null || wrapKeyB64.isEmpty) return false;
      if (blob == null || blob.isEmpty) return false;

      // blob = base64(nonce):base64(ciphertext)
      final colonIdx = blob.indexOf(':');
      if (colonIdx < 0) return false;
      final nonceBytes = base64.decode(blob.substring(0, colonIdx));
      final ciphertext = blob.substring(colonIdx + 1);

      final wrapKey = keyFromBytes(base64.decode(wrapKeyB64));
      final nonce = nonceFromBytes(Uint8List.fromList(nonceBytes));

      final plaintextJson = decryptStringGcm(ciphertext, wrapKey, nonce);
      final map = jsonDecode(plaintextJson) as Map<String, dynamic>;

      final keyBytes = base64.decode(map['key'] as String);
      final saltBytes = base64.decode(map['salt'] as String);

      if (keyBytes.length < KEY_MATERIAL_LENGTH) {
        // Zero temporary key material before returning.
        keyBytes.fillRange(0, keyBytes.length, 0);
        saltBytes.fillRange(0, saltBytes.length, 0);
        return false;
      }

      derivedKeyBytes = Uint8List.fromList(keyBytes);
      vaultSalt = Uint8List.fromList(saltBytes);
      // Zero the temporary decoded key material — only [derivedKeyBytes] and
      // [vaultSalt] should hold the live copies.
      keyBytes.fillRange(0, keyBytes.length, 0);
      saltBytes.fillRange(0, saltBytes.length, 0);
      zprint('=== FastUnlock: cached key restored, skipping PBKDF2');
      return true;
    } catch (e) {
      zprint('=== FastUnlock: unwrap failed ($e) — clearing stale blob');
      await clearFastUnlock();
      return false;
    }
  }

  /// Wraps the current [derivedKeyBytes] + [vaultSalt] under a per-install
  /// 256-bit wrapping key held in Keystore/Keychain. No-op if fast unlock is
  /// disabled or no key material is in memory.
  Future<void> persistFastUnlock() async {
    if (!fastUnlockEnabled.value) return;
    if (derivedKeyBytes == null || vaultSalt == null) return;

    // Reuse the per-install wrap key if present; otherwise mint a fresh one.
    var wrapKeyB64 = await _fastUnlockStorage.read(key: SETTING_FAST_UNLOCK_WRAP_KEY);
    if (wrapKeyB64 == null || wrapKeyB64.isEmpty) {
      final rng = Random.secure();
      final wrapKeyBytes = Uint8List.fromList(List<int>.generate(WRAP_KEY_SIZE_BYTES, (_) => rng.nextInt(256)));
      wrapKeyB64 = base64.encode(wrapKeyBytes);
      await _fastUnlockStorage.write(key: SETTING_FAST_UNLOCK_WRAP_KEY, value: wrapKeyB64);
      // Zero the wrapping key bytes — only the base64-encoded form is persisted.
      wrapKeyBytes.fillRange(0, wrapKeyBytes.length, 0);
    }

    final wrapKey = keyFromBytes(base64.decode(wrapKeyB64));
    final nonce = generateNonce();
    final nonceIv = nonceFromBytes(nonce);

    final plaintextJson = jsonEncode({
      'salt': base64.encode(vaultSalt!),
      'key': base64.encode(derivedKeyBytes!),
    });

    final ciphertext = encryptStringGcm(plaintextJson, wrapKey, nonceIv);
    final blob = '${base64.encode(nonce)}:$ciphertext';

    await _fastUnlockStorage.write(key: SETTING_FAST_UNLOCK_BLOB, value: blob);
  }

  /// Stores the validated key for the next unlocks: the fingerprint button of
  /// the lock screen ([updateBiometricKey]) and the unlock at launch
  /// ([persistFastUnlock]). Each is a no-op when its setting is off.
  ///
  /// Call it once the key is known to be right: after creating the vault and
  /// after a successful unlock. Enabling biometric login during vault creation
  /// stores nothing, because the key does not exist yet at that point.
  Future<void> persistUnlockKey() async {
    await updateBiometricKey();
    await persistFastUnlock();
  }

  /// Removes the cached blob and the per-install wrap key.
  ///
  /// Called on explicit logout, on [setFastUnlockEnabled]`(false)`, and
  /// whenever the existing encryption check fails (stale / rotated key).
  Future<void> clearFastUnlock() async {
    await _fastUnlockStorage.delete(key: SETTING_FAST_UNLOCK_BLOB);
    await _fastUnlockStorage.delete(key: SETTING_FAST_UNLOCK_WRAP_KEY);
  }

  void setInactivityTimeout(int value) {
    inactivityTimeout.value = value;

    try {
      secureStorage.write(key: SETTING_INACTIVITY_TIMEOUT, value: value.toString());
    } catch (e) {
      zprint('=== AppStore: failed to write SETTING_INACTIVITY_TIMEOUT: $e');
    }
  }

  /// Persists the current workspace selection.
  ///
  /// Pass empty string for "All" (no filter). The startup guard in
  /// [reconcileCurrentWorkspace] resets a stale ID after sync deletions.
  Future<void> setCurrentWorkspaceId(String id) async {
    currentWorkspaceId.value = id;
    try {
      await secureStorage.write(key: SETTING_CURRENT_WORKSPACE_ID, value: id);
    } catch (e) {
      zprint('=== AppStore: failed to write SETTING_CURRENT_WORKSPACE_ID: $e');
    }
  }

  /// Lists every entry with [tag]: search and workspace are cleared so that no
  /// entry with that tag stays hidden.
  Future<void> filterByTag(String tag) async {
    tagFilter.value = tag;
    searchQuery.value = '';
    if (currentWorkspaceId.value.isEmpty) return;
    await setCurrentWorkspaceId('');
  }

  /// Resets [currentWorkspaceId] to '' if it points to a workspace that no
  /// longer exists. Call after [WorkspaceVault.load] and after sync.
  Future<void> reconcileCurrentWorkspace() async {
    if (currentWorkspaceId.value.isEmpty) return;
    if (workspaceVault.byId(currentWorkspaceId.value) == null) {
      await setCurrentWorkspaceId('');
    }
  }

  /// Deletes a workspace and removes its ID from every entry across vaults.
  ///
  /// Order:
  /// 1. Remove the workspace from [workspaceVault].
  /// 2. Add a `workspace` tombstone to the shared tombstones list.
  /// 3. Strip the ID from every [VaultEntry] and [OtpEntry].
  /// 4. Save the password vault (cascades vault.enc, otp.enc, tombstones.enc,
  ///    and workspaces.enc — see Vault.saveVault changes in a later task).
  /// 5. Reset [currentWorkspaceId] to '' if it was the deleted workspace.
  ///
  /// If a partial save fails, the tombstone is the source of truth on the
  /// next load/sync — orphan IDs are stripped on the next reload.
  Future<void> deleteWorkspace(String id) async {
    final vault = getVault();

    workspaceVault.removeInMemory(id);

    vault.tombstones.add(Tombstone(
      id: id,
      type: TOMBSTONE_TYPE_WORKSPACE,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    ));

    WorkspaceVault.stripWorkspaceFromEntries(
      vault.entries.map((e) => e.workspaceIds),
      id,
    );
    WorkspaceVault.stripWorkspaceFromEntries(
      otpVault.entries.map((e) => e.workspaceIds),
      id,
    );

    if (currentWorkspaceId.value == id) {
      await setCurrentWorkspaceId('');
    }

    await vault.saveVault(force: true);
    await workspaceVault.save();
  }

  void setEnableBiometric(bool value) async {
    enableBiometric.value = value;

    try {
      await secureStorage.write(key: SETTING_ENABLE_BIOMETRIC, value: value.toString());
    } catch (e) {
      zprint('=== AppStore: failed to write SETTING_ENABLE_BIOMETRIC: $e');
    }

    if (value == false) {
      deleteMasterPassword();
    } else {
      await updateBiometricKey();
    }
  }

  /// Persists biometric-unlock material by storing the current PBKDF2-derived
  /// key bytes and vault salt in secure storage.
  ///
  /// The plaintext master password is **never** written to storage.
  /// Must only be called after [deriveAndCacheKey] has populated [derivedKeyBytes]
  /// and [vaultSalt].
  Future<void> updateBiometricKey() async {
    if (!enableBiometric.value) return;
    if (derivedKeyBytes == null || vaultSalt == null) return;

    try {
      await secureStorage.write(
        key: SETTING_DERIVED_KEY,
        value: base64.encode(derivedKeyBytes!),
      );
      await secureStorage.write(
        key: SETTING_DERIVED_SALT,
        value: base64.encode(vaultSalt!),
      );
      // Remove any legacy plain-text password entry left by older versions.
      await secureStorage.delete(key: SETTING_MASTER_PASSWORD);
      isMasterPasswordSaved.value = true;
    } catch (e) {
      zprint('=== AppStore: failed to write biometric key material: $e');
    }
  }

  /// Restores derived key material from secure storage for biometric unlock.
  ///
  /// On success, [derivedKeyBytes] and [vaultSalt] are populated so that
  /// [vault.checkMasterPassword] can skip PBKDF2 re-derivation.
  /// The master password is never loaded from storage.
  /// Falls back to the legacy plain-text key only for migration purposes.
  Future<String> getMasterPassword() async {
    try {
      final keyB64 = await secureStorage.read(key: SETTING_DERIVED_KEY);
      final saltB64 = await secureStorage.read(key: SETTING_DERIVED_SALT);

      if (keyB64 != null && keyB64.isNotEmpty && saltB64 != null && saltB64.isNotEmpty) {
        derivedKeyBytes = base64.decode(keyB64);
        vaultSalt = base64.decode(saltB64);
        // Password is intentionally not stored; clear any residual in-memory value.
        password.value = "";
        return "";
      }

      // Legacy fallback: plain-text password stored by an older version.
      // This path will be used once and then superseded on the next biometric enable.
      password.value = await secureStorage.read(key: SETTING_MASTER_PASSWORD) ?? "";
      return password.value;
    } catch (e) {
      zprint('=== AppStore: failed to read master password from storage: $e');
      return "";
    }
  }

  /// Persists the password in memory (for the current session only) and updates
  /// biometric storage if biometrics are enabled and key material is available.
  void setMasterPassword(String value) {
    setPassword(value);
    // Derived key storage is updated separately via updateBiometricKey() once
    // PBKDF2 has completed (called from vault._migrateIterations or on enable).
  }

  /// Changes the master password and re-encrypts the entire vault under it.
  ///
  /// Derives fresh key material from [newPassword] with a new salt (current
  /// [PBKDF2_ITERATIONS] + HKDF), then re-encrypts every vault file from the
  /// in-memory state via [Vault.saveVault] and writes the new salt to
  /// `vault.meta`. The in-memory data loaded at login is the source of truth,
  /// so the old key is not needed for the re-encryption.
  ///
  /// Biometric and fast-unlock caches are refreshed so subsequent unlocks use
  /// the new key. The plaintext password is cleared once derivation completes.
  Future<void> changeMasterPassword(String newPassword) async {
    setPassword(newPassword);

    // Derive a fresh key from the new password with a brand-new salt.
    final salt = generateSalt();
    await deriveAndCacheKey(newPassword, salt);

    // Re-encrypt every vault file from in-memory state with the new key and
    // persist the new salt/iterations/kdf in vault.meta.
    await getVault().saveVault(force: true);

    // Refresh cached key material so biometric and fast-unlock paths use the
    // new key instead of the now-stale one.
    await persistUnlockKey();

    // Drop the plaintext password now that key derivation is complete.
    clearPassword();
  }

  Future<bool> checkIsMasterPasswordSaved() async {
    try {
      // Check new derived-key storage first.
      final k = await secureStorage.read(key: SETTING_DERIVED_KEY);
      if (k != null && k.isNotEmpty) return true;

      // Legacy: plain-text password from an older version.
      final p = await secureStorage.read(key: SETTING_MASTER_PASSWORD);
      if (p != null && p.isNotEmpty) return true;
    } catch (e) {
      zprint('=== AppStore: failed to check master password saved: $e');
    }

    return false;
  }

  Future<void> deleteMasterPassword() async {
    isMasterPasswordSaved.value = false;
    try {
      await secureStorage.delete(key: SETTING_DERIVED_KEY);
      await secureStorage.delete(key: SETTING_DERIVED_SALT);
      await secureStorage.delete(key: SETTING_MASTER_PASSWORD); // Legacy cleanup.
    } catch (e) {
      zprint('=== AppStore: failed to delete master password: $e');
    }
  }

  void setPassword(String password) {
    this.password.value = password;
  }

  String getPassword() {
    return password.value;
  }

  /// Zeroes the in-memory master password once it is no longer needed.
  ///
  /// Should be called immediately after [deriveAndCacheKey] completes
  /// successfully so the plaintext password is not held for the entire session.
  /// Dart strings are immutable so we can only clear the reference, not the
  /// underlying bytes, but this removes the only reachable reference to the
  /// secret and allows the GC to collect it.
  void clearPassword() {
    password.value = "";
  }

  /// Derives key material from [password] and [salt], caching the result
  /// in [derivedKeyBytes] and [vaultSalt].
  ///
  /// When [useHkdf] is true (default, v2 scheme), derives a single 32-byte
  /// PBKDF2 block and expands it to 96 bytes via HKDF-Expand — 3x faster
  /// than the legacy path. When false, derives 96 bytes directly from PBKDF2
  /// (3 blocks), used only when opening vaults that haven't migrated yet.
  ///
  /// [iterations] defaults to [PBKDF2_ITERATIONS]; pass a different value when
  /// opening an older vault saved with a different iteration count.
  /// Updates [kdfProgress] (0.0–1.0) for each completed PBKDF2 block.
  Future<void> deriveAndCacheKey(
    String password,
    Uint8List salt, {
    int iterations = PBKDF2_ITERATIONS,
    bool useHkdf = true,
  }) async {
    vaultSalt = salt;
    kdfProgress.value = 0.0;

    if (useHkdf) {
      // V2 KDF: single PBKDF2 block + HKDF-Expand to full key material.
      await for (final event in deriveKeyMaterialWithProgress(
        password,
        salt,
        iterations: iterations,
        outputLength: AES_KEY_SIZE_BYTES,
      )) {
        kdfProgress.value = event.progress;
        if (event.key != null) {
          derivedKeyBytes = hkdfExpand(
            event.key!,
            utf8.encode(HKDF_INFO),
            KEY_MATERIAL_LENGTH,
          );
          // Zero the intermediate PBKDF2 output — only [derivedKeyBytes] is needed.
          event.key!.fillRange(0, event.key!.length, 0);
        }
      }
    } else {
      // Legacy KDF: derive 96 bytes directly via PBKDF2 (3 blocks).
      await for (final event in deriveKeyMaterialWithProgress(
        password,
        salt,
        iterations: iterations,
      )) {
        kdfProgress.value = event.progress;
        if (event.key != null) derivedKeyBytes = event.key;
      }
    }
  }

  /// Returns the cached derived key material.
  ///
  /// Throws [StateError] if key material has not been derived yet.
  Uint8List getDerivedKeyBytes() {
    if (derivedKeyBytes == null) {
      throw StateError('Key material not derived yet. Call deriveAndCacheKey() first.');
    }
    return derivedKeyBytes!;
  }

  /// Adds the default `website` and `email` templates ([FormTemplate.defaults])
  /// when the vault has no template yet.
  void createTemplates() {
    final testVault = getVault();
    if (vault.value.templates.isNotEmpty) return;

    for (final template in FormTemplate.defaults()) {
      testVault.templateManager.addTemplate(template);
    }
  }

  Timer? _inactivityTimer;

  void startTimer() {
    if (derivedKeyBytes == null) return;
    if (inactivityTimeout.value == 0) return;

    stopTimer();
    zprint("=== Inactivity timer started - minutes: ${inactivityTimeout.value}");
    _inactivityTimer = Timer(Duration(minutes: inactivityTimeout.value), inactivity);
    // _inactivityTimer = Timer(Duration(seconds: inactivityTimeout.value), inactivity);
  }

  void stopTimer() {
    zprint("=== Inactivity timer stop");
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
  }

  /// Wipes all in-memory key material and navigates to the lock screen.
  ///
  /// Called either by the inactivity timer or directly when the app is
  /// about to be detached.  Zeroes the [derivedKeyBytes] buffer before
  /// releasing the reference so the GC does not keep a live copy of the
  /// key bytes on the heap longer than necessary.
  void lockSession() {
    zprint("=== lockSession: wiping key material");
    syncScheduler.stop();
    syncEngine.clearSession();
    syncStatus.value = SyncStatus.idle;
    syncStatusMessage.value = '';
    // Zero the key bytes before releasing the reference (ISSUE-10).
    if (derivedKeyBytes != null) {
      derivedKeyBytes!.fillRange(0, derivedKeyBytes!.length, 0);
      derivedKeyBytes = null;
    }
    if (vaultSalt != null) {
      vaultSalt!.fillRange(0, vaultSalt!.length, 0);
      vaultSalt = null;
    }
    // Clear OTP vault in-memory data.
    otpVault.clear();
    workspaceVault.clear();
    currentWorkspaceId.value = '';
    tagFilter.value = '';
    // Defensively clear the password string in case it was never purged
    // (e.g., biometric unlock paths that skip LoadingScreen.fetchData).
    clearPassword();
    Get.off(() => const MasterPasswordScreen());
  }

  void inactivity() {
    zprint("=== Inactivity timer expired");
    lockSession();
  }
}

final _appStore = AppStore().obs;
AppStore appStore = _appStore.value;
