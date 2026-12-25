import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/store.dart';

/// A thin, full-width animated banner that displays the current sync status.
///
/// Reacts to [appStore.syncStatus] via [Obx]. Hidden for idle, checking,
/// and pendingPush states. Shows colored banners for syncing, synced,
/// error, and offline states with smooth transitions.
class SyncStatusBanner extends StatelessWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final status = appStore.syncStatus.value;
      final message = appStore.syncStatusMessage.value;

      final Widget? banner = _buildBanner(status, message);

      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (child, animation) {
          return SizeTransition(
            sizeFactor: animation,
            child: child,
          );
        },
        child: banner ?? const SizedBox.shrink(key: ValueKey('hidden')),
      );
    });
  }

  /// Builds the appropriate banner widget for the given [status].
  Widget? _buildBanner(SyncStatus status, String message) {
    switch (status) {
      case SyncStatus.syncing:
        return const _BannerRow(
          key: ValueKey('syncing'),
          color: Colors.blue,
          icon: null,
          text: 'Syncing...',
          showProgress: true,
        );
      case SyncStatus.synced:
        return const _BannerRow(
          key: ValueKey('synced'),
          color: Colors.green,
          icon: Icons.check_circle_outline,
          text: 'Synced',
        );
      case SyncStatus.error:
        return _BannerRow(
          key: const ValueKey('error'),
          color: Colors.red,
          icon: Icons.error_outline,
          text: message.isNotEmpty ? message : 'Sync error',
          onTap: () => appStore.syncScheduler.forceSyncNow(),
        );
      case SyncStatus.offline:
        return const _BannerRow(
          key: ValueKey('offline'),
          color: Colors.amber,
          icon: Icons.cloud_off,
          text: 'Offline — will retry',
        );
      case SyncStatus.checking:
      case SyncStatus.pendingPush:
        // Still failing until a sync succeeds: keep the last error visible.
        return message.isEmpty ? null : _buildBanner(SyncStatus.error, message);
      case SyncStatus.idle:
        return null;
    }
  }
}

/// Internal banner row with icon, text, optional progress indicator, and tap action.
class _BannerRow extends StatelessWidget {
  final Color color;
  final IconData? icon;
  final String text;
  final bool showProgress;
  final VoidCallback? onTap;

  const _BannerRow({
    super.key,
    required this.color,
    required this.icon,
    required this.text,
    this.showProgress = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 36,
        color: color.withAlpha(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: 6),
                  ],
                  if (showProgress) ...[
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 12,
                        color: color,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.refresh, size: 14, color: color),
                  ],
                ],
              ),
            ),
            if (showProgress)
              LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
          ],
        ),
      ),
    );
  }
}
