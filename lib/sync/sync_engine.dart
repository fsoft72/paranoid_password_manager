import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:liwe3/utils/debug.dart';

import '../config/store.dart';
import '../models/data_migration.dart';
import '../models/form_template.dart';
import '../models/sync_manifest.dart';
import '../models/tombstone.dart';
import '../models/vault.dart';
import '../models/vault_entry.dart';
import '../models/workspace.dart';
import '../models/workspace_vault.dart';
import '../otp/otp_entry.dart';
import '../utils.dart';
import 'sync_backend.dart';

export 'sync_backend.dart' show SyncException, SIGN_IN_AGAIN_MESSAGE;

/// Result of a remote manifest check.
enum SyncCheckResult {
  upToDate,
  remoteNewer,
  localNewer,
  firstSync,
}

/// Shown when sync is enabled but no sync password has been set.
const SYNC_PASSWORD_REQUIRED_MESSAGE = 'Set a sync password in Config to resume sync';

/// Shown when the remote would be replaced with a vault that has no entries.
const EMPTY_VAULT_REPLACE_REFUSED_MESSAGE =
    'Drive data was not replaced: this vault is empty. Set the sync password used to write it, or add data first';

/// What to do with the remote when the sync password changed.
enum ReplaceRemoteAction {
  /// Upload local data over the remote (or create it).
  push,

  /// The remote is already under the current password: merge as usual.
  merge,

  /// Refuse: the local vault is empty and would wipe the remote data.
  refuse,
}

/// Decides how to replace the remote after a sync password change.
///
/// A remote readable with the current key is not stale, so it is merged; an
/// unreadable remote is never overwritten by an empty vault.
ReplaceRemoteAction decideReplaceRemote({
  required bool remoteExists,
  required bool remoteReadable,
  required bool localEmpty,
}) {
  if (!remoteExists) return ReplaceRemoteAction.push;
  if (remoteReadable) return ReplaceRemoteAction.merge;
  if (localEmpty) return ReplaceRemoteAction.refuse;
  return ReplaceRemoteAction.push;
}

/// What a sync cycle has to do, decided from the manifests alone.
enum SyncPlan {
  /// Local and remote are the same version: nothing to transfer.
  upToDate,

  /// The remote is still the one this device last synced with (or there is no
  /// remote yet): upload local data without downloading anything.
  pushOnly,

  /// The remote changed: download, merge and upload only if needed.
  merge,
}

/// Picks the cheapest safe plan (same as desktop-rs `plan_sync`).
///
/// [base] is the remote manifest this device last synced with (in memory, so
/// null after a restart): when the remote still equals it, nobody else wrote in
/// the meantime and the local data can be pushed without a merge.
SyncPlan planSync({required SyncManifest local, required SyncManifest? remote, required SyncManifest? base}) {
  if (remote == null) return SyncPlan.pushOnly;
  if (local.sameAs(remote)) return SyncPlan.upToDate;
  if (base != null && base.sameAs(remote)) return SyncPlan.pushOnly;
  return SyncPlan.merge;
}

/// Raised when the vault was locked or the backend replaced during a sync.
class SyncCancelledException implements Exception {
  const SyncCancelledException();
}

/// Decodes the decrypted remote `vault` payload and the remote `templates`
/// payload, migrating format 1 data in memory.
///
/// Throws [SyncException] with [FORMAT_TOO_NEW_MESSAGE] when either payload is
/// newer than [DATA_FORMAT]; other parse errors propagate unchanged.
DecodedPayload decodeRemote(String vaultJson, String templatesJson) {
  try {
    return decodePayload(vaultJson, templatesJson);
  } on DataFormatTooNewException {
    throw const SyncException(FORMAT_TOO_NEW_MESSAGE);
  }
}

/// Orchestrates the sync flow: check for updates, perform merge, upload/download.
///
/// Uses a pluggable [SyncBackend] for actual file transfer.
/// The merge algorithm works at the entry-level using `updated` timestamps
/// (see [mergeEntries]) and [Tombstone] records for deletion propagation.
class SyncEngine {
  SyncBackend? _backend;

