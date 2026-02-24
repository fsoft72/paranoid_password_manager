// ignore_for_file: no_leading_underscores_for_local_identifiers
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import 'package:paranoid_password_manager/config/store.dart';

class ExportDataController extends GetxController {
  final TextEditingController passwordController = TextEditingController();
  final RxString buttonText = 'Export Plain'.obs;

  @override
  void onInit() {
    super.onInit();
    passwordController.addListener(_updateButtonText);
  }

  @override
  void onClose() {
    passwordController.removeListener(_updateButtonText);
    passwordController.dispose();
    super.onClose();
  }

  void _updateButtonText() {
    if (passwordController.text.isEmpty) {
      buttonText.value = 'Export Plain';
    } else {
      buttonText.value = 'Export Encrypted';
    }
  }

  void exportData() async {
    final vault = appStore.getVault();
    final String? password = passwordController.text.isEmpty ? null : passwordController.text;

    await vault.backupExport(password);
  }
}

class ExportDataScreen extends StatelessWidget {
  const ExportDataScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GetBuilder<ExportDataController>(
      init: ExportDataController(),
      builder: (controller) => Scaffold(
        backgroundColor: AppColors.DEEP_DARK,
        appBar: AppBar(
          backgroundColor: AppColors.NAVY_DARK,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          title: const Text('Export Data'),
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
              stops: [0.0, 0.3],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'You can export data in both encrypted and plain format. If you provide a password, the data will be encrypted, if you leave the password empty, archive will be in plain text.',
                  style: TextStyle(fontSize: 16.0, color: Colors.grey[400]),
                ),
                const SizedBox(height: 24.0),
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: colorScheme.primary.withAlpha(20),
                        blurRadius: 12,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: TextField(
                    controller: controller.passwordController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      hintText: 'Leave empty for plain export',
                      hintStyle: TextStyle(color: Colors.grey[600]),
                      prefixIcon: Icon(Icons.lock_outline, color: colorScheme.primary),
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
                    ),
                  ),
                ),
                const SizedBox(height: 24.0),
                Obx(
                  () => SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: () => controller.exportData(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 6,
                        shadowColor: colorScheme.primary.withAlpha(100),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: Text(
                        controller.buttonText.value,
                        style: const TextStyle(fontSize: 16.0, fontWeight: FontWeight.w600),
                      ),
                    ),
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
                          'Note: Encrypted backups require the password to restore.',
                          style: TextStyle(color: Colors.red, fontSize: 14.0),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
