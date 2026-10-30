import 'dart:convert';
import 'dart:io';

import '../config/store.dart';
import 'data_migration.dart';

/// Tracks the sync version state: an incrementing version counter, a last-modified
/// UTC timestamp, and the device ID that last performed the save.
class SyncManifest {
  /// Auto-incrementing version counter, starts at 1.
  int version;

  /// Timestamp in ms since epoch UTC of the last saveVault() call.
  int lastModified;

  /// UUID of the device that last wrote this manifest.
  String deviceId;

  /// Data format of the files this manifest describes (`1` when missing).
  int format;

  /// Creates a new SyncManifest.
  SyncManifest({
    this.version = 0,
    this.lastModified = 0,
    this.deviceId = '',
    this.format = 1,
  });

  /// Serializes the manifest to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return {
      'version': version,
      'lastModified': lastModified,
      'deviceId': deviceId,
      'format': format,
    };
  }

  /// Deserializes a manifest from a JSON map.
  factory SyncManifest.fromJson(Map<String, dynamic> json) {
    return SyncManifest(
      version: json['version'] as int? ?? 0,
      lastModified: json['lastModified'] as int? ?? 0,
      deviceId: json['deviceId'] as String? ?? '',
      format: json['format'] as int? ?? 1,
    );
  }

  /// Convenience: parses a JSON string into a SyncManifest.
  factory SyncManifest.fromJsonString(String jsonString) {
    return SyncManifest.fromJson(jsonDecode(jsonString) as Map<String, dynamic>);
  }

  /// Serializes to a JSON string.
  String toJsonString() => jsonEncode(toJson());

  /// Increments the version and updates the lastModified timestamp + deviceId;
  /// the data is always saved in [DATA_FORMAT].
  void bump() {
    version++;
    format = DATA_FORMAT;
    lastModified = DateTime.now().millisecondsSinceEpoch;
    deviceId = appStore.deviceId.value;
  }

  /// Saves the manifest to the local Paranoid directory.
  Future<void> save() async {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/sync_manifest.json.tmp');
    await file.writeAsString(toJsonString());
    await file.rename('${directory.path}/Paranoid/sync_manifest.json');
  }

  /// Loads the manifest from the local Paranoid directory.
  /// Returns a default manifest if the file doesn't exist.
  static Future<SyncManifest> load() async {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/sync_manifest.json');

    if (!await file.exists()) {
      return SyncManifest();
    }

    final json = await file.readAsString();
    return SyncManifest.fromJsonString(json);
  }

  /// An independent copy: [bump] changes a manifest in place.
  SyncManifest copy() =>
      SyncManifest(version: version, lastModified: lastModified, deviceId: deviceId, format: format);

  /// True when both manifests describe the same save (device id included: two
  /// devices can save the same version in the same millisecond).
  bool sameAs(SyncManifest other) =>
      version == other.version &&
      lastModified == other.lastModified &&
      deviceId == other.deviceId &&
      format == other.format;

  /// Returns true if the remote manifest has a newer version than this one.
  bool isOlderThan(SyncManifest remote) {
    if (remote.version > version) return true;
    if (remote.version == version && remote.lastModified > lastModified) return true;
    return false;
  }

  @override
  String toString() =>
      'SyncManifest(version: $version, lastModified: $lastModified, deviceId: $deviceId, format: $format)';
}

/// True when [manifest] describes data written in a format newer than [DATA_FORMAT].
bool isFormatTooNew(SyncManifest manifest) => manifest.format > DATA_FORMAT;
