import 'package:get/get.dart';

import '../utils.dart';

/// A user-defined workspace that groups passwords and 2FA tokens.
///
/// Workspaces are name-only in this iteration (no icon, no color).
/// Persisted in `workspaces.enc` (triple AES-256-GCM).
class Workspace {
  /// Unique workspace identifier (uuid v4). Stable across renames.
  String id;

  /// Reactive display name. Edited in-place to keep references valid.
  RxString name;

  /// Timestamp in ms since epoch; bumped on every mutation for sync merge.
  int lastModified;

  /// Creates a new workspace with a freshly generated id.
  Workspace({required String name})
      : id = generateID(),
        name = name.obs,
        lastModified = DateTime.now().millisecondsSinceEpoch;

  /// Internal constructor for deserialization (preserves id and timestamp).
  Workspace._raw({required this.id, required this.name, required this.lastModified});

  /// Serializes this workspace to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name.value,
      'lastModified': lastModified,
    };
  }

  /// Deserializes a [Workspace] from a JSON map.
  factory Workspace.fromJson(Map<String, dynamic> json) {
    return Workspace._raw(
      id: json['id'] as String,
      name: ((json['name'] as String?) ?? '').obs,
      lastModified: (json['lastModified'] as int?) ?? 0,
    );
  }
}