  /// Key material of [_syncKeyHash], see [syncKey].
  Uint8List? _syncKey;
  String? _syncKeyHash;

  /// Remote manifest this device last synced with, see [planSync].
  SyncManifest? _base;

  /// Incremented when a running sync must not go on, see [_ensureSession].
  int _session = 0;

  SyncEngine();

  /// Sets the active sync backend.
  void setBackend(SyncBackend backend) {
    _backend = backend;
    _base = null;
    _session++;
  }

  /// Throws [SyncCancelledException] when the vault was locked or the backend
  /// replaced since [session]. Checked after every wait: a lock wipes the sync
  /// key in place, and nothing may be encrypted or saved after that.
  void _ensureSession(int session) {
    if (session != _session) throw const SyncCancelledException();
  }

  /// Key material of the remote copy for [syncPasswordHash].
  ///
  /// Deriving it takes seconds (PBKDF2), so it is kept in memory until
  /// [clearSession] or a new sync password, like the vault key itself.
  Future<Uint8List> syncKey(String syncPasswordHash) async {
    final cached = _syncKey;
    if (cached != null && _syncKeyHash == syncPasswordHash) return cached;

    // Deterministic salt from the sync key so every device derives the same key material.
    final syncSalt = Uint8List.fromList(utf8.encode(syncPasswordHash.substring(0, SALT_LENGTH)));
    final derived = await deriveKeyMaterialAsync(syncPasswordHash, syncSalt);
    _wipeKey();
    _syncKey = derived;
    _syncKeyHash = syncPasswordHash;
    return derived;
  }

  /// Wipes the sync key, forgets the last remote seen and cancels a running
  /// sync. Called on lock.
  void clearSession() {
    _session++;
    _wipeKey();
  }

  /// Wipes the sync key and forgets the last remote seen.
  void _wipeKey() {
    _syncKey?.fillRange(0, _syncKey!.length, 0);
    _syncKey = null;
    _syncKeyHash = null;
    _base = null;
  }

  /// Returns the currently active backend, if any.
  SyncBackend? get backend => _backend;

  // ---------------------------------------------------------------------------
  // Check for updates (background, non-blocking)
  // ---------------------------------------------------------------------------

  /// Checks if a newer version exists on the remote.
  ///
  /// Returns a [SyncCheckResult] indicating the relationship between
  /// local and remote data. Does NOT perform the actual sync. Errors (network,
  /// sign-in...) propagate to the caller, which knows how to report them.
  Future<SyncCheckResult> checkForUpdates() async {
    if (_backend == null) throw const SyncException(SIGN_IN_AGAIN_MESSAGE);
    if (!appStore.syncEnabled.value) return SyncCheckResult.upToDate;

    final remoteManifest = await _backend!.fetchRemoteManifest();

    if (remoteManifest == null) {
      zprint('=== SyncEngine: No remote data found, first sync available');
      return SyncCheckResult.firstSync;
    }

    // Refuse data written by a newer app version (handled by the caller).
    if (isFormatTooNew(remoteManifest)) throw const SyncException(FORMAT_TOO_NEW_MESSAGE);

    final vault = appStore.getVault();
    // The remote files may not belong to the remote manifest.
    if (await vault.uploadInterrupted()) return SyncCheckResult.localNewer;

    final localManifest = vault.syncManifest;
    if (localManifest.sameAs(remoteManifest)) {
      zprint('=== SyncEngine: Already up to date (v${localManifest.version})');
      // Same save on both sides: the next local change needs no merge.
      _base = remoteManifest;
      return SyncCheckResult.upToDate;
    }
    if (localManifest.isOlderThan(remoteManifest)) {
      zprint('=== SyncEngine: Remote is newer (remote v${remoteManifest.version} > local v${localManifest.version})');
      return SyncCheckResult.remoteNewer;
    }
    zprint('=== SyncEngine: Local is newer, push available');
    return SyncCheckResult.localNewer;
  }

