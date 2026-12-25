// ignore_for_file: constant_identifier_names

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:http/http.dart' as http;
import 'package:liwe3/utils/debug.dart';

import '../config/store.dart';
import 'sync_engine.dart';

/// Shown when "Sync Now" is pressed while the scheduler is not running.
const SYNC_NOT_RUNNING_MESSAGE = 'Sync is not running: lock and unlock the vault';

/// Whether [error] means that Google Drive could not be reached.
bool isOfflineError(Object error) =>
    error is SocketException ||
    error is TlsException ||
    error is TimeoutException ||
    error is http.ClientException ||
    (error is PlatformException && error.code == 'network_error');

/// Short text for a failed sync: the fix when it is known, otherwise the error.
String syncErrorMessage(Object error) {
  const maxLength = 200;
  const signInCodes = {'sign_in_required', 'failed_to_recover_auth', 'user_recoverable_auth'};

  if (error is PlatformException && signInCodes.contains(error.code)) return SIGN_IN_AGAIN_MESSAGE;

  final text = '$error';
  if (text.contains('invalid_grant') || text.contains('status: 401')) return SIGN_IN_AGAIN_MESSAGE;
  if (text.contains('storageQuotaExceeded')) return 'Your Google Drive storage is full';
  return text.length <= maxLength ? text : '${text.substring(0, maxLength)}...';
}

/// Central coordinator for automatic background sync.
///
/// Manages debounced auto-push after local changes, periodic polling for
/// remote updates, and app-resume immediate checks. Only one sync runs at
/// a time - concurrent requests set a [_pendingResync] flag.
///
/// It is running from [start] (unlock) to [stop] (lock). While the app is in
/// background it is only paused: [onAppResumed] makes it work again.
class SyncScheduler {
  Timer? _debounceTimer;
  Timer? _periodicTimer;
  Timer? _statusClearTimer;
  bool _syncRunning = false;
  bool _pendingResync = false;
  int _consecutiveFailures = 0;
  bool _stopped = true;
  bool _paused = false;

  /// "Sync Now" was pressed and its result has not been shown yet.
  bool _manual = false;

  static const DEBOUNCE_SECONDS = 5;
  static const POLL_INTERVAL_SECONDS = 600;
  static const MAX_RETRY_SECONDS = 1800; // 30 min backoff cap (must stay > POLL_INTERVAL_SECONDS)
  static const STATUS_CLEAR_SECONDS = 3;
  static const CONSECUTIVE_FAILURE_THRESHOLD = 3;
  static const OFFLINE_RETRY_SECONDS = 30;
  static const RESYNC_DELAY_SECONDS = 1;

  /// Called from vault.saveVault() / otpVault.save() after local changes.
  ///
  /// Starts or restarts a debounce timer - the actual push fires
  /// [DEBOUNCE_SECONDS] after the last call. In background there may be no
  /// "later", so the push starts at once.
  void notifyLocalChange() {
    if (!appStore.syncEnabled.value) return;
    if (_stopped) return;

    _debounceTimer?.cancel();
    if (_paused) {
      _runSync(check: false);
      return;
    }

    appStore.syncStatus.value = SyncStatus.pendingPush;
    _debounceTimer = Timer(const Duration(seconds: DEBOUNCE_SECONDS), () => _runSync(check: false));
  }

  /// Called when the app resumes from background - triggers an immediate
  /// check + sync if needed and restarts the polling suspended by [pause].
  void onAppResumed() {
    if (!appStore.syncEnabled.value) return;
    if (_stopped) return;

    zprint('=== SyncScheduler: app resumed, running immediate sync');
    _paused = false;
    _runSync();
    _restartPeriodicTimer();
  }

  /// Called when the app goes to background: suspends the polling and pushes
  /// right away a change still waiting for its debounce.
  void pause() {
    if (_stopped) return;

    final hasPendingChange = _debounceTimer?.isActive ?? false;
    _debounceTimer?.cancel();
    _periodicTimer?.cancel();
    _paused = true;
    zprint('=== SyncScheduler: paused');
    if (hasPendingChange) _runSync(check: false);
  }

  /// Starts the scheduler: begins periodic polling and runs an immediate check.
  ///
  /// Called after successful vault unlock.
  void start() {
    if (!appStore.syncEnabled.value) return;

    _stopped = false;
    _paused = false;
    _consecutiveFailures = 0;
    appStore.syncStatusMessage.value = '';
    zprint('=== SyncScheduler: started');

    // Immediate check + sync
    _runSync();
    _restartPeriodicTimer();
  }

  /// Stops the scheduler: cancels all timers.
  ///
  /// Called on session lock and when sync is disabled. Only [start] makes it
  /// work again; use [pause] when the app goes to background.
  void stop() {
    _stopped = true;
    _paused = false;
    _manual = false;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _statusClearTimer?.cancel();
    _statusClearTimer = null;
    _pendingResync = false;
    zprint('=== SyncScheduler: stopped');
  }

  /// Manual trigger from the UI (menu / settings "Sync Now"). Always ends with
  /// a visible result.
  void forceSyncNow() {
    if (!appStore.syncEnabled.value) return;
    if (_stopped) {
      _setStatus(SyncStatus.error, SYNC_NOT_RUNNING_MESSAGE);
      return;
    }

    _consecutiveFailures = 0;
    _manual = true;
    _runSync();
  }

