// ignore_for_file: constant_identifier_names

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:no_screenshot/no_screenshot.dart';

import 'store.dart' show
    SETTING_SAVE_JSON,
    SETTING_INACTIVITY_TIMEOUT,
    SETTING_ALLOW_SCREENSHOTS,
    SETTING_FAST_UNLOCK_ENABLED,
    SETTING_CURRENT_WORKSPACE_ID;

/// Owns plain user-preferences state and their persistence to secure storage.
///
/// Split out of [AppStore] (high-priority "god object" decomposition).
/// Auth/biometric/crypto state lives in `AuthStore`; sync state in `SyncStore`.
class SettingsStore {
  final FlutterSecureStorage _storage;

  SettingsStore(this._storage);

  /// Whether the user opted to keep a plaintext copy of the vault on disk.
  RxBool saveJSON = false.obs;

  /// Inactivity timeout in minutes; 0 disables auto-lock.
  RxInt inactivityTimeout = 0.obs;

  /// Screenshots are blocked by default (FLAG_SECURE + app-switcher blur).
  RxBool allowScreenshots = false.obs;

  /// Fast unlock: silently restore the derived key on launch. Default ON.
  RxBool fastUnlockEnabled = true.obs;

  /// Reactive ID of the currently-selected workspace ('' = "All").
  RxString currentWorkspaceId = ''.obs;

  /// Loads all settings from secure storage and applies the screenshot policy.
  Future<void> load() async {
    saveJSON.value = await _storage.read(key: SETTING_SAVE_JSON) == 'true';
    inactivityTimeout.value = int.parse(await _storage.read(key: SETTING_INACTIVITY_TIMEOUT) ?? "0");
    allowScreenshots.value = await _storage.read(key: SETTING_ALLOW_SCREENSHOTS) == 'true';
    final fastUnlockRaw = await _storage.read(key: SETTING_FAST_UNLOCK_ENABLED);
    fastUnlockEnabled.value = fastUnlockRaw != 'false';
    currentWorkspaceId.value = await _storage.read(key: SETTING_CURRENT_WORKSPACE_ID) ?? '';
    await applyScreenshotPolicy();
  }

  /// Persists [saveJSON].
  void setSaveJSON(bool value) {
    saveJSON.value = value;
    _storage.write(key: SETTING_SAVE_JSON, value: value.toString());
  }

  /// Persists [inactivityTimeout] (in minutes).
  void setInactivityTimeout(int value) {
    inactivityTimeout.value = value;
    _storage.write(key: SETTING_INACTIVITY_TIMEOUT, value: value.toString());
  }

  /// Persists the screenshot policy and immediately applies it to the
  /// platform (FLAG_SECURE on Android, app-switcher blur on iOS).
  Future<void> setAllowScreenshots(bool value) async {
    allowScreenshots.value = value;
    await _storage.write(key: SETTING_ALLOW_SCREENSHOTS, value: value.toString());
    await applyScreenshotPolicy();
  }

  /// Applies [allowScreenshots] to the native platform.
  Future<void> applyScreenshotPolicy() async {
    if (allowScreenshots.value) {
      await NoScreenshot.instance.screenshotOn();
    } else {
      await NoScreenshot.instance.screenshotOff();
    }
  }

  /// Persists the fast-unlock toggle.
  ///
  /// The actual cached-key wrap/unwrap (and clear-on-disable) live in
  /// `AuthStore`; this method only owns the boolean preference.
  Future<void> setFastUnlockEnabled(bool value) async {
    fastUnlockEnabled.value = value;
    await _storage.write(key: SETTING_FAST_UNLOCK_ENABLED, value: value.toString());
  }

  /// Persists the current workspace selection. Empty string = "All".
  Future<void> setCurrentWorkspaceId(String id) async {
    currentWorkspaceId.value = id;
    await _storage.write(key: SETTING_CURRENT_WORKSPACE_ID, value: id);
  }
}
