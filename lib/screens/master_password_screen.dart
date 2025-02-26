// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/version.dart';
import 'package:paranoid_password_manager/screens/loading_screen.dart';
import '../config/store.dart';

class MasterPasswordScreen extends StatelessWidget {
  const MasterPasswordScreen({super.key});

  Widget _biometricButton() {
    if (appStore.supportsBiometric.value == false ||
        appStore.enableBiometric.value == false ||
        appStore.isMasterPasswordSaved() == false) {
      return const SizedBox();
    }

    return Column(children: [
      const SizedBox(height: 30),
      Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6750A4).withOpacity(0.3),
              blurRadius: 12,
              spreadRadius: 2,
            ),
          ],
        ),
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            shape: const CircleBorder(),
            padding: const EdgeInsets.all(20),
            backgroundColor: const Color(0xFF6750A4),
          ),
          child: const Icon(Icons.fingerprint, size: 40.0, color: Colors.white),
          onPressed: () async {
            appStore.auth
                .authenticate(
              localizedReason: 'Please authenticate to unlock your vault',
            )
                .then((value) {
              if (value) {
                appStore.getMasterPassword();
                Get.off(() => const LoadingScreen());
              }
            });
          },
        ),
      ),
      const SizedBox(height: 16),
      const Text(
        'Use Biometric Login',
        style: TextStyle(
          color: Colors.grey,
          fontSize: 14,
        ),
      ),
    ]);
  }

  void login(String pwd) {
    appStore.setPassword(pwd);
    Get.off(() => const LoadingScreen());
  }

  @override
  Widget build(BuildContext context) {
    RxString password = "".obs;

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
                    Icons.security,
                    size: 80,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Paranoid Password Manager',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onBackground,
                    ),
                  ),
                  const SizedBox(height: 48),
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Enter master password',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    obscureText: true,
                    onChanged: (value) => password.value = value,
                    onSubmitted: login,
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    ),
                    onPressed: () => login(password.value),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                      child: Text(
                        'Unlock Vault',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                  _biometricButton(),
                  const SizedBox(height: 24),
                  Text(
                    'v$APP_VERSION',
                    style: const TextStyle(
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
