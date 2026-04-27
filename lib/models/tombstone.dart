/// Tombstone type constants to avoid stringly-typed bugs.
const TOMBSTONE_TYPE_ENTRY = 'entry';
const TOMBSTONE_TYPE_TEMPLATE = 'template';
const TOMBSTONE_TYPE_OTP = 'otp';
const TOMBSTONE_TYPE_WORKSPACE = 'workspace';

/// Tracks deleted entries and templates so deletions can be propagated across devices during sync.
class Tombstone {
  /// The ID of the deleted entry or template.
  final String id;

  /// The type of deleted item: 'entry' or 'template'.
  final String type;

  /// Timestamp in ms since epoch when the item was deleted.
  final int deletedAt;

  /// Creates a new tombstone record for a deleted item.
  const Tombstone({
    required this.id,
    required this.type,
    required this.deletedAt,
  });

  /// Serializes the tombstone to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type,
      'deletedAt': deletedAt,
    };
  }

  /// Deserializes a tombstone from a JSON map.
  factory Tombstone.fromJson(Map<String, dynamic> json) {
    return Tombstone(
      id: json['id'] as String,
      type: json['type'] as String,
      deletedAt: json['deletedAt'] as int,
    );
  }

  @override
  String toString() => 'Tombstone(id: $id, type: $type, deletedAt: $deletedAt)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Tombstone && id == other.id && type == other.type;

  @override
  int get hashCode => id.hashCode ^ type.hashCode;
}
