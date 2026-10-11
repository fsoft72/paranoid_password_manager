// ignore_for_file: constant_identifier_names

import 'dart:async';
import 'dart:io';

import 'package:liwe3/utils/debug.dart';

import '../config/store.dart';
import 'sync_engine.dart';

/// Central coordinator for automatic background sync.
///
/// Manages debounced auto-push after local changes, periodic polling for
/// remote updates, and app-resume immediate checks. Only one sync runs at
/// a time — concurrent requests set a [_pendingResync] flag.
class SyncScheduler {
  Timer? _debounceTimer;
  Timer? _periodicTimer;
  Timer? _statusClearTimer;
  bool _syncRunning = false;
  bool _pendingResync = false;
  int _consecutiveFailures = 0;
  bool _stopped = true;

  static const DEBOUNCE_SECONDS = 5;
  static const POLL_INTERVAL_SECONDS = 600;
  static const MAX_RETRY_SECONDS = 1800; // 30 min backoff cap (must stay > POLL_INTERVAL_SECONDS)
  static const STATUS_CLEAR_SECONDS = 8;
  static const CONSECUTIVE_FAILURE_THRESHOLD = 3;
  static const OFFLINE_RETRY_SECONDS = 30;
  static const RESYNC_DELAY_SECONDS = 1;

  /// Called from vault.saveVault() / otpVault.save() after local changes.
  ///
  /// Starts or restarts a debounce timer — the actual push fires
  /// [DEBOUNCE_SECONDS] after the last call.
  void notifyLocalChange() {
    if (!appStore.syncEnabled.value) return;
    if (_stopped) return;

    _debounceTimer?.cancel();
    appStore.syncStatus.value = SyncStatus.pendingPush;

    _debounceTimer = Timer(const Duration(seconds: DEBOUNCE_SECONDS), () {
      _autoPush();
    });
  }

  /// Called when the app resumes from background — triggers an immediate
  /// check + sync if needed.
  void onAppResumed() {
    if (!appStore.syncEnabled.value) return;
    if (_stopped) return;

    zprint('=== SyncScheduler: app resumed, running immediate sync');
    _runSync();
    _restartPeriodicTimer();
  }

  /// Starts the scheduler: begins periodic polling and runs an immediate check.
  ///
  /// Called after successful vault unlock.
  void start() {
    if (!appStore.syncEnabled.value) return;

    _stopped = false;
    _consecutiveFailures = 0;
    zprint('=== SyncScheduler: started');

    // Immediate check + sync
    _runSync();
    _restartPeriodicTimer();
  }

  /// Stops the scheduler: cancels all timers.
  ///
  /// Called on session lock and app pause.
  void stop() {
    _stopped = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _statusClearTimer?.cancel();
    _statusClearTimer = null;
    _pendingResync = false;
    zprint('=== SyncScheduler: stopped');
  }

  /// Manual trigger from the UI (menu / settings "Sync Now").
  void forceSyncNow() {
    if (!appStore.syncEnabled.value) return;

    _consecutiveFailures = 0;
    _runSync();
  }

  // ---------------------------------------------------------------------------
  // Internal
  // ---------------------------------------------------------------------------

  /// Restarts the periodic poll timer.
  void _restartPeriodicTimer() {
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(
      const Duration(seconds: POLL_INTERVAL_SECONDS),
      (_) => _runSync(),
    );
  }

  /// Runs a full check + sync cycle with concurrency guard and error handling.
  Future<void> _runSync() async {
    if (_stopped) return;
    if (_isSyncPasswordMissing()) return;
    if (_syncRunning) {
      _pendingResync = true;
      return;
    }

    _syncRunning = true;

    try {
      appStore.syncStatus.value = SyncStatus.checking;

      final checkResult = await appStore.syncEngine.checkForUpdates();

      if (_stopped) return;

      if (checkResult == SyncCheckResult.error) {
        _handleFailure('Failed to check for updates');
        return;
      }

      if (appStore.syncReplaceRemote.value ||
          checkResult == SyncCheckResult.remoteNewer ||
          checkResult == SyncCheckResult.localNewer ||
          checkResult == SyncCheckResult.firstSync) {
        appStore.syncStatus.value = SyncStatus.syncing;

        final success = await appStore.syncEngine.performSync();

        if (_stopped) return;

        if (success) {
          _consecutiveFailures = 0;
          appStore.syncStatus.value = SyncStatus.synced;
          appStore.syncStatusMessage.value = '';
          await appStore.markSynced();
          _autoClearStatus(const Duration(seconds: 3));
          // Refresh the reactive vault entries
          appStore.getVault().entries.refresh();
        } else {
          _handleFailure('Sync failed');
        }
      } else {
        // Up to date — go back to idle
        _consecutiveFailures = 0;
        appStore.syncStatus.value = SyncStatus.idle;
        await appStore.markSynced();
      }
    } on SocketException catch (_) {
      _handleOffline();
    } catch (e) {
      zprint('=== SyncScheduler: unexpected error: $e');
      _handleFailure(e.toString());
    } finally {
      _syncRunning = false;

      if (_pendingResync && !_stopped) {
        _pendingResync = false;
        // Schedule a re-check shortly
        Future.delayed(const Duration(seconds: 1), () => _runSync());
      }
    }
  }

