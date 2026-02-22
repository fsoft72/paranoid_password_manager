// ignore_for_file: no_leading_underscores_for_local_identifiers, must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';

import '../components/biometric_enable.dart';
import '../config/env.dart';
import '../sync/google_drive_backend.dart';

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

  RxBool googleDriveEnabled = false.obs;
  RxBool ftpEnabled = false.obs;

  // Google Drive sign-in state
  RxBool googleSignedIn = false.obs;
  RxString googleUserEmail = ''.obs;
  RxBool testingConnection = false.obs;

  @override
  void onInit() {
    super.onInit();
    // Load current sync settings
    googleDriveEnabled.value = appStore.syncEnabled.value && appStore.syncBackendType.value == 'google_drive';
    googleDrivePathController.text = appStore.syncRemotePath.value.isEmpty
        ? 'ParanoidPasswordManager'
        : appStore.syncRemotePath.value;
    googleClientIdController.text = appStore.googleClientId.value;
    googleClientSecretController.text = appStore.googleClientSecret.value;

    // Check if already signed in
    final backend = appStore.syncEngine.backend;
    if (backend is GoogleDriveBackend && backend.isAuthenticated) {
      googleSignedIn.value = true;
    }
  }

  /// Initiates Google Sign-In and configures the sync backend.
  Future<void> googleSignIn() async {
    // On desktop, validate that Client ID and Secret are provided.
    if (IS_DESKTOP) {
      if (googleClientIdController.text.trim().isEmpty ||
          googleClientSecretController.text.trim().isEmpty) {
        Get.snackbar(
          'Error',
          'Client ID and Client Secret are required on desktop',
          backgroundColor: Colors.red.withOpacity(0.7),
          colorText: Colors.white,
          margin: const EdgeInsets.all(8),
          borderRadius: 8,
        );
        return;
      }
    }

    final backend = GoogleDriveBackend();
    await backend.initialize({
      'remotePath': googleDrivePathController.text,
      'clientId': googleClientIdController.text.trim(),
      'clientSecret': googleClientSecretController.text.trim(),
    });

    if (!backend.isAuthenticated) {
      final success = await backend.signIn();
      if (!success) {
        Get.snackbar(
          'Error',
          'Google Sign-In failed or was cancelled',
          backgroundColor: Colors.red.withOpacity(0.7),
          colorText: Colors.white,
          margin: const EdgeInsets.all(8),
          borderRadius: 8,
        );
        return;
      }
    }

    appStore.syncEngine.setBackend(backend);
    googleSignedIn.value = true;

    await appStore.setSyncConfig(
      enabled: true,
      backend: 'google_drive',
      remotePath: googleDrivePathController.text,
      clientId: googleClientIdController.text.trim(),
      clientSecret: googleClientSecretController.text.trim(),
    );

    Get.snackbar(
      'Success',
      'Connected to Google Drive',
      backgroundColor: Colors.green.withOpacity(0.7),
      colorText: Colors.white,
      margin: const EdgeInsets.all(8),
      borderRadius: 8,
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

    Get.snackbar(
      'Info',
      'Disconnected from Google Drive',
      backgroundColor: Colors.blue.withOpacity(0.7),
      colorText: Colors.white,
      margin: const EdgeInsets.all(8),
      borderRadius: 8,
    );
  }

  /// Tests the Google Drive connection.
  Future<void> testGoogleDriveConnection() async {
    testingConnection.value = true;
    try {
      final backend = appStore.syncEngine.backend;
      if (backend == null) {
        Get.snackbar('Error', 'No backend configured',
            backgroundColor: Colors.red.withOpacity(0.7), colorText: Colors.white, margin: const EdgeInsets.all(8), borderRadius: 8);
        return;
      }

      final ok = await backend.testConnection();
      Get.snackbar(
        ok ? 'Success' : 'Error',
        ok ? 'Connection successful!' : 'Connection failed',
        backgroundColor: (ok ? Colors.green : Colors.red).withOpacity(0.7),
        colorText: Colors.white,
        margin: const EdgeInsets.all(8),
        borderRadius: 8,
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
      Get.snackbar(
        'Success',
        'Password saved successfully',
        backgroundColor: Colors.green.withOpacity(0.7),
        colorText: Colors.white,
        margin: const EdgeInsets.all(8),
        borderRadius: 8,
        duration: const Duration(seconds: 3),
      );
    } else {
      Get.snackbar(
        'Error',
        'Passwords do not match',
        backgroundColor: Colors.red.withOpacity(0.7),
        colorText: Colors.white,
        margin: const EdgeInsets.all(8),
        borderRadius: 8,
        duration: const Duration(seconds: 3),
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
                    color: (iconColor ?? Colors.blue).withOpacity(0.2),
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
        BiometricEnable(silent: false),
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
            color: Colors.red.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.withOpacity(0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Colors.red),
              const SizedBox(width: 8),
              const Flexible(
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
                              ? Colors.green.withOpacity(0.1)
                              : Colors.orange.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: controller.googleSignedIn.value
                                ? Colors.green.withOpacity(0.3)
                                : Colors.orange.withOpacity(0.3),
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
                                controller.googleSignedIn.value
                                    ? 'Connected to Google Drive'
                                    : 'Not signed in',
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
                        labelText: 'OAuth Client ID',
                        hintText: 'xxxx.apps.googleusercontent.com',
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
                        labelText: 'OAuth Client Secret',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4.0),
                    const Text(
                      'Create a "Desktop" OAuth client in Google Cloud Console',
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
                            onPressed: controller.googleSignedIn.value
                                ? () => controller.testGoogleDriveConnection()
                                : null,
                            icon: controller.testingConnection.value
                                ? const SizedBox(
                                    width: 16, height: 16,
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
                            onPressed: controller.googleSignedIn.value
                                ? () => controller.syncNow()
                                : null,
                            icon: Obx(() => appStore.syncInProgress.value
                                ? const SizedBox(
                                    width: 16, height: 16,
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
                        color: Colors.blue.withOpacity(0.05),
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
                        Get.snackbar(
                          'Info',
                          'FTP sync not yet implemented',
                          backgroundColor: Colors.orange.withOpacity(0.7),
                          colorText: Colors.white,
                          margin: const EdgeInsets.all(8),
                          borderRadius: 8,
                          duration: const Duration(seconds: 3),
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

  /// Builds the Sync tab content with Google Drive and FTP cards.
  Widget _syncTab(ConfigurationController controller) {
    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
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
            color: Colors.red.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.withOpacity(0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Colors.red),
              const SizedBox(width: 8),
              const Flexible(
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
