// ignore_for_file: no_leading_underscores_for_local_identifiers, must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';

import 'package:liwe3/utils/debug.dart';

import '../components/biometric_enable.dart';
import '../config/env.dart' show IS_DESKTOP, ENV_GOOGLE_CLIENT_ID, ENV_GOOGLE_CLIENT_SECRET;
import '../sync/google_drive_backend.dart';
import '../utils.dart' show hashSyncPassword;
import '../utils/snackbar_helper.dart';

/// Controller for the Configuration screen managing password fields and sync settings.
class ConfigurationController extends GetxController {
  final TextEditingController passwordController1 = TextEditingController();
  final TextEditingController passwordController2 = TextEditingController();

  // Sync settings
  final TextEditingController googleDrivePathController = TextEditingController();
  final TextEditingController googleClientIdController = TextEditingController();
  final TextEditingController googleClientSecretController = TextEditingController();
  final TextEditingController ftpHostController = TextEditingController();
  final TextEditingController ftpPortController = TextEditingController(text: '21');
  final TextEditingController ftpUserController = TextEditingController();
  final TextEditingController ftpPasswordController = TextEditingController();
  final TextEditingController ftpPathController = TextEditingController(text: '/');
  final TextEditingController syncPasswordController = TextEditingController();

  RxBool googleDriveEnabled = false.obs;
  RxBool ftpEnabled = false.obs;
  RxBool syncPasswordObscured = true.obs;
  RxBool hasSyncPassword = false.obs;

  // Google Drive sign-in state
  RxBool googleSignedIn = false.obs;
  RxString googleUserEmail = ''.obs;
  RxBool testingConnection = false.obs;

  @override
  void onInit() {
    super.onInit();
    // Load current sync settings
    googleDriveEnabled.value = appStore.syncEnabled.value && appStore.syncBackendType.value == 'google_drive';
    googleDrivePathController.text =
        appStore.syncRemotePath.value.isEmpty ? 'ParanoidPasswordManager' : appStore.syncRemotePath.value;
    // Only show user-entered overrides, never expose .env values
    googleClientIdController.text = appStore.googleClientId.value;
    googleClientSecretController.text = appStore.googleClientSecret.value;

    // Sync password status
    hasSyncPassword.value = appStore.getSyncPasswordHash().isNotEmpty;

    // Check if already signed in
    final backend = appStore.syncEngine.backend;
    if (backend is GoogleDriveBackend && backend.isAuthenticated) {
      googleSignedIn.value = true;
    }
  }

  /// Initiates Google Sign-In and configures the sync backend.
  Future<void> googleSignIn() async {
    // Resolve effective credentials: user fields override .env defaults
    final userClientId = googleClientIdController.text.trim();
    final userClientSecret = googleClientSecretController.text.trim();
    final effectiveClientId = userClientId.isNotEmpty ? userClientId : ENV_GOOGLE_CLIENT_ID;
    final effectiveClientSecret = userClientSecret.isNotEmpty ? userClientSecret : ENV_GOOGLE_CLIENT_SECRET;

    // On desktop, validate that credentials are available (from fields or .env)
    if (IS_DESKTOP) {
      if (effectiveClientId.isEmpty || effectiveClientSecret.isEmpty) {
        showSafeSnackbar(
          title: 'Error',
          message: 'Client ID and Client Secret are required on desktop (set in .env or enter below)',
          backgroundColor: Colors.red.withValues(alpha: 0.7),
        );
        return;
      }
    }

    final backend = GoogleDriveBackend();
    await backend.initialize({
      'remotePath': googleDrivePathController.text,
      'clientId': effectiveClientId,
      'clientSecret': effectiveClientSecret,
    });

    if (!backend.isAuthenticated) {
      zprint('=== ConfigScreen googleSignIn: backend not authenticated, calling signIn()...');
      final success = await backend.signIn();
      if (!success) {
        final errorDetail = backend.lastSignInError ?? 'Unknown error';
        zprint('=== ConfigScreen googleSignIn: signIn failed — $errorDetail');
        showSafeSnackbar(
          title: 'Error',
          message: 'Google Sign-In failed: $errorDetail',
          backgroundColor: Colors.red.withValues(alpha: 0.7),
        );
        return;
      }
      zprint('=== ConfigScreen googleSignIn: signIn succeeded');
    }

    appStore.syncEngine.setBackend(backend);
    googleSignedIn.value = true;

    // Only persist user-entered overrides (not .env values)
    await appStore.setSyncConfig(
      enabled: true,
      backend: 'google_drive',
      remotePath: googleDrivePathController.text,
      clientId: userClientId,
      clientSecret: userClientSecret,
    );

    showSafeSnackbar(
      title: 'Success',
      message: 'Connected to Google Drive',
      backgroundColor: Colors.green.withValues(alpha: 0.7),
    );
  }

