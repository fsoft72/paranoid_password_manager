import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/components/biometric_enable.dart';
import '../components/text_edit.dart';
import '../config/store.dart';
import '../config/version.dart';
import 'home.dart';

class CreateMasterPassword extends StatelessWidget {
  const CreateMasterPassword({super.key});

  @override
  Widget build(BuildContext context) {
    RxString password1 = "".obs;
    RxString password2 = "".obs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Paranoid Password Manager'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(30.0),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Create a master password',
                  style: TextStyle(fontSize: 20),
                ),
                const SizedBox(height: 20),
                TextEdit(
                  value: "",
                  obscureText: true,
                  placeholder: "Your password",
                  onChanged: (value) {
                    password1.value = value;
                  },
                ),
                const SizedBox(height: 40),
                TextEdit(
                  value: "",
                  placeholder: "Confirm password",
                  obscureText: true,
                  onChanged: (value) {
                    password2.value = value;
                  },
                ),
                const SizedBox(height: 30),
                const Text(
                  'The password is not stored anywhere, please be careful!',
                  style: TextStyle(color: Colors.red, fontSize: 12),
                ),
                const SizedBox(height: 30),
                BiometricEnable(silent: true),
                const SizedBox(height: 50),
                ElevatedButton(
                  child: const Text('Submit'),
                  onPressed: () {
                    // check if passwords match
                    if (password1.value != password2.value) {
                      Get.snackbar(
                        "Error",
                        "Passwords do not match",
                        snackPosition: SnackPosition.BOTTOM,
                      );
                      return;
                    }

                    // Handle password submission
                    appStore.setMasterPassword(password1.value);
                    appStore.getVault().saveMeta();
                    Get.off(() => HomeScreen());
                  },
                ),
                const SizedBox(height: 50),
                const Text(
                  APP_VERSION,
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
