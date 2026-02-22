import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/screens/master_password_screen.dart';

import '../config/store.dart';
import '../models/vault.dart';
import 'home.dart';

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FutureBuilder<String>(
          future: fetchData(), // Replace fetchData() with your own asynchronous function
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const CircularProgressIndicator(); // Replace with your own loading indicator widget
            } else if (snapshot.hasError) {
              return Text('Error: ${snapshot.error}');
            } else {
              if (snapshot.data == 'OK') {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  Get.offAll(() => const HomeScreen());
                });
              }
              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'Master password is incorrect',
                    style: TextStyle(fontSize: 24),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () {
                      Get.offAll(() => const MasterPasswordScreen());
                    },
                    child: const Text('Retry'),
                  ),
                ],
              );
            }
          },
        ),
      ),
    );
  }

  Future<String> fetchData() async {
    // check the master password
    Vault vault = appStore.getVault();
    final res = await vault.checkMasterPassword();

    if (res == true) {
      vault.loadVault();

      // Trigger background sync check if sync is enabled
      if (appStore.syncEnabled.value) {
        // Non-blocking: fire and forget
        appStore.syncEngine.checkForUpdates();
      }

      return 'OK';
    }
    return 'KO';
  }
}
