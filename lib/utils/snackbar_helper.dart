import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Safely shows a snackbar using [ScaffoldMessenger] when available,
/// falling back to [Get.snackbar] if not. Prevents "No Overlay widget found"
/// crashes on desktop platforms where GetX overlay may not be present.
void showSafeSnackbar({
  required String title,
  required String message,
  Color backgroundColor = Colors.blue,
  Color textColor = Colors.white,
  Duration duration = const Duration(seconds: 3),
}) {
  try {
    final ctx = Get.context;
    if (ctx != null) {
      final messenger = ScaffoldMessenger.maybeOf(ctx);
      if (messenger != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('$title: $message', style: TextStyle(color: textColor)),
            backgroundColor: backgroundColor,
            duration: duration,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        );
        return;
      }
    }

    // Fallback: try Get.snackbar
    Get.snackbar(
      title,
      message,
      backgroundColor: backgroundColor,
      colorText: textColor,
      margin: const EdgeInsets.all(8),
      borderRadius: 8,
      duration: duration,
    );
  } catch (e) {
    debugPrint('=== showSafeSnackbar failed: $e — $title: $message');
  }
}
