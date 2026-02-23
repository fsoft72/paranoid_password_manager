// ignore_for_file: no_leading_underscores_for_local_identifiers, must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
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

        // Show a dialog with selectable text for DEVELOPER_ERROR diagnostics
        if (errorDetail.contains('DEVELOPER_ERROR') || errorDetail.contains('SHA-1')) {
          _showSignInErrorDialog(errorDetail);
        } else {
          showSafeSnackbar(
            title: 'Error',
            message: 'Google Sign-In failed: $errorDetail',
            backgroundColor: Colors.red.withValues(alpha: 0.7),
          );
        }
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

  /// Triggers a manual sync.
  Future<void> syncNow() async {
    await appStore.syncEngine.performSync();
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

    final hashed = hashSyncPassword(raw);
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

  /// Shows a detailed error dialog for Google Sign-In DEVELOPER_ERROR.
  ///
  /// Displays the SHA-1 fingerprint and package name so the user can
  /// verify the Google Cloud Console OAuth configuration.
  void _showSignInErrorDialog(String errorDetail) {
    Get.dialog(
      AlertDialog(
        title: const Text('Google Sign-In Error'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Error code 10 (DEVELOPER_ERROR) means the SHA-1 fingerprint '
                'of this APK does not match any OAuth Android client registered '
                'in Google Cloud Console.',
                style: TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 16),
              SelectableText(
                errorDetail,
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 16),
              const Text(
                'Steps to fix:\n'
                '1. Copy the SHA-1 above\n'
                '2. Go to Google Cloud Console → APIs & Credentials\n'
                '3. Create or edit an Android OAuth client\n'
                '4. Set package name: it.os3.paranoid\n'
                '5. Paste the SHA-1 fingerprint\n'
                '6. If using Play App Signing, use the SHA-1 from Play Console '
                '(Setup → App signing), not your upload keystore',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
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
    return Card(
      elevation: 4,
      margin: const EdgeInsets.symmetric(vertical: 8.0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (iconColor ?? Colors.blue).withValues(alpha: 0.2),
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
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Security Tab
  // ---------------------------------------------------------------------------

  /// Builds the security settings card with biometric and inactivity timeout.
  Widget _securitySettings() {
    return _configCard(
      title: 'Biometric Authentication',
      icon: MdiIcons.cog,
      iconColor: Colors.teal,
      children: <Widget>[
        const BiometricEnable(silent: false),
        const SizedBox(height: 20.0),
        const Text(
          'Inactivity Timeout',
          style: TextStyle(fontSize: 16.0, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4.0),
        const Text(
          'The app will lock after this many minutes of inactivity',
          style: TextStyle(fontSize: 13.0, color: Colors.grey),
        ),
        const SizedBox(height: 12.0),
        Obx(
          () => Container(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            decoration: BoxDecoration(
              color: Colors.black12,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                isExpanded: true,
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
  Widget _masterPassword(ConfigurationController controller) {
    return _configCard(
      title: 'New Master Password',
      icon: MdiIcons.key,
      iconColor: Colors.amber,
      children: <Widget>[
        TextField(
          controller: controller.passwordController1,
          obscureText: true,
          decoration: InputDecoration(
            labelText: 'Enter password',
            prefixIcon: const Icon(Icons.lock_outline),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        const SizedBox(height: 16.0),
        TextField(
          controller: controller.passwordController2,
          obscureText: true,
          decoration: InputDecoration(
            labelText: 'Confirm password',
            prefixIcon: const Icon(Icons.lock_outline),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
            ),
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
            ),
            icon: const Icon(Icons.save),
            label: const Text('Set new Master Password'),
          ),
        ),
        const SizedBox(height: 16.0),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
          ),
          child: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red),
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
  Widget _securityTab(ConfigurationController controller) {
    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        _securitySettings(),
        _masterPassword(controller),
        const SizedBox(height: 24),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Sync Tab
  // ---------------------------------------------------------------------------

  /// Builds the Sync Password card shown at the top of the Sync tab.
  Widget _syncPasswordCard(ConfigurationController controller) {
    return _configCard(
      title: 'Sync Password',
      icon: MdiIcons.shieldKey,
      iconColor: Colors.deepPurple,
      children: <Widget>[
        const Text(
          'Set a password to encrypt / decrypt your sync backups. '
          'This password is hashed (SHA-256) and used as the encryption key for '
          'Google Drive and FTP backups.',
          style: TextStyle(fontSize: 13.0, color: Colors.grey),
        ),
        const SizedBox(height: 16.0),
        // Status indicator
        Obx(() => Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: controller.hasSyncPassword.value
                    ? Colors.green.withValues(alpha: 0.1)
                    : Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: controller.hasSyncPassword.value
                      ? Colors.green.withValues(alpha: 0.3)
                      : Colors.orange.withValues(alpha: 0.3),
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
              decoration: InputDecoration(
                labelText: 'Enter sync password',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    controller.syncPasswordObscured.value ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () {
                    controller.syncPasswordObscured.value = !controller.syncPasswordObscured.value;
                  },
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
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
  Widget _googleDriveSync(ConfigurationController controller) {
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
                              ? Colors.green.withValues(alpha: 0.1)
                              : Colors.orange.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: controller.googleSignedIn.value
                                ? Colors.green.withValues(alpha: 0.3)
                                : Colors.orange.withValues(alpha: 0.3),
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
                      decoration: InputDecoration(
                        labelText: 'OAuth Client ID (optional override)',
                        hintText: 'Leave empty to use built-in credentials',
                        prefixIcon: const Icon(Icons.key_outlined),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12.0),
                    TextField(
                      controller: controller.googleClientSecretController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'OAuth Client Secret (optional override)',
                        hintText: 'Leave empty to use built-in credentials',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4.0),
                    const Text(
                      'Leave empty to use built-in credentials, or enter your own GCP Desktop OAuth client',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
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
                                ),
                              ),
                      )),
                  const SizedBox(height: 16.0),
                  // Remote folder path
                  TextField(
                    controller: controller.googleDrivePathController,
                    onChanged: (_) => controller.saveGoogleDrivePath(),
                    decoration: InputDecoration(
                      labelText: 'Remote folder name',
                      hintText: 'ParanoidPasswordManager',
                      prefixIcon: const Icon(Icons.folder_outlined),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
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
                            ),
                          ),
                          // Sync Now button
                          ElevatedButton.icon(
                            onPressed: controller.googleSignedIn.value ? () => controller.syncNow() : null,
                            icon: Obx(() => appStore.syncInProgress.value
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
                        color: Colors.blue.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Last sync: ${lastSync.toLocal().toString().substring(0, 19)}',
                            style: const TextStyle(fontSize: 13, color: Colors.grey),
                          ),
                          Text(
                            'Version: ${manifest.version}',
                            style: const TextStyle(fontSize: 13, color: Colors.grey),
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
  Widget _ftpSync(ConfigurationController controller) {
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
                    decoration: InputDecoration(
                      labelText: 'Host',
                      hintText: 'ftp.example.com',
                      prefixIcon: const Icon(Icons.dns_outlined),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpPortController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Port',
                      hintText: '21',
                      prefixIcon: const Icon(Icons.numbers),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpUserController,
                    decoration: InputDecoration(
                      labelText: 'Username',
                      prefixIcon: const Icon(Icons.person_outline),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpPasswordController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  TextField(
                    controller: controller.ftpPathController,
                    decoration: InputDecoration(
                      labelText: 'Remote path',
                      hintText: '/',
                      prefixIcon: const Icon(Icons.folder_outlined),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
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
  Widget _syncTab(ConfigurationController controller) {
    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        _syncPasswordCard(controller),
        const Divider(height: 32, thickness: 1),
        _googleDriveSync(controller),
        _ftpSync(controller),
        const SizedBox(height: 24),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Misc Tab
  // ---------------------------------------------------------------------------

  /// Builds the Misc settings card (JSON export toggle).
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
            color: Colors.red.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
          ),
          child: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red),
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
      ],
    );
  }

  /// Builds the Misc tab content.
  Widget _miscTab() {
    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        _miscSettings(),
        const SizedBox(height: 24),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ConfigurationController>(
      init: ConfigurationController(),
      builder: (controller) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Configuration'),
            centerTitle: true,
            elevation: 0,
            bottom: const TabBar(
              tabs: [
                Tab(icon: Icon(Icons.security), text: 'Security'),
                Tab(icon: Icon(Icons.sync), text: 'Sync'),
                Tab(icon: Icon(Icons.tune), text: 'Misc'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _securityTab(controller),
              _syncTab(controller),
              _miscTab(),
            ],
          ),
        ),
      ),
    );
  }
}
