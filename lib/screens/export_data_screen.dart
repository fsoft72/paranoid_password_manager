// ignore_for_file: no_leading_underscores_for_local_identifiers
import 'package:flutter/material.dart';
import 'package:get/get.dart';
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
    return GetBuilder<ExportDataController>(
      init: ExportDataController(),
      builder: (controller) => Scaffold(
        appBar: AppBar(
          title: const Text('Export Data'),
        ),
        body: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'You can export data in both encrypted and plain format. If you provide a password, the data will be encrypted, if you leave the password empty, archive will be in plain text.',
                style: TextStyle(fontSize: 16.0),
              ),
              const SizedBox(height: 24.0),
              TextField(
                controller: controller.passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  border: OutlineInputBorder(),
                  hintText: 'Leave empty for plain export',
                ),
              ),
              const SizedBox(height: 24.0),
              Obx(
                () => ElevatedButton(
                  onPressed: () => controller.exportData(),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16.0),
                  ),
                  child: Text(
                    controller.buttonText.value,
                    style: const TextStyle(fontSize: 16.0),
                  ),
                ),
              ),
              const SizedBox(height: 16.0),
              const Text(
                'Note: Encrypted backups require the password to restore.',
                style: TextStyle(color: Colors.red, fontSize: 14.0),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