  /// Push-only path after local changes (debounced).
  Future<void> _autoPush() async {
    if (_stopped) return;
    if (_isSyncPasswordMissing()) return;
    if (_syncRunning) {
      _pendingResync = true;
      return;
    }

    _syncRunning = true;

    try {
      appStore.syncStatus.value = SyncStatus.syncing;

      final success = await appStore.syncEngine.performSync();

      if (_stopped) return;

      if (success) {
        _consecutiveFailures = 0;
        appStore.syncStatus.value = SyncStatus.synced;
        appStore.syncStatusMessage.value = '';
        await appStore.markSynced();
        _autoClearStatus(const Duration(seconds: 3));
      } else {
        _handleFailure('Push failed');
      }
    } on SocketException catch (_) {
      _handleOffline();
    } catch (e) {
      zprint('=== SyncScheduler: auto-push error: $e');
      _handleFailure(e.toString());
    } finally {
      _syncRunning = false;

      if (_pendingResync && !_stopped) {
        _pendingResync = false;
        Future.delayed(const Duration(seconds: RESYNC_DELAY_SECONDS), () => _runSync());
      }
    }
  }

  /// Returns true (and shows a persistent error) when no sync password is set.
  ///
  /// Sync is paused, not failed: no retry counter, no auto-clear of the message.
  bool _isSyncPasswordMissing() {
    if (appStore.getSyncPasswordHash().isNotEmpty) return false;

    appStore.syncStatus.value = SyncStatus.error;
    appStore.syncStatusMessage.value = SYNC_PASSWORD_REQUIRED_MESSAGE;
    return true;
  }

  /// Handles a sync failure: increments counter, sets status, schedules retry.
  void _handleFailure(String message) {
    _consecutiveFailures++;
    appStore.syncStatus.value = SyncStatus.error;
    appStore.syncStatusMessage.value = message;
    _autoClearStatus(const Duration(seconds: STATUS_CLEAR_SECONDS));

    if (_consecutiveFailures >= CONSECUTIVE_FAILURE_THRESHOLD) {
      zprint('=== SyncScheduler: $_consecutiveFailures consecutive failures, backing off');
      _periodicTimer?.cancel();
      final backoffSeconds =
          (POLL_INTERVAL_SECONDS * _consecutiveFailures).clamp(POLL_INTERVAL_SECONDS, MAX_RETRY_SECONDS);
      _periodicTimer = Timer(Duration(seconds: backoffSeconds), () {
        if (!_stopped) {
          _runSync();
          _restartPeriodicTimer();
        }
      });
    }
  }

  /// Handles offline state with a retry timer.
  void _handleOffline() {
    _consecutiveFailures++;
    appStore.syncStatus.value = SyncStatus.offline;
    appStore.syncStatusMessage.value = 'No network connection';

    // Retry in 30s
    _periodicTimer?.cancel();
    _periodicTimer = Timer(const Duration(seconds: OFFLINE_RETRY_SECONDS), () {
      if (!_stopped) {
        _runSync();
        _restartPeriodicTimer();
      }
    });
  }

  /// Auto-clears the status back to idle after [duration].
  void _autoClearStatus(Duration duration) {
    _statusClearTimer?.cancel();
    _statusClearTimer = Timer(duration, () {
      if (appStore.syncStatus.value == SyncStatus.synced || appStore.syncStatus.value == SyncStatus.error) {
        appStore.syncStatus.value = SyncStatus.idle;
        appStore.syncStatusMessage.value = '';
      }
    });
  }
}