  // ---------------------------------------------------------------------------
  // Internal
  // ---------------------------------------------------------------------------

  /// Publishes [status] with its [message].
  void _setStatus(SyncStatus status, [String message = '']) {
    appStore.syncStatusMessage.value = message;
    appStore.syncStatus.value = status;
  }

  /// Restarts the periodic poll timer.
  void _restartPeriodicTimer() {
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(
      const Duration(seconds: POLL_INTERVAL_SECONDS),
      (_) => _runSync(),
    );
  }

  /// Runs one sync cycle with concurrency guard and error handling.
  ///
  /// With [check] the manifests are compared first and nothing else is done
  /// when they match; without it (local changes) the sync starts directly.
  Future<void> _runSync({bool check = true}) async {
    if (_stopped) return;
    if (_isSyncPasswordMissing()) return;
    if (_syncRunning) {
      _pendingResync = true;
      return;
    }

    _syncRunning = true;
    final manual = _manual;
    _manual = false;

    try {
      if (check) {
        // The message of a previous error stays until this cycle succeeds.
        appStore.syncStatus.value = SyncStatus.checking;
        final result = await appStore.syncEngine.checkForUpdates();
        if (_stopped) return;

        if (result == SyncCheckResult.upToDate && !appStore.syncReplaceRemote.value) {
          await _handleSuccess(showResult: manual);
          return;
        }
      }

      appStore.syncStatus.value = SyncStatus.syncing;
      final success = await appStore.syncEngine.performSync();
      if (_stopped) return;

      if (!success) {
        _handleFailure('Sync failed');
        return;
      }
      await _handleSuccess(showResult: true);
      // Refresh the reactive vault entries
      appStore.getVault().entries.refresh();
    } on SyncCancelledException {
      zprint('=== SyncScheduler: sync cancelled');
      // Same scheduler session: the backend was replaced, so sync with the new one.
      if (!_stopped) _pendingResync = true;
    } catch (e) {
      if (_stopped) return;
      zprint('=== SyncScheduler: sync error: type=${e.runtimeType}');
      if (isOfflineError(e)) {
        _handleOffline();
      } else {
        _handleFailure(syncErrorMessage(e));
      }
    } finally {
      _syncRunning = false;

      if (_pendingResync && !_stopped) {
        _pendingResync = false;
        // Schedule a re-check shortly
        Future.delayed(const Duration(seconds: RESYNC_DELAY_SECONDS), _runSync);
      }
    }
  }

  /// Returns true (and shows a persistent error) when no sync password is set.
  ///
  /// Sync is paused, not failed: no retry counter.
  bool _isSyncPasswordMissing() {
    if (appStore.getSyncPasswordHash().isNotEmpty) return false;

    _setStatus(SyncStatus.error, SYNC_PASSWORD_REQUIRED_MESSAGE);
    return true;
  }

  /// Handles a completed sync: local and remote are the same now.
  Future<void> _handleSuccess({required bool showResult}) async {
    _consecutiveFailures = 0;
    _setStatus(showResult ? SyncStatus.synced : SyncStatus.idle);
    if (showResult) _autoClearSynced();
    await appStore.markSynced();
  }

  /// Handles a sync failure: increments counter, sets status, schedules retry.
  ///
  /// The error is never cleared by a timer: only a successful sync may make the
  /// app look up to date again.
  void _handleFailure(String message) {
    _consecutiveFailures++;
    _setStatus(SyncStatus.error, message);

    if (_consecutiveFailures >= CONSECUTIVE_FAILURE_THRESHOLD) {
      zprint('=== SyncScheduler: $_consecutiveFailures consecutive failures, backing off');
      final backoffSeconds =
          (POLL_INTERVAL_SECONDS * _consecutiveFailures).clamp(POLL_INTERVAL_SECONDS, MAX_RETRY_SECONDS);
      _retryIn(Duration(seconds: backoffSeconds));
    }
  }

  /// Handles offline state with a retry timer.
  void _handleOffline() {
    _consecutiveFailures++;
    _setStatus(SyncStatus.offline, 'No network connection');
    _retryIn(const Duration(seconds: OFFLINE_RETRY_SECONDS));
  }

  /// Replaces the next poll with a retry after [delay]. In background nothing
  /// is scheduled: [onAppResumed] syncs anyway.
  void _retryIn(Duration delay) {
    if (_paused) return;

    _periodicTimer?.cancel();
    _periodicTimer = Timer(delay, () {
      if (_stopped) return;
      // First the timer, so that a new failure can replace it.
      _restartPeriodicTimer();
      _runSync();
    });
  }

  /// Clears the "Synced" banner after [STATUS_CLEAR_SECONDS].
  void _autoClearSynced() {
    _statusClearTimer?.cancel();
    _statusClearTimer = Timer(const Duration(seconds: STATUS_CLEAR_SECONDS), () {
      if (appStore.syncStatus.value == SyncStatus.synced) _setStatus(SyncStatus.idle);
    });
  }
}
