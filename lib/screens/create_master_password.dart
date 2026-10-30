import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/components/biometric_enable.dart';
import 'package:paranoid_password_manager/components/gradient_background.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import '../config/env.dart';
import '../config/store.dart';
import '../config/version.dart';
import '../utils/snackbar_helper.dart';
import '../utils.dart';
import 'home.dart';

/// Minimum master password length enforced in production builds.
const _MIN_PASSWORD_LENGTH = 5;

/// Returns a strength score 0–4 for [password].
///
/// Criteria (one point each):
/// - length ≥ [_MIN_PASSWORD_LENGTH]
/// - contains uppercase letter
/// - contains lowercase letter
/// - contains digit
/// - contains special character
int _passwordStrength(String password) {
  if (password.isEmpty) return 0;
  int score = 0;
  if (password.length >= _MIN_PASSWORD_LENGTH) score++;
  if (password.contains(RegExp(r'[A-Z]'))) score++;
  if (password.contains(RegExp(r'[a-z]'))) score++;
  if (password.contains(RegExp(r'[0-9]'))) score++;
  if (password.contains(RegExp(r'[^A-Za-z0-9]'))) score++;
  return score;
}

/// Returns the label for a given strength [score].
String _strengthLabel(int score) {
  switch (score) {
    case 0:
    case 1:
      return 'Very weak';
    case 2:
      return 'Weak';
    case 3:
      return 'Fair';
    case 4:
      return 'Strong';
    default:
      return 'Very strong';
  }
}

/// Returns the bar colour for a given strength [score].
Color _strengthColor(int score) {
  switch (score) {
    case 0:
    case 1:
      return Colors.red;
    case 2:
      return Colors.orange;
    case 3:
      return Colors.yellow;
    default:
      return Colors.green;
  }
}

class CreateMasterPassword extends StatelessWidget {
  const CreateMasterPassword({super.key});

