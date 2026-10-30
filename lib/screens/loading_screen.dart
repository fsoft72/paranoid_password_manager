import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import 'package:paranoid_password_manager/screens/master_password_screen.dart';

import '../config/store.dart';
import '../models/data_migration.dart';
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
              return _KeyDerivationProgress(colorScheme: colorScheme);
            } else if (snapshot.hasError) {
              if (snapshot.error is DataFormatTooNewException) return Text('${snapshot.error}');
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
      // Persist the (now-validated) derived key under Keystore/Keychain so the
      // next launch can open the vault silently without re-running PBKDF2.
      // No-op when fast unlock is disabled or the blob is already up to date.
      await appStore.persistFastUnlock();

      // ISSUE-09: Discard the master password from memory immediately after key
      // derivation. All subsequent crypto operations use derivedKeyBytes only.
      appStore.clearPassword();
      // ISSUE-15: reset rate-limiting counter on success.
      appStore.recordSuccessfulLogin();

      try {
        await vault.loadVault();
      } on DataFormatTooNewException {
        // Never run with an empty in-memory vault over newer data: wipe the
        // key so nothing can be saved, and show the refusal message.
        appStore.derivedKeyBytes?.fillRange(0, appStore.derivedKeyBytes!.length, 0);
        appStore.derivedKeyBytes = null;
        rethrow;
      }

      // Start the background sync scheduler (triggers an immediate check + sync)
      appStore.syncScheduler.start();

      return 'OK';
    }
    // ISSUE-15: record the failed attempt for progressive lockout.
    appStore.recordFailedAttempt();
    return 'KO';
  }
}

/// Progress widget shown while PBKDF2 key derivation runs.
///
/// Reads [appStore.kdfProgress] reactively so the bar fills in real time.
class _KeyDerivationProgress extends StatelessWidget {
  const _KeyDerivationProgress({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_outline,
            size: 56,
            color: colorScheme.primary.withAlpha(180),
          ),
          const SizedBox(height: 28),
          const Text(
            'Unlocking vault',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: Colors.white70,
            ),
          ),
          const SizedBox(height: 20),
          Obx(() {
            final progress = appStore.kdfProgress.value;
            final pct = (progress * 100).toInt();
            // The key is ready: the vault is being decrypted, which has no percentage.
            final decrypting = progress >= 1;
            return Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progress > 0 && !decrypting ? progress : null,
                    minHeight: 8,
                    backgroundColor: colorScheme.primary.withAlpha(30),
                    valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  decrypting ? 'Opening vault\u2026' : (progress > 0 ? '$pct%' : 'Preparing\u2026'),
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.white.withAlpha(120),
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }
}
