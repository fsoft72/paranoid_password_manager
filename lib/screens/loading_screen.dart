import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import 'package:paranoid_password_manager/screens/master_password_screen.dart';

import '../config/store.dart';
import '../models/vault.dart';
import 'home.dart';

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      body: Center(
        child: FutureBuilder<String>(
          future: fetchData(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return CircularProgressIndicator(color: colorScheme.primary);
            } else if (snapshot.hasError) {
              return Text('Error: ${snapshot.error}');
            } else {
              if (snapshot.data == 'OK') {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  Get.offAll(() => const HomeScreen());
                });
                return CircularProgressIndicator(color: colorScheme.primary);
              }
              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_outlined, size: 48, color: colorScheme.primary.withAlpha(120)),
                  const SizedBox(height: 16),
                  const Text(
                    'Master password is incorrect',
                    style: TextStyle(fontSize: 24),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () {
                      Get.offAll(() => const MasterPasswordScreen());
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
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
    Vault vault = appStore.getVault();
    final res = await vault.checkMasterPassword();

    if (res == true) {
      vault.loadVault();

      if (appStore.syncEnabled.value) {
        appStore.syncEngine.checkForUpdates();
      }

      return 'OK';
    }
    return 'KO';
  }
}