  /// Signs out from Google Drive and disables sync.
  Future<void> googleSignOut() async {
    final backend = appStore.syncEngine.backend;
    if (backend != null) {
      await backend.disconnect();
    }
    googleSignedIn.value = false;

    await appStore.setSyncConfig(
      enabled: false,
      backend: '',
      remotePath: googleDrivePathController.text,
    );

    showSafeSnackbar(
      title: 'Info',
      message: 'Disconnected from Google Drive',
      backgroundColor: Colors.blue.withValues(alpha: 0.7),
    );
  }

  /// Tests the Google Drive connection.
  Future<void> testGoogleDriveConnection() async {
    testingConnection.value = true;
    try {
      final backend = appStore.syncEngine.backend;
      if (backend == null) {
        showSafeSnackbar(
          title: 'Error',
          message: 'No backend configured',
          backgroundColor: Colors.red.withValues(alpha: 0.7),
        );
        return;
      }

      final ok = await backend.testConnection();
      showSafeSnackbar(
        title: ok ? 'Success' : 'Error',
        message: ok ? 'Connection successful!' : 'Connection failed',
        backgroundColor: (ok ? Colors.green : Colors.red).withValues(alpha: 0.7),
      );
    } finally {
      testingConnection.value = false;
    }
  }

  /// Triggers a manual sync via the scheduler.
  void syncNow() {
    appStore.syncScheduler.forceSyncNow();
  }

  /// Saves the sync remote path setting.
  Future<void> saveGoogleDrivePath() async {
    if (googleDriveEnabled.value) {
      await appStore.setSyncConfig(
        enabled: true,
        backend: 'google_drive',
        remotePath: googleDrivePathController.text,
      );
    }
  }

  /// Handles toggling Google Drive sync on/off.
  Future<void> toggleGoogleDrive(bool value) async {
    googleDriveEnabled.value = value;
    if (!value) {
      await googleSignOut();
    }
  }

  /// Saves the sync password after hashing it with SHA-256 (64 chars).
  Future<void> saveSyncPassword() async {
    final raw = syncPasswordController.text.trim();
    if (raw.isEmpty) {
      showSafeSnackbar(
        title: 'Error',
        message: 'Sync password cannot be empty',
        backgroundColor: Colors.red.withValues(alpha: 0.7),
      );
      return;
    }

    final hashed = await hashSyncPassword(raw);
    await appStore.setSyncPassword(hashed);
    hasSyncPassword.value = true;
    syncPasswordController.clear();

    showSafeSnackbar(
      title: 'Success',
      message: 'Sync password saved',
      backgroundColor: Colors.green.withValues(alpha: 0.7),
    );
  }

  /// Clears the sync password from secure storage.
  Future<void> clearSyncPassword() async {
    await appStore.setSyncPassword('');
    hasSyncPassword.value = false;
    syncPasswordController.clear();

    showSafeSnackbar(
      title: 'Info',
      message: 'Sync password removed',
      backgroundColor: Colors.blue.withValues(alpha: 0.7),
    );
  }

  /// Saves the new master password after validating both fields match.
  void savePassword() async {
    if (passwordController1.text.isEmpty || passwordController2.text.isEmpty) {
      return;
    }

    if (passwordController1.text == passwordController2.text) {
      final vault = appStore.getVault();

      appStore.setMasterPassword(passwordController1.text);
      await vault.saveMeta();
      await vault.entriesSave(true);
      showSafeSnackbar(
        title: 'Success',
        message: 'Password saved successfully',
        backgroundColor: Colors.green.withValues(alpha: 0.7),
      );
    } else {
      showSafeSnackbar(
        title: 'Error',
        message: 'Passwords do not match',
        backgroundColor: Colors.red.withValues(alpha: 0.7),
      );
    }
  }
}

/// Main configuration screen with tabbed layout: Security, Sync, Misc.
class ConfigurationScreen extends StatelessWidget {
  ConfigurationScreen({super.key});
  RxBool saveJSON = appStore.saveJSON;

