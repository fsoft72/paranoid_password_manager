import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:liwe3/utils/debug.dart';

import '../config/store.dart';
import 'workspace.dart';
import 'workspace_exceptions.dart';

/// Manages the user's workspaces (named groups for passwords and 2FA tokens).
///
/// Persisted to `workspaces.enc` using the same triple AES-256-GCM scheme as
/// the main vault. Workspace deletions reuse the existing `Vault.tombstones`
/// list with type `'workspace'`.
class WorkspaceVault {
  static const int _formatVersion = 1;

  final RxList<Workspace> _workspaces = <Workspace>[].obs;

  /// Reactive list of workspaces, kept sorted alphabetically (case-insensitive).
  RxList<Workspace> get workspaces => _workspaces;

  /// Returns the workspace with the given [id], or null if not found.
  Workspace? byId(String id) {
    for (final w in _workspaces) {
      if (w.id == id) return w;
    }
    return null;
  }

  /// Returns true when a workspace with [name] already exists (case-insensitive).
  ///
  /// When [excludeId] is provided, that workspace is ignored — useful for
  /// rename validation where the workspace is allowed to keep its own name.
  bool nameExists(String name, {String? excludeId}) {
    final needle = name.trim().toLowerCase();
    for (final w in _workspaces) {
      if (excludeId != null && w.id == excludeId) continue;
      if (w.name.value.toLowerCase() == needle) return true;
    }
    return false;
  }

  /// Creates a new workspace with the given [name].
  ///
  /// Throws [WorkspaceNameInvalidException] if [name] is empty/whitespace-only.
  /// Throws [WorkspaceNameDuplicateException] on case-insensitive collision.
  Workspace create(String name) {
    final trimmed = _validateName(name);
    if (nameExists(trimmed)) {
      throw WorkspaceNameDuplicateException(trimmed);
    }
    final ws = Workspace(name: trimmed);
    _workspaces.add(ws);
    _sort();
    return ws;
  }

  /// Renames the workspace with [id] to [newName].
  ///
  /// Throws [StateError] if [id] is not found.
  /// Throws [WorkspaceNameInvalidException] / [WorkspaceNameDuplicateException]
  /// under the same conditions as [create]; renaming to a case-only variant
  /// of the current name is always allowed.
  void rename(String id, String newName) {
    final trimmed = _validateName(newName);
    if (nameExists(trimmed, excludeId: id)) {
      throw WorkspaceNameDuplicateException(trimmed);
    }
    final ws = byId(id);
    if (ws == null) {
      throw StateError('WorkspaceVault.rename: workspace id "$id" not found');
    }
    ws.name.value = trimmed;
    ws.lastModified = DateTime.now().millisecondsSinceEpoch;
    _sort();
  }

  /// Removes the workspace with [id] from the in-memory list.
  ///
  /// This is the **in-memory** removal only. Cross-vault cleanup (tombstone +
  /// stripping the ID from entries) is done by callers — see
  /// [AppStore.deleteWorkspace] (added in a later task) which orchestrates
  /// the full delete across `Vault`, `OtpVault`, and `tombstones.enc`.
  void removeInMemory(String id) {
    _workspaces.removeWhere((w) => w.id == id);
  }

  /// Replaces the in-memory list with [newWorkspaces] (used by sync merge).
  void replaceAll(List<Workspace> newWorkspaces) {
    _workspaces.clear();
    _workspaces.addAll(newWorkspaces);
    _sort();
  }

  /// Clears in-memory workspaces (called on session lock).
  void clear() {
    _workspaces.clear();
  }

  /// Removes [workspaceId] from each [RxList] in [lists].
  ///
  /// Used during workspace deletion (cross-vault cleanup) and during sync
  /// tombstone replay. Mutates the lists in place.
  static void stripWorkspaceFromEntries(
    Iterable<RxList<String>> lists,
    String workspaceId,
  ) {
    for (final list in lists) {
      list.removeWhere((id) => id == workspaceId);
    }
  }

  // ---------------------------------------------------------------------------
  // JSON serialization
  // ---------------------------------------------------------------------------

  /// Serializes all workspaces to a JSON string.
  String toJson() {
    return jsonEncode({
      'version': _formatVersion,
      'workspaces': _workspaces.map((w) => w.toJson()).toList(),
    });
  }

  /// Replaces in-memory workspaces from a JSON string.
  void fromJson(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['workspaces'] as List<dynamic>? ?? [];

    _workspaces.clear();
    for (final item in list) {
      _workspaces.add(Workspace.fromJson(item as Map<String, dynamic>));
    }
    _sort();
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  /// Saves workspaces to `workspaces.enc` using triple AES-256-GCM.
  ///
  /// When [notifySync] is true (default), notifies the sync scheduler so
  /// workspace changes trigger an auto-push. Pass false when called from
  /// the sync engine to avoid recursive sync triggers.
  Future<void> save({bool notifySync = true}) async {
    final directory = appStore.appDirectory.value;
    final vault = appStore.getVault();
    final plainJson = toJson();
    final encrypted = vault.enc3(plainJson, appStore.getDerivedKeyBytes());

    final paranoidDir = Directory('${directory.path}/Paranoid');
    if (!await paranoidDir.exists()) await paranoidDir.create(recursive: true);

    final tmpFile = File('${directory.path}/Paranoid/workspaces.enc.tmp');
    await tmpFile.writeAsString(encrypted);
    await tmpFile.rename('${directory.path}/Paranoid/workspaces.enc');

    zprint('=== WorkspaceVault: saved ${_workspaces.length} workspaces');

    if (notifySync && appStore.syncEnabled.value) {
      appStore.syncScheduler.notifyLocalChange();
    }
  }

  /// Loads workspaces from `workspaces.enc`.
  ///
  /// Returns silently if the file does not exist (first-run / pre-feature vaults).
  Future<void> load() async {
    final directory = appStore.appDirectory.value;
    final encFile = File('${directory.path}/Paranoid/workspaces.enc');

    if (!await encFile.exists()) {
      _workspaces.clear();
      return;
    }

    try {
      final encrypted = await encFile.readAsString();
      final vault = appStore.getVault();
      final plainJson = vault.dec3(encrypted, appStore.getDerivedKeyBytes());
      fromJson(plainJson);
      zprint('=== WorkspaceVault: loaded ${_workspaces.length} workspaces');
    } catch (e) {
      zprint('=== WorkspaceVault: failed to load workspaces.enc: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  /// Validates and trims a candidate workspace name; throws on empty input.
  String _validateName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw WorkspaceNameInvalidException(name);
    }
    return trimmed;
  }

  /// Sorts the in-memory list alphabetically (case-insensitive).
  void _sort() {
    _workspaces.sort((a, b) => a.name.value.toLowerCase().compareTo(b.name.value.toLowerCase()));
  }
}
