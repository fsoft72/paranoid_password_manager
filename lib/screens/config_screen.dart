// ignore_for_file: no_leading_underscores_for_local_identifiers, must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';

import '../components/biometric_enable.dart';

class ConfigurationController extends GetxController {
  final TextEditingController passwordController1 = TextEditingController();
  final TextEditingController passwordController2 = TextEditingController();

  void savePassword() async {
    if (passwordController1.text.isEmpty || passwordController2.text.isEmpty) {
      return;
    }

    if (passwordController1.text == passwordController2.text) {
      final vault = appStore.getVault();

      appStore.setMasterPassword(passwordController1.text);
      await vault.saveMeta();
      await vault.entriesSave(true);
      // Save the password here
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

class ConfigurationScreen extends StatelessWidget {
  ConfigurationScreen({super.key});
  RxBool saveJSON = appStore.saveJSON;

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

  Widget _settings() {
    return _configCard(
      title: 'Settings',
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

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ConfigurationController>(
      init: ConfigurationController(),
      builder: (controller) => Scaffold(
        appBar: AppBar(
          title: const Text('Configuration'),
          centerTitle: true,
          elevation: 0,
        ),
        body: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            _settings(),
            _masterPassword(controller),
            _miscSettings(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