  /// Builds a styled card container for grouping related settings.
  Widget _configCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
    Color? iconColor,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8.0),
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: AppColors.FIELD_ROW_BG,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.FIELD_ROW_BORDER, width: 0.5),
        boxShadow: [
          BoxShadow(
            color: (iconColor ?? Colors.blue).withAlpha(10),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (iconColor ?? Colors.blue).withAlpha(40),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 24,
                  color: iconColor ?? Colors.blue,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: const TextStyle(fontSize: 20.0, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 16.0),
          ...children,
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Styled text field helper
  // ---------------------------------------------------------------------------

  /// Builds a themed TextField matching the dark-blue design system.
  InputDecoration _styledInputDecoration({
    required String labelText,
    String? hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
    required ColorScheme colorScheme,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      hintStyle: TextStyle(color: Colors.grey[600]),
      prefixIcon: Icon(prefixIcon, color: colorScheme.primary),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.INPUT_FILL,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colorScheme.primary, width: 2),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Security Tab
  // ---------------------------------------------------------------------------

  /// Builds the security settings card with biometric and inactivity timeout.
  Widget _securitySettings(ColorScheme colorScheme) {
    return _configCard(
      title: 'Biometric Authentication',
      icon: MdiIcons.cog,
      iconColor: Colors.teal,
      children: <Widget>[
        const BiometricEnable(silent: false),
        const SizedBox(height: 20.0),
        const Text(
          'Fast Unlock',
          style: TextStyle(fontSize: 16.0, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4.0),
        Text(
          'Opens the vault instantly on launch by caching the derived key in '
          'the device secure enclave (Android Keystore / iOS Keychain). '
          'Disable for maximum paranoia — the master password will be required '
          'on every open.',
          style: TextStyle(fontSize: 13.0, color: Colors.grey[500]),
        ),
        const SizedBox(height: 8.0),
        Row(
          children: [
            Obx(
              () => Switch(
                value: appStore.fastUnlockEnabled.value,
                onChanged: (value) {
                  appStore.setFastUnlockEnabled(value);
                },
              ),
            ),
            const SizedBox(width: 12.0),
            const Text(
              'Enable fast unlock',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        const SizedBox(height: 20.0),
        const Text(
          'Inactivity Timeout',
          style: TextStyle(fontSize: 16.0, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4.0),
        Text(
          'The app will lock after this many minutes of inactivity',
          style: TextStyle(fontSize: 13.0, color: Colors.grey[500]),
        ),
        const SizedBox(height: 12.0),
        Obx(
          () => Container(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            decoration: BoxDecoration(
              color: AppColors.INPUT_FILL,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.primary.withAlpha(20), width: 0.5),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                isExpanded: true,
                dropdownColor: AppColors.FIELD_ROW_BG,
                value: appStore.inactivityTimeout.value,
                items: <int>[0, 5, 10, 15, 30, 60].map<DropdownMenuItem<int>>((int value) {
                  return DropdownMenuItem<int>(
                    value: value,
                    child: Text(value == 0 ? 'Disabled' : '$value min'),
                  );
                }).toList(),
                onChanged: (int? newValue) {
                  appStore.setInactivityTimeout(newValue!);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Builds the master password change card.
  Widget _masterPassword(ConfigurationController controller, ColorScheme colorScheme) {
    return _configCard(
      title: 'New Master Password',
      icon: MdiIcons.key,
      iconColor: Colors.amber,
      children: <Widget>[
        TextField(
          controller: controller.passwordController1,
          obscureText: true,
          decoration: _styledInputDecoration(
            labelText: 'Enter password',
            prefixIcon: Icons.lock_outline,
            colorScheme: colorScheme,
          ),
        ),
        const SizedBox(height: 16.0),
        TextField(
          controller: controller.passwordController2,
          obscureText: true,
          decoration: _styledInputDecoration(
            labelText: 'Confirm password',
            prefixIcon: Icons.lock_outline,
            colorScheme: colorScheme,
          ),
        ),
        const SizedBox(height: 24.0),
        Center(
          child: ElevatedButton.icon(
            onPressed: () {
              controller.savePassword();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.save),
            label: const Text('Set new Master Password'),
          ),
        ),
        const SizedBox(height: 16.0),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withAlpha(20),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.withAlpha(50)),
          ),
          child: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red, size: 20),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'The password is not stored anywhere, please be careful!',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Builds the Security tab content with settings and master password cards.
  Widget _securityTab(ConfigurationController controller, ColorScheme colorScheme) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
          stops: [0.0, 0.3],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          _securitySettings(colorScheme),
          _masterPassword(controller, colorScheme),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Sync Tab
  // ---------------------------------------------------------------------------

  /// Builds the Sync Password card shown at the top of the Sync tab.
  Widget _syncPasswordCard(ConfigurationController controller, ColorScheme colorScheme) {
    return _configCard(
      title: 'Sync Password',
      icon: MdiIcons.shieldKey,
      iconColor: Colors.deepPurple,
      children: <Widget>[
        Text(
          'Set a password to encrypt / decrypt your sync backups. '
          'This password is hashed (SHA-256) and used as the encryption key for '
          'Google Drive and FTP backups.',
          style: TextStyle(fontSize: 13.0, color: Colors.grey[500]),
        ),
        const SizedBox(height: 16.0),
        // Status indicator
        Obx(() => Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: controller.hasSyncPassword.value ? Colors.green.withAlpha(20) : Colors.orange.withAlpha(20),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: controller.hasSyncPassword.value ? Colors.green.withAlpha(50) : Colors.orange.withAlpha(50),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    controller.hasSyncPassword.value ? Icons.check_circle : Icons.warning_amber_rounded,
                    color: controller.hasSyncPassword.value ? Colors.green : Colors.orange,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      controller.hasSyncPassword.value
                          ? 'Sync password is set'
                          : 'No sync password — backups will use the master password',
                      style: TextStyle(
                        color: controller.hasSyncPassword.value ? Colors.green : Colors.orange,
                      ),
                    ),
                  ),
                ],
              ),
            )),
        const SizedBox(height: 16.0),
        // Password field
        Obx(() => TextField(
              controller: controller.syncPasswordController,
              obscureText: controller.syncPasswordObscured.value,
              decoration: _styledInputDecoration(
                labelText: 'Enter sync password',
                prefixIcon: Icons.lock_outline,
                colorScheme: colorScheme,
                suffixIcon: IconButton(
                  icon: Icon(
                    controller.syncPasswordObscured.value ? Icons.visibility_off : Icons.visibility,
                    color: colorScheme.primary.withAlpha(150),
                  ),
                  onPressed: () {
                    controller.syncPasswordObscured.value = !controller.syncPasswordObscured.value;
                  },
                ),
              ),
            )),
        const SizedBox(height: 16.0),
        // Action buttons
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ElevatedButton.icon(
              onPressed: () => controller.saveSyncPassword(),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.save),
              label: const Text('Save'),
            ),
            const SizedBox(width: 16),
            Obx(() => controller.hasSyncPassword.value
                ? OutlinedButton.icon(
                    onPressed: () => controller.clearSyncPassword(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.red),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove'),
                  )
                : const SizedBox.shrink()),
          ],
        ),
      ],
    );
  }

  /// Builds the Google Drive sync settings card with real sign-in and config.
  Widget _googleDriveSync(ConfigurationController controller, ColorScheme colorScheme) {
    return _configCard(
      title: 'Google Drive',
      icon: MdiIcons.googleDrive,
      iconColor: Colors.blue,
      children: <Widget>[
        Row(
          children: [
            Obx(
              () => Switch(
                value: controller.googleDriveEnabled.value,
                onChanged: (value) => controller.toggleGoogleDrive(value),
              ),
            ),
            const SizedBox(width: 12.0),
            const Text(
              "Enable Google Drive Sync",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        const SizedBox(height: 12.0),
        Obx(
          () => AnimatedOpacity(
            opacity: controller.googleDriveEnabled.value ? 1.0 : 0.4,
            duration: const Duration(milliseconds: 200),
            child: AbsorbPointer(
              absorbing: !controller.googleDriveEnabled.value,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Sign-in status
                  Obx(() => Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: controller.googleSignedIn.value
                              ? Colors.green.withAlpha(20)
                              : Colors.orange.withAlpha(20),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: controller.googleSignedIn.value
                                ? Colors.green.withAlpha(50)
                                : Colors.orange.withAlpha(50),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              controller.googleSignedIn.value ? Icons.check_circle : Icons.warning_amber_rounded,
                              color: controller.googleSignedIn.value ? Colors.green : Colors.orange,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                controller.googleSignedIn.value ? 'Connected to Google Drive' : 'Not signed in',
                                style: TextStyle(
                                  color: controller.googleSignedIn.value ? Colors.green : Colors.orange,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )),
                  const SizedBox(height: 16.0),
                  // OAuth Client ID / Secret — only on desktop
                  if (IS_DESKTOP) ...[
                    TextField(
                      controller: controller.googleClientIdController,
                      decoration: _styledInputDecoration(
                        labelText: 'OAuth Client ID (optional override)',
                        hintText: 'Leave empty to use built-in credentials',
                        prefixIcon: Icons.key_outlined,
                        colorScheme: colorScheme,
                      ),
                    ),
                    const SizedBox(height: 12.0),
                    TextField(
                      controller: controller.googleClientSecretController,
                      obscureText: true,
                      decoration: _styledInputDecoration(
                        labelText: 'OAuth Client Secret (optional override)',
                        hintText: 'Leave empty to use built-in credentials',
                        prefixIcon: Icons.lock_outline,
                        colorScheme: colorScheme,
                      ),
                    ),
                    const SizedBox(height: 4.0),
                    Text(
                      'Leave empty to use built-in credentials, or enter your own GCP Desktop OAuth client',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                    const SizedBox(height: 12.0),
                  ],
                  // Sign-in / Sign-out button
                  Obx(() => Center(
                        child: controller.googleSignedIn.value
                            ? OutlinedButton.icon(
                                onPressed: () => controller.googleSignOut(),
                                icon: const Icon(Icons.logout),
                                label: const Text('Sign Out'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.red,
                                  side: const BorderSide(color: Colors.red),
                                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              )
                            : ElevatedButton.icon(
                                onPressed: () => controller.googleSignIn(),
                                icon: Icon(MdiIcons.google),
                                label: const Text('Sign in with Google'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                      )),
                  const SizedBox(height: 16.0),
                  // Remote folder path
                  TextField(
                    controller: controller.googleDrivePathController,
                    onChanged: (_) => controller.saveGoogleDrivePath(),
                    decoration: _styledInputDecoration(
                      labelText: 'Remote folder name',
                      hintText: 'ParanoidPasswordManager',
                      prefixIcon: Icons.folder_outlined,
                      colorScheme: colorScheme,
                    ),
                  ),
                  const SizedBox(height: 16.0),
                  // Action buttons row
                  Obx(() => Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // Test Connection button
                          ElevatedButton.icon(
                            onPressed:
                                controller.googleSignedIn.value ? () => controller.testGoogleDriveConnection() : null,
                            icon: controller.testingConnection.value
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.wifi_tethering),
                            label: const Text('Test'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          // Sync Now button
                          ElevatedButton.icon(
                            onPressed: controller.googleSignedIn.value ? () => controller.syncNow() : null,
                            icon: Obx(() => appStore.syncStatus.value == SyncStatus.syncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.sync)),
                            label: const Text('Sync Now'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ],
                      )),
                  // Sync status info
                  const SizedBox(height: 16.0),
                  Obx(() {
                    final manifest = appStore.getVault().syncManifest;
                    if (manifest.version == 0) return const SizedBox.shrink();
                    final lastSync = DateTime.fromMillisecondsSinceEpoch(manifest.lastModified);
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.withAlpha(10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.blue.withAlpha(25), width: 0.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Last sync: ${lastSync.toLocal().toString().substring(0, 19)}',
                            style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                          ),
                          Text(
                            'Version: ${manifest.version}',
                            style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Builds the FTP sync settings card.
  Widget _ftpSync(ConfigurationController controller, ColorScheme colorScheme) {
    return _configCard(
      title: 'FTP Server',
      icon: MdiIcons.server,
      iconColor: Colors.orange,
      children: <Widget>[
        Row(
          children: [
            Obx(
              () => Switch(
                value: controller.ftpEnabled.value,
                onChanged: (value) {
                  controller.ftpEnabled.value = value;
                },
              ),
            ),
            const SizedBox(width: 12.0),
            const Text(
              "Enable FTP Sync",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        const SizedBox(height: 12.0),
        Obx(
          () => AnimatedOpacity(
            opacity: controller.ftpEnabled.value ? 1.0 : 0.4,
            duration: const Duration(milliseconds: 200),
            child: AbsorbPointer(
              absorbing: !controller.ftpEnabled.value,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller.ftpHostController,
                    decoration: _styledInputDecoration(
                      labelText: 'Host',
                      hintText: 'ftp.example.com',
                      prefixIcon: Icons.dns_outlined,
                      colorScheme: colorScheme,
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpPortController,
                    keyboardType: TextInputType.number,
                    decoration: _styledInputDecoration(
                      labelText: 'Port',
                      hintText: '21',
                      prefixIcon: Icons.numbers,
                      colorScheme: colorScheme,
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpUserController,
                    decoration: _styledInputDecoration(
                      labelText: 'Username',
                      prefixIcon: Icons.person_outline,
                      colorScheme: colorScheme,
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpPasswordController,
                    obscureText: true,
                    decoration: _styledInputDecoration(
                      labelText: 'Password',
                      prefixIcon: Icons.lock_outline,
                      colorScheme: colorScheme,
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpPathController,
                    decoration: _styledInputDecoration(
                      labelText: 'Remote path',
                      hintText: '/',
                      prefixIcon: Icons.folder_outlined,
                      colorScheme: colorScheme,
                    ),
                  ),
                  const SizedBox(height: 16.0),
                  Center(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        showSafeSnackbar(
                          title: 'Info',
                          message: 'FTP sync not yet implemented',
                          backgroundColor: Colors.orange.withValues(alpha: 0.7),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.sync),
                      label: const Text('Sync Now'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Builds the Sync tab content with Sync Password, Google Drive and FTP cards.
  Widget _syncTab(ConfigurationController controller, ColorScheme colorScheme) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
          stops: [0.0, 0.3],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          _syncPasswordCard(controller, colorScheme),
          Divider(height: 32, thickness: 0.5, color: Colors.grey[800]),
          _googleDriveSync(controller, colorScheme),
          _ftpSync(controller, colorScheme),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Misc Tab
  // ---------------------------------------------------------------------------

  /// Builds the Misc settings card (JSON export toggle + screenshot policy).
  Widget _miscSettings() {
    return _configCard(
      title: 'Misc Settings',
      icon: MdiIcons.dotsHorizontalCircleOutline,
      iconColor: Colors.deepPurple,
      children: <Widget>[
        Row(
          children: [
            Obx(
              () => Switch(
                value: saveJSON.value,
                onChanged: (value) {
                  saveJSON.value = value;
                  appStore.setSaveJSON(value);
                },
              ),
            ),
            const SizedBox(width: 12.0),
            const Text(
              "Save vault as JSON",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        const SizedBox(height: 8.0),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withAlpha(20),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.withAlpha(50)),
          ),
          child: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red, size: 20),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'This is a security risk, please be careful!',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20.0),
        Row(
          children: [
            Obx(
              () => Switch(
                value: appStore.allowScreenshots.value,
                onChanged: (value) {
                  appStore.setAllowScreenshots(value);
                },
              ),
            ),
            const SizedBox(width: 12.0),
            const Flexible(
              child: Text(
                "Allow screenshots",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4.0),
        Text(
          'When disabled, vault content cannot be captured in screenshots or shown in the task switcher.',
          style: TextStyle(fontSize: 13.0, color: Colors.grey[500]),
        ),
        const SizedBox(height: 8.0),
        Obx(
          () => appStore.allowScreenshots.value
              ? Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.withAlpha(50)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Colors.red, size: 20),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Screenshots are allowed — your vault may be exposed!',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// Builds the Misc tab content.
  Widget _miscTab() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
          stops: [0.0, 0.3],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          _miscSettings(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GetBuilder<ConfigurationController>(
      init: ConfigurationController(),
      builder: (controller) => DefaultTabController(
        length: 3,
        child: Scaffold(
          backgroundColor: AppColors.DEEP_DARK,
          appBar: AppBar(
            backgroundColor: AppColors.NAVY_DARK,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            title: const Text('Configuration'),
            centerTitle: true,
            bottom: TabBar(
              indicatorColor: colorScheme.primary,
              labelColor: colorScheme.primary,
              unselectedLabelColor: Colors.grey[500],
              dividerColor: Colors.transparent,
              tabs: const [
                Tab(icon: Icon(Icons.security), text: 'Security'),
                Tab(icon: Icon(Icons.sync), text: 'Sync'),
                Tab(icon: Icon(Icons.tune), text: 'Misc'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _securityTab(controller, colorScheme),
              _syncTab(controller, colorScheme),
              _miscTab(),
            ],
          ),
        ),
      ),
    );
  }
}