  // ---------------------------------------------------------------------------
  // Full sync (user-triggered)
  // ---------------------------------------------------------------------------

  /// Performs the full sync: download remote, merge, re-encrypt, upload merged result.
  ///
  /// Returns true on success, false on failure. Exceptions propagate to the
  /// caller (SyncScheduler) for centralized error handling.
  Future<bool> performSync() async {
    if (_backend == null) throw const SyncException(SIGN_IN_AGAIN_MESSAGE);
    final session = _session;

    final vault = appStore.getVault();

    // The sync key comes only from the sync password, never from the master key:
    // the master key changes with every password change or KDF migration and
    // differs between devices (each has its own salt).
    final syncPasswordHash = appStore.getSyncPasswordHash();
    if (syncPasswordHash.isEmpty) throw const SyncException(SYNC_PASSWORD_REQUIRED_MESSAGE);

    final syncKeyMaterial = await syncKey(syncPasswordHash);
    // The remote may hold our data under an old manifest: look at it and
    // upload again in any case.
    final interrupted = await vault.uploadInterrupted();
    _ensureSession(session);

    // Pick the cheapest plan from the manifests alone. A sync password change
    // always looks at the remote data (see below).
    if (!appStore.syncReplaceRemote.value) {
      final remoteManifest = await _backend!.fetchRemoteManifest();
      _ensureSession(session);
      if (remoteManifest != null && isFormatTooNew(remoteManifest)) {
        throw const SyncException(FORMAT_TOO_NEW_MESSAGE);
      }

      final plan = interrupted && remoteManifest != null
          ? SyncPlan.merge
          : planSync(local: vault.syncManifest, remote: remoteManifest, base: _base);
      zprint('=== SyncEngine: plan ${plan.name}');
      if (plan == SyncPlan.upToDate) {
        _base = remoteManifest;
        return true;
      }
      if (plan == SyncPlan.pushOnly) {
        await _pushLocalData(vault, syncKeyMaterial);
        return true;
      }
    }

    // 1. Try to fetch remote data
    SyncPayload? remotePayload;
    try {
      remotePayload = await _backend!.fetchRemoteData();
    } on Exception catch (e) {
      final msg = e.toString();
      // Only treat "No remote data" / "Incomplete remote data" as first-sync.
      // Any other error (network, auth, etc.) should surface to the caller.
      if (msg.contains('No remote data') || msg.contains('Incomplete remote data')) {
        zprint('=== SyncEngine: No remote data, will push local data. Error: $e');
      } else {
        zprint('=== SyncEngine: fetchRemoteData failed: type=${e.runtimeType}');
        rethrow;
      }
    }
    _ensureSession(session);

    // Never merge with (or overwrite) data written by a newer app version.
    if (remotePayload != null && isFormatTooNew(remotePayload.manifest)) {
      throw const SyncException(FORMAT_TOO_NEW_MESSAGE);
    }

    // The sync password changed: a remote under the old key is replaced.
    if (appStore.syncReplaceRemote.value) {
      final remoteReadable =
          remotePayload != null && await _canDecrypt(vault, remotePayload.encryptedVault, syncKeyMaterial);
      final action = decideReplaceRemote(
        remoteExists: remotePayload != null,
        remoteReadable: remoteReadable,
        localEmpty: vault.entries.isEmpty && appStore.otpVault.entries.isEmpty,
      );
      zprint('=== SyncEngine: sync password changed, replace remote: ${action.name}');
      if (action == ReplaceRemoteAction.refuse) throw const SyncException(EMPTY_VAULT_REPLACE_REFUSED_MESSAGE);
      if (action == ReplaceRemoteAction.push) {
        await _pushLocalData(vault, syncKeyMaterial);
        await appStore.markRemoteReplaced();
        return true;
      }
      await appStore.markRemoteReplaced();
    }

    if (remotePayload == null) {
      // First sync: push local data
      await _pushLocalData(vault, syncKeyMaterial);
      return true;
    }

    // 2. Decrypt remote vault entries (using sync encryption key)
    String remoteEntriesJson;
    try {
      remoteEntriesJson = await vault.dec3Async(remotePayload.encryptedVault, syncKeyMaterial);
    } catch (e) {
      zprint('=== SyncEngine: decrypt remote vault failed: type=${e.runtimeType}');
      throw const SyncException(
        "Remote data can't be decrypted: the sync password differs from the one used to write it. "
        'Use the same sync password on every device.',
      );
    }

    // 3. Decode remote entries and templates together (format 1 is migrated in
    // memory; a newer format throws SyncException before anything is changed).
    final DecodedPayload remote;
    try {
      remote = decodeRemote(remoteEntriesJson, remotePayload.templatesJson);
    } on SyncException {
      rethrow;
    } catch (e) {
      zprint('=== SyncEngine: parse remote vault/templates failed: type=${e.runtimeType}');
      return false;
    }
    final remoteEntries = remote.entries;
    final remoteTemplates = remote.templates;
    if (remote.migrated) zprint('=== SyncEngine: remote data migrated to format $DATA_FORMAT');

    // 4. Parse remote tombstones
    List<Tombstone> remoteTombstones;
    try {
      remoteTombstones = _parseTombstones(remotePayload.tombstonesJson);
    } catch (e) {
      remoteTombstones = [];
    }

    // 4b. Decrypt the optional remote data. Everything that awaits stays above
    // this point: from the local snapshots below to step 8 the code must not
    // yield, or a change made by the user in between would be lost.
    final remoteOtpJson = await _decryptOptional(vault, remotePayload.encryptedOtp, syncKeyMaterial, 'OTP');
    final remoteWsJson = await _decryptOptional(vault, remotePayload.encryptedWorkspaces, syncKeyMaterial, 'workspace');
    _ensureSession(session);

    // 5. Merge entries
    final localEntries = List<VaultEntry>.from(vault.entries);
    final localTombstones = List<Tombstone>.from(vault.tombstones);
    final mergedEntries = mergeEntries(
      localEntries,
      remoteEntries,
      _mergeTombstones(localTombstones, remoteTombstones),
    );

    // 6. Merge templates
    final localTemplates = List<FormTemplate>.from(vault.templates);
    final mergedTemplates = _mergeTemplates(localTemplates, remoteTemplates, localTombstones, remoteTombstones);

    // 7. Merge tombstones (union, deduplicated)
    final mergedTombstones = _mergeTombstones(localTombstones, remoteTombstones);

    // 7b. Merge OTP entries (if remote has OTP data)
    List<OtpEntry>? mergedOtpEntries;
    List<OtpEntry>? remoteOtpEntries;
    if (remoteOtpJson != null) {
      try {
        remoteOtpEntries = _parseOtpEntries(remoteOtpJson);
        final localOtpEntries = List<OtpEntry>.from(appStore.otpVault.entries);
        mergedOtpEntries = _mergeOtpEntries(localOtpEntries, remoteOtpEntries, localTombstones, remoteTombstones);
      } catch (e) {
        zprint('=== SyncEngine: OTP merge failed (non-fatal): $e');
      }
    }

    // 7c. Merge workspaces (if remote has workspace data).
    List<Workspace>? mergedWorkspaces;
    List<Workspace>? remoteWorkspaces;
    if (remoteWsJson != null) {
      try {
        remoteWorkspaces = _parseWorkspaces(remoteWsJson);
        final localWorkspaces = List<Workspace>.from(appStore.workspaceVault.workspaces);
        mergedWorkspaces = _mergeByTimestamp<Workspace>(
          local: localWorkspaces,
          remote: remoteWorkspaces,
          idOf: (w) => w.id,
          timestampOf: (w) => w.lastModified,
          tombstoneType: TOMBSTONE_TYPE_WORKSPACE,
          localTombstones: localTombstones,
          remoteTombstones: remoteTombstones,
        );
      } catch (e) {
        zprint('=== SyncEngine: workspace merge failed (non-fatal): $e');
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

    if (mergedWorkspaces != null) {
      appStore.workspaceVault.replaceAll(mergedWorkspaces);
    }

    // 8b. Tombstone replay for workspaces: strip orphaned IDs from entries.
    final workspaceTombstones =
        mergedTombstones.where((t) => t.type == TOMBSTONE_TYPE_WORKSPACE).map((t) => t.id).toSet();
    for (final id in workspaceTombstones) {
      WorkspaceVault.stripWorkspaceFromEntries(
        vault.entries.map((e) => e.workspaceIds),
        id,
      );
      WorkspaceVault.stripWorkspaceFromEntries(
        appStore.otpVault.entries.map((e) => e.workspaceIds),
        id,
      );
    }

    // 8c. Pure pull: the remote already holds everything we have, so there is
    // nothing to upload. Decided here, before anything awaits, on the same
    // state that is about to be saved. A migrated remote is never "the same":
    // it must be re-uploaded in the current format.
    final sameAsRemote = !interrupted &&
        !remote.migrated &&
        _sameEntries(vault.entries, remoteEntries) &&
        _sameKeys(vault.templates, remoteTemplates, (t) => '${t.id}:${t.lastModified}') &&
        _sameKeys(vault.tombstones, remoteTombstones, (t) => '${t.type}:${t.id}:${t.deletedAt}') &&
        _sameOptional(appStore.otpVault.entries, remotePayload.encryptedOtp, remoteOtpEntries,
            (e) => '${e.id}:${e.lastModified}') &&
        _sameOptional(appStore.workspaceVault.workspaces, remotePayload.encryptedWorkspaces, remoteWorkspaces,
            (w) => '${w.id}:${w.lastModified}');

    // Saved right away: the debounced save of a later change cannot be cancelled
    // by this one, and it bumps the adopted manifest, so it is pushed as usual.
    final saving = vault.saveVault(
      force: true,
      notifySync: false,
      adoptManifest: sameAsRemote ? remotePayload.manifest : null,
    );

    // Reset selection if the active workspace was deleted on another device.
    if (workspaceTombstones.contains(appStore.currentWorkspaceId.value)) {
      await appStore.setCurrentWorkspaceId('');
    }

    // 9. Save locally — skip scheduler notification to avoid recursive sync triggers.
    await saving;
    _ensureSession(session);

    if (sameAsRemote) {
      zprint('=== SyncEngine: pure pull, nothing to upload');
      _base = remotePayload.manifest.copy();
      return true;
    }

    // 10. Push merged data to remote
    await _pushLocalData(vault, syncKeyMaterial);

    return true;
  }

  /// Whether [encrypted] decrypts with [syncKeyMaterial].
  Future<bool> _canDecrypt(Vault vault, String encrypted, Uint8List syncKeyMaterial) async {
    try {
      await vault.dec3Async(encrypted, syncKeyMaterial);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// True when every entry of [merged] is exactly the [remote] copy with the same
  /// id. Comparing only timestamps is not enough: on equal timestamps the local
  /// copy can win the tie-break, and then it must be uploaded so that the other
  /// devices converge.
  bool _sameEntries(List<VaultEntry> merged, List<VaultEntry> remote) {
    if (merged.length != remote.length) return false;
    final byId = {for (final r in remote) r.id: r};
    for (final m in merged) {
      final r = byId[m.id];
      if (r == null) return false;
      if (identical(m, r)) continue;
      if (jsonEncode(m.toJson()) != jsonEncode(r.toJson())) return false;
    }
    return true;
  }

  /// True when [a] and [b] hold the same items, compared by [keyOf].
  bool _sameKeys<T>(Iterable<T> a, Iterable<T> b, String Function(T) keyOf) {
    final ka = a.map(keyOf).toSet();
    final kb = b.map(keyOf).toSet();
    return ka.length == kb.length && ka.containsAll(kb);
  }

  /// [_sameKeys] for an optional remote section: a missing one counts as empty,
  /// one that could not be read ([parsed] null) never counts as the same.
  bool _sameOptional<T>(Iterable<T> local, String? encrypted, List<T>? parsed, String Function(T) keyOf) {
    if (encrypted == null || encrypted.isEmpty) return local.isEmpty;
    if (parsed == null) return false;
    return _sameKeys(local, parsed, keyOf);
  }

  /// Decrypts an optional remote section. Null when it is missing or cannot be
  /// decrypted: a broken optional section (named [what] in the log) is not fatal.
  Future<String?> _decryptOptional(Vault vault, String? encrypted, Uint8List syncKeyMaterial, String what) async {
    if (encrypted == null || encrypted.isEmpty) return null;
    try {
      return await vault.dec3Async(encrypted, syncKeyMaterial);
    } catch (e) {
      zprint('=== SyncEngine: $what decrypt failed (non-fatal): $e');
      return null;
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
    final tombstoneById = <String, Tombstone>{
      for (final t in allTombstones)
        if (t.type == tombstoneType) t.id: t,
    };

    final localMap = {for (final e in local) idOf(e): e};
    final remoteMap = {for (final e in remote) idOf(e): e};
    final allIds = {...localMap.keys, ...remoteMap.keys};

    final merged = <T>[];

    for (final id in allIds) {
      final tombstone = tombstoneById[id];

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

  /// Parses workspaces from a JSON string using [WorkspaceVault]'s format.
  List<Workspace> _parseWorkspaces(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['workspaces'] as List<dynamic>? ?? [];
    return list.map((e) => Workspace.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Returns whichever item has the higher timestamp, or null if both are null.
  T? _newest<T>(T? a, T? b, int Function(T) timestampOf) {
    if (a == null) return b;
    if (b == null) return a;
    return timestampOf(a) >= timestampOf(b) ? a : b;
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

  /// Pushes the in-memory data to the remote backend, encrypted with [syncKeyMaterial].
  ///
  /// The manifest is copied first and everything else is read right after,
  /// without awaiting: a save during the upload bumps the local manifest, and
  /// the remote must keep the older one or the next sync would see no change.
  ///
  /// The upload marker of [vault] is set until the backend confirms the whole
  /// upload, so an interrupted one is recognised even after a restart.
  Future<void> _pushLocalData(Vault vault, Uint8List syncKeyMaterial) async {
    final session = _session;
    // Everything uploaded here is written in the current data format.
    vault.syncManifest.format = DATA_FORMAT;
    final manifest = vault.syncManifest.copy();

    final vaultJson = vault.entriesToJSON();
    final templatesJson = vault.templateManager.toPayloadJson();
    final tombstonesJson = vault.tombstonesToJson();
    final otpJson = appStore.otpVault.entries.isNotEmpty ? appStore.otpVault.toJson() : null;
    final wsJson = appStore.workspaceVault.workspaces.isNotEmpty ? appStore.workspaceVault.toJson() : null;

    final encrypted = await Future.wait([
      vault.enc3Async(vaultJson, syncKeyMaterial),
      if (otpJson != null) vault.enc3Async(otpJson, syncKeyMaterial),
      if (wsJson != null) vault.enc3Async(wsJson, syncKeyMaterial),
    ]);
    final encOtp = otpJson != null ? encrypted[1] : null;
    final encWorkspaces = wsJson != null ? encrypted.last : null;

    final payload = SyncPayload(
      encryptedVault: encrypted.first,
      templatesJson: templatesJson,
      tombstonesJson: tombstonesJson,
      manifest: manifest,
      encryptedOtp: encOtp,
      encryptedWorkspaces: encWorkspaces,
    );

    // Locked while encrypting: do not start an upload.
    _ensureSession(session);
    final backend = _backend!;
    await vault.beginUpload();
    await backend.uploadData(payload);
    await vault.finishUpload();
    if (session == _session) _base = manifest;
  }
}
