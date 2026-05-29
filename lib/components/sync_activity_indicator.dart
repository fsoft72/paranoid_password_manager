import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/app_colors.dart';
import '../config/store.dart';

/// A small, non-interactive "syncing" pill shown in the top-right corner while
/// a sync is actively in progress.
///
/// Reacts to [appStore.syncStatus] via [Obx]: visible only for
/// [SyncStatus.checking] and [SyncStatus.syncing] (both represent active sync
/// work); hidden for every other state. Transient synced / error / offline
/// feedback is intentionally left to [SyncStatusBanner]. A short fade avoids
/// flicker on fast checks.
///
/// Mounted once globally via `GetMaterialApp.builder` so it appears on every
/// screen without per-screen wiring.
class SyncActivityIndicator extends StatelessWidget {
  const SyncActivityIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final status = appStore.syncStatus.value;
      final inProgress = status == SyncStatus.checking || status == SyncStatus.syncing;

      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: inProgress ? const _SyncPill() : const SizedBox.shrink(),
      );
    });
  }
}

/// The visible pill: a small spinner plus a "Sync" label.
class _SyncPill extends StatelessWidget {
  const _SyncPill();

  @override
  Widget build(BuildContext context) {
    // Wrapped in a transparent Material: this widget is mounted in
    // GetMaterialApp.builder, ABOVE the navigator, so it has no Material
    // ancestor. Without one, the Text renders with the yellow "missing
    // Material" double underline.
    return Material(
      type: MaterialType.transparency,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.FIELD_ROW_BG.withAlpha(235),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.PRIMARY.withAlpha(80), width: 0.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(60),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.PRIMARY,
              ),
            ),
            SizedBox(width: 8),
            Text(
              'Sync',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.PRIMARY,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
