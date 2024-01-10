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
  ConfigurationScreen({super.key});
  RxBool saveJSON = false.obs;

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
            Container(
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
                  const SizedBox(height: 10.0),
                  const Text(
                    'The password is not stored anywhere, please be careful!',
                    style: TextStyle(color: Colors.red),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10.0),
            Container(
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
                          },
                        ),
                      ),
                      const SizedBox(width: 5.0),
                      const Text("Save JSON to device"),
                    ],
                  ),
                  const SizedBox(height: 10.0),
                  const Text(
                    'This is a security risk, please be careful!',
                    style: TextStyle(color: Colors.red),
                  ),
                ],
              ),
            )
          ],
        ),
      ),
    );
  }
}
