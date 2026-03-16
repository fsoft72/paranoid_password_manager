import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:liwe3/utils/debug.dart';

import '../config/store.dart';
import '../models/tombstone.dart';
import 'otp_entry.dart';

/// Manages the OTP token vault: an encrypted list of [OtpEntry] items.
///
/// Persisted to `otp.enc` using the same triple AES-256-GCM scheme as the
/// main vault. Tombstone support reuses the existing tombstones system with
/// type `'otp'`.
class OtpVault {
  final RxList<OtpEntry> _entries = <OtpEntry>[].obs;

  /// The reactive list of OTP entries.
  RxList<OtpEntry> get entries => _entries;

  /// Adds or updates an OTP entry.
  ///
  /// Set [persist] to false when batch-importing to avoid concurrent saves;
  /// call [save] once after the batch instead.
  void addEntry(OtpEntry entry, {bool persist = true}) {
    entry.lastModified = DateTime.now().millisecondsSinceEpoch;

    final idx = _entries.indexWhere((e) => e.id == entry.id);
    if (idx >= 0) {
      _entries[idx] = entry;
    } else {
      _entries.add(entry);
    }

    if (persist) save();
  }

  /// Deletes an OTP entry by ID and adds a tombstone, then saves.
  void delEntry(OtpEntry entry) {
    _entries.removeWhere((e) => e.id == entry.id);

    final vault = appStore.getVault();
    vault.tombstones.add(Tombstone(
      id: entry.id,
      type: TOMBSTONE_TYPE_OTP,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    ));

    save();
  }

  /// Returns entries matching [query] in service name or username.
  List<OtpEntry> search(String query) {
    if (query.trim().isEmpty) return List.from(_entries);
    return _entries.where((e) => e.match(query)).toList();
  }

  /// Deletes all OTP entries, creating a tombstone for each, then saves.
  void clearAll() {
    final vault = appStore.getVault();
    final now = DateTime.now().millisecondsSinceEpoch;

    for (final entry in _entries) {
      vault.tombstones.add(Tombstone(
        id: entry.id,
        type: TOMBSTONE_TYPE_OTP,
        deletedAt: now,
      ));
    }
    _entries.clear();
    save();
  }

  /// Clears in-memory OTP entries (called on session lock).
  void clear() {
    _entries.clear();
  }

  /// Replaces in-memory entries with [newEntries] (used by sync merge).
  void replaceAll(List<OtpEntry> newEntries) {
    _entries.clear();
    _entries.addAll(newEntries);
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  /// Serializes all entries to a JSON string.
  String toJson() {
    return jsonEncode({
      'otpEntries': _entries.map((e) => e.toJson()).toList(),
    });
  }

  /// Replaces in-memory entries from a JSON string.
  void fromJson(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['otpEntries'] as List<dynamic>? ?? [];

    _entries.clear();
    for (final item in list) {
      _entries.add(OtpEntry.fromJson(item as Map<String, dynamic>));
    }
  }

  /// Saves OTP entries to `otp.enc` using triple AES-256-GCM.
  ///
  /// When [notifySync] is true (default), notifies the sync scheduler so
  /// OTP changes trigger an auto-push. Pass false when called from the
  /// sync engine to avoid recursive sync triggers.
  Future<void> save({bool notifySync = true}) async {
    final directory = appStore.appDirectory.value;
    final vault = appStore.getVault();
    final plainJson = toJson();
    final encrypted = vault.enc3(plainJson, appStore.getDerivedKeyBytes());

    final paranoidDir = Directory('${directory.path}/Paranoid');
    if (!await paranoidDir.exists()) await paranoidDir.create(recursive: true);

    final tmpFile = File('${directory.path}/Paranoid/otp.enc.tmp');
    await tmpFile.writeAsString(encrypted);
    await tmpFile.rename('${directory.path}/Paranoid/otp.enc');

    zprint('=== OtpVault: saved ${_entries.length} entries');

    // Notify the sync scheduler so OTP changes trigger auto-push
    if (notifySync && appStore.syncEnabled.value) {
      appStore.syncScheduler.notifyLocalChange();
    }
  }

  /// Loads OTP entries from `otp.enc`.
  ///
  /// Returns silently if the file does not exist (backward compat with
  /// vaults that predate OTP support).
  Future<void> load() async {
    final directory = appStore.appDirectory.value;
    final encFile = File('${directory.path}/Paranoid/otp.enc');

    if (!await encFile.exists()) return;

    try {
      final encrypted = await encFile.readAsString();
      final vault = appStore.getVault();
      final plainJson = vault.dec3(encrypted, appStore.getDerivedKeyBytes());
      fromJson(plainJson);
      zprint('=== OtpVault: loaded ${_entries.length} entries');
    } catch (e) {
      zprint('=== OtpVault: failed to load otp.enc: $e');
    }
  }
}
