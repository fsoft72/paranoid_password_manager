import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/components/biometric_enable.dart';
import '../config/store.dart';
import '../config/version.dart';
import '../utils/snackbar_helper.dart';
import 'home.dart';

class CreateMasterPassword extends StatelessWidget {
  const CreateMasterPassword({super.key});

  @override
  Widget build(BuildContext context) {
    RxString password1 = "".obs;
    RxString password2 = "".obs;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 60),
                  Icon(
                    Icons.enhanced_encryption,
                    size: 80,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Create Master Password',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 48),
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Enter new master password',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    obscureText: true,
                    onChanged: (value) {
                      password1.value = value;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Confirm master password',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    obscureText: true,
                    onChanged: (value) {
                      password2.value = value;
                    },
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'The password is not stored anywhere, please be careful!',
                            style: TextStyle(
                              color: Colors.red,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const BiometricEnable(silent: true),
                  const SizedBox(height: 32),
                  ElevatedButton(
                    onPressed: () {
                      if (password1.value != password2.value) {
                        showSafeSnackbar(
                          title: 'Error',
                          message: 'Passwords do not match',
                          backgroundColor: Theme.of(context).colorScheme.error,
                          textColor: Theme.of(context).colorScheme.onError,
                        );
                        return;
                      }

                      appStore.setMasterPassword(password1.value);
                      appStore.getVault().saveMeta();
                      Get.off(() => const HomeScreen());
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                      child: Text(
                        'Create Vault',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'v$APP_VERSION',
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
