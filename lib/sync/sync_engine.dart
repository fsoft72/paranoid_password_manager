import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:liwe3/utils/debug.dart';

import '../config/store.dart';
import '../models/form_template.dart';
import '../models/tombstone.dart';
import '../models/vault.dart';
import '../models/vault_entry.dart';
import '../otp/otp_entry.dart';
import '../utils.dart';
import '../utils/snackbar_helper.dart';
import 'sync_backend.dart';

/// Orchestrates the sync flow: check for updates, perform merge, upload/download.
///
/// Uses a pluggable [SyncBackend] for actual file transfer.
/// The merge algorithm works at the entry-level using [lastModified] timestamps
/// and [Tombstone] records for deletion propagation.
class SyncEngine {
  SyncBackend? _backend;

  SyncEngine();

  /// Sets the active sync backend.
  void setBackend(SyncBackend backend) {
    _backend = backend;
  }

  /// Returns the currently active backend, if any.
  SyncBackend? get backend => _backend;

  // ---------------------------------------------------------------------------
  // Check for updates (background, non-blocking)
  // ---------------------------------------------------------------------------

  /// Checks if a newer version exists on the remote.
  /// Sets [appStore.syncAvailable] reactively. Does NOT perform the actual sync.
  Future<void> checkForUpdates() async {
    if (_backend == null) return;
    if (!appStore.syncEnabled.value) return;

    try {
      appStore.syncInProgress.value = true;
      final remoteManifest = await _backend!.fetchRemoteManifest();

      if (remoteManifest == null) {
        // No remote data yet. First sync scenario — user can push local data.
        appStore.syncAvailable.value = true;
        zprint('=== SyncEngine: No remote data found, first sync available');
        return;
      }

      final vault = appStore.getVault();
      final localManifest = vault.syncManifest;

      if (localManifest.isOlderThan(remoteManifest)) {
        appStore.syncAvailable.value = true;
        zprint('=== SyncEngine: Remote is newer (remote v${remoteManifest.version} > local v${localManifest.version})');
      } else if (remoteManifest.isOlderThan(localManifest)) {
        // Local is newer, we should push
        appStore.syncAvailable.value = true;
        zprint('=== SyncEngine: Local is newer, push available');
      } else {
        appStore.syncAvailable.value = false;
        zprint('=== SyncEngine: Already up to date (v${localManifest.version})');
      }
    } catch (e) {
      zprint('=== SyncEngine checkForUpdates error: $e');
      // Don't set syncAvailable on error — silently fail the background check.
    } finally {
      appStore.syncInProgress.value = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Full sync (user-triggered)
  // ---------------------------------------------------------------------------

  /// Performs the full sync: download remote, merge, re-encrypt, upload merged result.
  /// Returns true on success, false on failure.
  Future<bool> performSync() async {
    if (_backend == null) {
      _showError('No sync backend configured');
      return false;
    }

    try {
      appStore.syncInProgress.value = true;
      final vault = appStore.getVault();

      // Derive key material for sync encryption.
      // Use a deterministic salt from the sync key so both devices produce the same key material.
      final syncPasswordHash = appStore.getSyncPasswordHash();
      Uint8List syncKeyMaterial;
      if (syncPasswordHash.isNotEmpty) {
        final syncSalt = Uint8List.fromList(utf8.encode(syncPasswordHash.substring(0, SALT_LENGTH)));
        syncKeyMaterial = await deriveKeyMaterialAsync(syncPasswordHash, syncSalt);
      } else {
        syncKeyMaterial = appStore.getDerivedKeyBytes();
      }

      // 1. Try to fetch remote data
      SyncPayload? remotePayload;
      try {
        remotePayload = await _backend!.fetchRemoteData();
      } on Exception catch (e) {
        final msg = e.toString();
        // Only treat "No remote data" / "Incomplete remote data" as first-sync.
        // Any other error (network, auth, etc.) should surface to the user.
        if (msg.contains('No remote data') || msg.contains('Incomplete remote data')) {
          zprint('=== SyncEngine: No remote data, will push local data. Error: $e');
        } else {
          zprint('=== SyncEngine: fetchRemoteData failed: $e');
          _showError('Failed to fetch remote data: $msg');
          return false;
        }
      }

      if (remotePayload == null) {
        // First sync: push local data
        await _pushLocalData(vault, appStore.getDerivedKeyBytes(), syncKeyMaterial);
        appStore.syncAvailable.value = false;
        _showSuccess('First sync completed — data uploaded');
        return true;
      }

      // 2. Decrypt remote vault entries (using sync encryption key)
      List<VaultEntry> remoteEntries;
      try {
        final remoteEntriesJson = vault.dec3(remotePayload.encryptedVault, syncKeyMaterial);
        remoteEntries = _parseEntries(remoteEntriesJson);
      } catch (e) {
        zprint('=== SyncEngine: decrypt/parse remote vault failed: type=${e.runtimeType}');
        _showError('Failed to decrypt remote vault. Wrong sync password?');
        return false;
      }

      // 3. Parse remote templates
      List<FormTemplate> remoteTemplates;
      try {
        remoteTemplates = _parseTemplates(remotePayload.templatesJson);
      } catch (e) {
        _showError('Failed to parse remote templates');
        return false;
      }

      // 4. Parse remote tombstones
      List<Tombstone> remoteTombstones;
      try {
        remoteTombstones = _parseTombstones(remotePayload.tombstonesJson);
      } catch (e) {
        remoteTombstones = [];
      }

      // 5. Merge entries
      final localEntries = List<VaultEntry>.from(vault.entries);
      final localTombstones = List<Tombstone>.from(vault.tombstones);
      final mergedEntries = _mergeEntries(localEntries, remoteEntries, localTombstones, remoteTombstones);

      // 6. Merge templates
      final localTemplates = List<FormTemplate>.from(vault.templates);
      final mergedTemplates = _mergeTemplates(localTemplates, remoteTemplates, localTombstones, remoteTombstones);

      // 7. Merge tombstones (union, deduplicated)
      final mergedTombstones = _mergeTombstones(localTombstones, remoteTombstones);

      // 7b. Merge OTP entries (if remote has OTP data)
      List<OtpEntry>? mergedOtpEntries;
      if (remotePayload.encryptedOtp != null && remotePayload.encryptedOtp!.isNotEmpty) {
        try {
          final remoteOtpJson = vault.dec3(remotePayload.encryptedOtp!, syncKeyMaterial);
          final remoteOtpEntries = _parseOtpEntries(remoteOtpJson);
          final localOtpEntries = List<OtpEntry>.from(appStore.otpVault.entries);
          mergedOtpEntries = _mergeOtpEntries(localOtpEntries, remoteOtpEntries, localTombstones, remoteTombstones);
        } catch (e) {
          zprint('=== SyncEngine: OTP merge failed (non-fatal): $e');
        }
      }

      // 8. Apply merged data to local vault
      _applyMergedEntries(vault, mergedEntries);
      _applyMergedTemplates(vault, mergedTemplates);
      _applyMergedTombstones(vault, mergedTombstones);

      // Apply merged OTP entries if available
      if (mergedOtpEntries != null) {
        appStore.otpVault.replaceAll(mergedOtpEntries);
      }

      // 9. Save locally (this bumps the manifest)
      await vault.saveVault(force: true);

      // 10. Push merged data to remote
      await _pushLocalData(vault, appStore.getDerivedKeyBytes(), syncKeyMaterial);

      appStore.syncAvailable.value = false;
      _showSuccess('Sync completed successfully');
      return true;
    } catch (e) {
      zprint('=== SyncEngine performSync error: $e');
      _showError('Sync failed: ${e.toString()}');
      return false;
    } finally {
      appStore.syncInProgress.value = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Merge logic
  // ---------------------------------------------------------------------------

  /// Generic merge: merges two lists of items by ID using timestamps and tombstones.
  ///
  /// Items modified after their tombstone's deletedAt are kept (re-created).
  List<T> _mergeByTimestamp<T>({
    required List<T> local,
    required List<T> remote,
    required String Function(T) idOf,
    required int Function(T) timestampOf,
    required String tombstoneType,
    required List<Tombstone> localTombstones,
    required List<Tombstone> remoteTombstones,
  }) {
    final allTombstones = _mergeTombstones(localTombstones, remoteTombstones);
    final filtered = allTombstones.where((t) => t.type == tombstoneType).toList();

    final localMap = {for (final e in local) idOf(e): e};
    final remoteMap = {for (final e in remote) idOf(e): e};
    final allIds = {...localMap.keys, ...remoteMap.keys};

    final merged = <T>[];

    for (final id in allIds) {
      final tombstone = filtered.cast<Tombstone?>().firstWhere(
            (t) => t!.id == id,
            orElse: () => null,
          );

      final localItem = localMap[id];
      final remoteItem = remoteMap[id];

      if (tombstone != null) {
        final best = _newest(localItem, remoteItem, timestampOf);
        if (best != null && timestampOf(best) > tombstone.deletedAt) {
          merged.add(best);
        }
        continue;
      }

      if (localItem != null && remoteItem != null) {
        merged.add(timestampOf(localItem) >= timestampOf(remoteItem) ? localItem : remoteItem);
      } else if (localItem != null) {
        merged.add(localItem);
      } else if (remoteItem != null) {
        merged.add(remoteItem);
      }
    }

    return merged;
  }

  /// Merges two lists of entries using entry-level timestamps and tombstones.
  List<VaultEntry> _mergeEntries(
    List<VaultEntry> local,
    List<VaultEntry> remote,
    List<Tombstone> localTombstones,
    List<Tombstone> remoteTombstones,
  ) {
    return _mergeByTimestamp(
      local: local,
      remote: remote,
      idOf: (e) => e.id,
      timestampOf: (e) => e.lastModified,
      tombstoneType: TOMBSTONE_TYPE_ENTRY,
      localTombstones: localTombstones,
      remoteTombstones: remoteTombstones,
    );
  }

  /// Merges two lists of templates using template-level timestamps and tombstones.
  List<FormTemplate> _mergeTemplates(
    List<FormTemplate> local,
    List<FormTemplate> remote,
    List<Tombstone> localTombstones,
    List<Tombstone> remoteTombstones,
  ) {
    return _mergeByTimestamp(
      local: local,
      remote: remote,
      idOf: (t) => t.id,
      timestampOf: (t) => t.lastModified,
      tombstoneType: TOMBSTONE_TYPE_TEMPLATE,
      localTombstones: localTombstones,
      remoteTombstones: remoteTombstones,
    );
  }

  /// Merges two lists of tombstones: union, deduplicated by id+type, keeping the latest deletedAt.
  List<Tombstone> _mergeTombstones(List<Tombstone> local, List<Tombstone> remote) {
    final map = <String, Tombstone>{};

    for (final t in [...local, ...remote]) {
      final key = '${t.type}:${t.id}';
      final existing = map[key];
      if (existing == null || t.deletedAt > existing.deletedAt) {
        map[key] = t;
      }
    }

    return map.values.toList();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// Merges two lists of OTP entries using entry-level timestamps and tombstones.
  List<OtpEntry> _mergeOtpEntries(
    List<OtpEntry> local,
    List<OtpEntry> remote,
    List<Tombstone> localTombstones,
    List<Tombstone> remoteTombstones,
  ) {
    return _mergeByTimestamp(
      local: local,
      remote: remote,
      idOf: (e) => e.id,
      timestampOf: (e) => e.lastModified,
      tombstoneType: TOMBSTONE_TYPE_OTP,
      localTombstones: localTombstones,
      remoteTombstones: remoteTombstones,
    );
  }

  /// Parses OTP entries from a JSON string using [OtpVault]'s format.
  List<OtpEntry> _parseOtpEntries(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['otpEntries'] as List<dynamic>? ?? [];
    return list.map((e) => OtpEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Returns whichever item has the higher timestamp, or null if both are null.
  T? _newest<T>(T? a, T? b, int Function(T) timestampOf) {
    if (a == null) return b;
    if (b == null) return a;
    return timestampOf(a) >= timestampOf(b) ? a : b;
  }

  /// Parses vault entries from a JSON string.
  List<VaultEntry> _parseEntries(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['entries'] as List<dynamic>? ?? [];
    return list.map((e) => VaultEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Parses templates from a JSON string.
  List<FormTemplate> _parseTemplates(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['templates'] as List<dynamic>? ?? [];
    return list.map((e) => FormTemplate.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Parses tombstones from a JSON string.
  List<Tombstone> _parseTombstones(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['tombstones'] as List<dynamic>? ?? [];
    return list.map((e) => Tombstone.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Replaces vault entries with the merged list.
  void _applyMergedEntries(Vault vault, List<VaultEntry> merged) {
    vault.entries.clear();
    vault.entries.addAll(merged);
  }

  /// Replaces templates with the merged list.
  void _applyMergedTemplates(Vault vault, List<FormTemplate> merged) {
    vault.templateManager.clearAndReplace(merged);
  }

  /// Replaces tombstones with the merged list.
  void _applyMergedTombstones(Vault vault, List<Tombstone> merged) {
    vault.tombstones.clear();
    vault.tombstones.addAll(merged);
  }

  /// Pushes local data to the remote backend.
  ///
  /// The [masterKeyMaterial] is used to decrypt the local vault.enc file,
  /// while [syncKeyMaterial] is used to re-encrypt for the remote backup.
  Future<void> _pushLocalData(Vault vault, Uint8List masterKeyMaterial, Uint8List syncKeyMaterial) async {
    final directory = appStore.appDirectory.value;

    // Read and re-encrypt vault data with the sync key material
    String encVault;
    if (listEquals(masterKeyMaterial, syncKeyMaterial)) {
      // Same key material — just read the local encrypted file directly
      final encFile = File('${directory.path}/Paranoid/vault.enc');
      encVault = await encFile.readAsString();
    } else {
      // Different key material — decrypt with master key, re-encrypt with sync key
      final encFile = File('${directory.path}/Paranoid/vault.enc');
      final localEncrypted = await encFile.readAsString();
      final plainJson = vault.dec3(localEncrypted, masterKeyMaterial);
      encVault = vault.enc3(plainJson, syncKeyMaterial);
    }

    final templatesJson = jsonEncode({'templates': vault.templateManager.toJson()});
    final tombstonesJson = vault.tombstonesToJson();

    // Encrypt OTP data if entries exist
    String? encOtp;
    if (appStore.otpVault.entries.isNotEmpty) {
      final otpJson = appStore.otpVault.toJson();
      encOtp = vault.enc3(otpJson, syncKeyMaterial);
    }

    final payload = SyncPayload(
      encryptedVault: encVault,
      templatesJson: templatesJson,
      tombstonesJson: tombstonesJson,
      manifest: vault.syncManifest,
      encryptedOtp: encOtp,
    );

    await _backend!.uploadData(payload);
  }

  /// Shows a success snackbar.
  void _showSuccess(String message) {
    showSafeSnackbar(
      title: 'Sync',
      message: message,
      backgroundColor: Colors.green.withValues(alpha: 0.7),
    );
  }

  /// Shows an error snackbar.
  void _showError(String message) {
    showSafeSnackbar(
      title: 'Sync Error',
      message: message,
      backgroundColor: Colors.red.withValues(alpha: 0.7),
      duration: const Duration(seconds: 4),
    );
  }
}
