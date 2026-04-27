import 'package:get/get.dart';

import '../utils.dart';

/// Supported TOTP hash algorithms.
enum OtpAlgorithm {
  sha1,
  sha256,
  sha512;

  /// Parses a string like "SHA1", "SHA256", "SHA512" into an [OtpAlgorithm].
  static OtpAlgorithm fromString(String? value) {
    switch (value?.toUpperCase()) {
      case 'SHA256':
        return OtpAlgorithm.sha256;
      case 'SHA512':
        return OtpAlgorithm.sha512;
      default:
        return OtpAlgorithm.sha1;
    }
  }

  /// Returns the uppercase string representation (e.g. "SHA1").
  String toJsonString() => name.toUpperCase();
}

/// A single OTP token entry stored in the OTP vault.
class OtpEntry {
  late String id;
  late String serviceName;
  late String username;
  late String secret;
  late OtpAlgorithm algorithm;
  late int digits;
  late int period;
  String? icon;
  String? iconColor;
  int order;
  int lastModified;

  /// Workspace IDs this entry belongs to. Empty list = unassigned.
  final RxList<String> workspaceIds = <String>[].obs;

  OtpEntry({
    required this.serviceName,
    this.username = '',
    required this.secret,
    this.algorithm = OtpAlgorithm.sha1,
    this.digits = 6,
    this.period = 30,
    this.icon,
    this.iconColor,
    this.order = 0,
    this.lastModified = 0,
  }) {
    id = generateID();
    if (lastModified == 0) {
      lastModified = DateTime.now().millisecondsSinceEpoch;
    }
  }

  /// Serializes this entry to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'serviceName': serviceName,
      'username': username,
      'secret': secret,
      'algorithm': algorithm.toJsonString(),
      'digits': digits,
      'period': period,
      'icon': icon,
      'iconColor': iconColor,
      'order': order,
      'lastModified': lastModified,
      'workspaceIds': workspaceIds.toList(),
    };
  }

  /// Deserializes an [OtpEntry] from a JSON map.
  factory OtpEntry.fromJson(Map<String, dynamic> json) {
    final entry = OtpEntry(
      serviceName: json['serviceName'] as String? ?? '',
      username: json['username'] as String? ?? '',
      secret: json['secret'] as String? ?? '',
      algorithm: OtpAlgorithm.fromString(json['algorithm'] as String?),
      digits: json['digits'] as int? ?? 6,
      period: json['period'] as int? ?? 30,
      icon: json['icon'] as String?,
      iconColor: json['iconColor'] as String?,
      order: json['order'] as int? ?? 0,
      lastModified: json['lastModified'] as int? ?? 0,
    );
    entry.id = json['id'] as String? ?? generateID();
    final wsList = json['workspaceIds'];
    if (wsList is List) {
      entry.workspaceIds.assignAll(wsList.cast<String>());
    }
    return entry;
  }

  /// Returns true if [query] matches the service name or username (case-insensitive).
  bool match(String query) {
    query = query.trim().toLowerCase();
    if (serviceName.toLowerCase().contains(query)) return true;
    if (username.toLowerCase().contains(query)) return true;
    return false;
  }

  /// Sets the icon and optional color.
  void setIcon(String? iconName, [String? color]) {
    icon = iconName;
    iconColor = color;
  }
}
