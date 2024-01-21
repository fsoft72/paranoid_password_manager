// ignore_for_file: no_leading_underscores_for_local_identifiers, must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/store.dart';

import 'home.dart';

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
      Get.snackbar('Success', 'Password saved successfully');
    } else {
      Get.snackbar('Error', 'Passwords do not match');
    }
  }
}

class ConfigurationScreen extends StatelessWidget {
  ConfigurationScreen({super.key});
  RxBool saveJSON = appStore.saveJSON;
  RxBool enableBiometric = appStore.enableBiometric;

  Widget _masterPassword(ConfigurationController controller) {
    Widget _biometrics() {
      if (appStore.supportsBiometric.value == false) {
        return const Text('Biometric authentication is not supported on this device');
      }

      return Row(
        children: [
          Obx(
            () => Switch(
              value: enableBiometric.value,
              onChanged: (value) {
                enableBiometric.value = value;
                appStore.setEnableBiometric(value);
              },
            ),
          ),
          const SizedBox(width: 5.0),
          const Text("Enable biometric authentication"),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(10.0),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey),
        borderRadius: BorderRadius.circular(5.0),
      ),
      child: Column(
        children: <Widget>[
          const Text(
            'New Master Password',
            style: TextStyle(fontSize: 20.0, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10.0),
          TextField(
            controller: controller.passwordController1,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Enter password',
            ),
          ),
          const SizedBox(height: 10.0),
          TextField(
            controller: controller.passwordController2,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Confirm password',
            ),
          ),
          const SizedBox(height: 20.0),
          _biometrics(),
          const SizedBox(height: 10.0),
          ElevatedButton(
            onPressed: () {
              controller.savePassword();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            child: const Text(
              'Set new Master Password',
              style: TextStyle(color: Colors.white),
            ),
          ),
          const SizedBox(height: 20.0),
          const Text(
            'The password is not stored anywhere, please be careful!',
            style: TextStyle(color: Colors.red),
          ),
        ],
      ),
    );
  }

  Widget _miscSettings() {
    return Container(
      padding: const EdgeInsets.all(10.0),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey),
        borderRadius: BorderRadius.circular(5.0),
      ),
      child: Column(
        children: <Widget>[
          const Text(
            'Misc Settings',
            style: TextStyle(fontSize: 20.0, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10.0),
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
              const SizedBox(width: 5.0),
              const Text("Save vault as JSON"),
            ],
          ),
          const SizedBox(height: 10.0),
          const Text(
            'This is a security risk, please be careful!',
            style: TextStyle(color: Colors.red),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ConfigurationController>(
      init: ConfigurationController(),
      builder: (controller) => Scaffold(
        appBar: AppBar(
          title: const Text('Configuration'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            _masterPassword(controller),
            const SizedBox(height: 10.0),
            _miscSettings(),
          ],
        ),
      ),
    );
  }
}