  @override
  Widget build(BuildContext context) {
    RxString password1 = "".obs;
    RxString password2 = "".obs;
    // Whether the password fields hide their characters. Toggled by the eye icon.
    RxBool obscurePassword = true.obs;
    // When on, the strength requirement is bypassed and weak passwords are allowed.
    RxBool allowInsecure = false.obs;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      body: GradientBackground(
        stops: const [0.0, 0.4],
        child: SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 60),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withAlpha(20),
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withAlpha(30),
                            blurRadius: 24,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.enhanced_encryption,
                        size: 64,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Create Master Password',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 48),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withAlpha(20),
                            blurRadius: 12,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Obx(
                        () => TextField(
                          decoration: InputDecoration(
                            hintText: 'Enter new master password',
                            hintStyle: TextStyle(color: Colors.grey[600]),
                            prefixIcon: Icon(Icons.lock_outline, color: colorScheme.primary),
                            suffixIcon: IconButton(
                              icon: Icon(
                                obscurePassword.value ? Icons.visibility_off : Icons.visibility,
                                color: colorScheme.primary,
                              ),
                              tooltip: obscurePassword.value ? 'Show password' : 'Hide password',
                              onPressed: () => obscurePassword.toggle(),
                            ),
                            filled: true,
                            fillColor: AppColors.INPUT_FILL,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(color: colorScheme.primary, width: 2),
                            ),
                          ),
                          obscureText: obscurePassword.value,
                          onChanged: (value) {
                            password1.value = value;
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Password strength meter
                    Obx(() {
                      final pwd = password1.value;
                      if (pwd.isEmpty) return const SizedBox.shrink();
                      final score = _passwordStrength(pwd);
                      final color = _strengthColor(score);
                      final label = _strengthLabel(score);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: score / 5,
                              minHeight: 6,
                              backgroundColor: Colors.grey[800],
                              valueColor: AlwaysStoppedAnimation<Color>(color),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(
                                label,
                                style: TextStyle(color: color, fontSize: 12),
                              ),
                              if (!DEBUG_MODE && !allowInsecure.value && score < 4) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '(min $_MIN_PASSWORD_LENGTH chars, upper, lower, digit, symbol)',
                                  style: TextStyle(color: Colors.grey[600], fontSize: 11),
                                ),
                              ],
                              if (!DEBUG_MODE && allowInsecure.value && score < 4)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(
                                    'insecure passwords allowed',
                                    style: TextStyle(color: Colors.orange[400], fontSize: 11),
                                  ),
                                ),
                              if (DEBUG_MODE && score < 4)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(
                                    'debug: weak passwords allowed',
                                    style: TextStyle(color: Colors.orange[400], fontSize: 11),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    }),
                    const SizedBox(height: 16),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withAlpha(20),
                            blurRadius: 12,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Obx(
                        () => TextField(
                          decoration: InputDecoration(
                            hintText: 'Confirm master password',
                            hintStyle: TextStyle(color: Colors.grey[600]),
                            prefixIcon: Icon(Icons.lock_outline, color: colorScheme.primary),
                            suffixIcon: IconButton(
                              icon: Icon(
                                obscurePassword.value ? Icons.visibility_off : Icons.visibility,
                                color: colorScheme.primary,
                              ),
                              tooltip: obscurePassword.value ? 'Show password' : 'Hide password',
                              onPressed: () => obscurePassword.toggle(),
                            ),
                            filled: true,
                            fillColor: AppColors.INPUT_FILL,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(color: colorScheme.primary, width: 2),
                            ),
                          ),
                          obscureText: obscurePassword.value,
                          onChanged: (value) {
                            password2.value = value;
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Switch to bypass the strength requirement and allow weak passwords.
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.INPUT_FILL,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Obx(
                        () => SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          activeColor: colorScheme.primary,
                          title: Text(
                            'Allow insecure password',
                            style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
                          ),
                          subtitle: Text(
                            'Skip the strength requirement (not recommended)',
                            style: TextStyle(color: Colors.grey[600], fontSize: 12),
                          ),
                          value: allowInsecure.value,
                          onChanged: (value) => allowInsecure.value = value,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.withAlpha(20),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.withAlpha(50)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, color: Colors.red, size: 20),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'The password is not stored anywhere, please be careful!',
                              style: TextStyle(color: Colors.red, fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    const BiometricEnable(silent: true),
                    const SizedBox(height: 32),
                    SizedBox(
                      height: 52,
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          if (password1.value != password2.value) {
                            showSafeSnackbar(
                              title: 'Error',
                              message: 'Passwords do not match',
                              backgroundColor: Theme.of(context).colorScheme.error,
                              textColor: Theme.of(context).colorScheme.onError,
                            );
                            return;
                          }

                          // Enforce strength in production; skip in debug for
                          // convenience or when the user opts into insecure passwords.
                          if (!DEBUG_MODE && !allowInsecure.value) {
                            final score = _passwordStrength(password1.value);
                            if (score < 4) {
                              showSafeSnackbar(
                                title: 'Weak password',
                                message: 'Password must be at least $_MIN_PASSWORD_LENGTH characters '
                                    'and contain uppercase, lowercase, digit and symbol.',
                                backgroundColor: Theme.of(context).colorScheme.error,
                                textColor: Theme.of(context).colorScheme.onError,
                              );
                              return;
                            }
                          }

                          appStore.setMasterPassword(password1.value);
                          final salt = generateSalt();
                          await appStore.deriveAndCacheKey(password1.value, salt);
                          await appStore.getVault().saveMeta();
                          await appStore.persistUnlockKey();
                          Get.off(() => const HomeScreen());
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colorScheme.primary,
                          foregroundColor: Colors.white,
                          elevation: 6,
                          shadowColor: colorScheme.primary.withAlpha(100),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: const Text(
                          'Create Vault',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'v$APP_VERSION',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
