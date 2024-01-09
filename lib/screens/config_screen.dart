import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/store.dart';

import 'home.dart';

class ConfigurationController extends GetxController {
  final TextEditingController passwordController1 = TextEditingController();
  final TextEditingController passwordController2 = TextEditingController();

  void savePassword() {
    if (passwordController1.text.isEmpty || passwordController2.text.isEmpty) {
      return;
    }

    if (passwordController1.text == passwordController2.text) {
      appStore.setPassword(passwordController1.text);
      // Save the password here
      Get.snackbar('Success', 'Password saved successfully');

      Get.off(() => const HomeScreen());
    } else {
      Get.snackbar('Error', 'Passwords do not match');
    }
  }
}

class ConfigurationScreen extends StatelessWidget {
  const ConfigurationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ConfigurationController>(
      init: ConfigurationController(),
      builder: (controller) => Scaffold(
        appBar: AppBar(
          title: const Text('Configuration'),
          actions: [
            IconButton(
              icon: const Icon(Icons.check),
              onPressed: controller.savePassword,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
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
            const SizedBox(height: 10.0),
            const Text(
              'The password is not stored anywhere, please be careful!',
              style: TextStyle(color: Colors.red),
            ),
          ],
        ),
      ),
    );
  }
}
