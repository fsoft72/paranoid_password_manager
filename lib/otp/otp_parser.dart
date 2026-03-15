import 'otp_entry.dart';

/// Parses an `otpauth://totp/...` URI into an [OtpEntry].
///
/// Supports the standard otpauth URI format:
///   otpauth://totp/Label?secret=BASE32&issuer=Name&algorithm=SHA1&digits=6&period=30
///
/// Returns null if the URI is not a valid otpauth TOTP URI.
OtpEntry? parseOtpAuthUri(String uri) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) return null;
  if (parsed.scheme != 'otpauth') return null;
  if (parsed.host.toLowerCase() != 'totp') return null;

  final secret = parsed.queryParameters['secret'];
  if (secret == null || secret.isEmpty) return null;

  // Label is in the path: /Issuer:account or /account
  String serviceName = '';
  String username = '';
  final label = Uri.decodeComponent(parsed.path.replaceFirst('/', ''));

  if (label.contains(':')) {
    final parts = label.split(':');
    serviceName = parts[0].trim();
    username = parts.sublist(1).join(':').trim();
  } else {
    serviceName = label;
  }

  // Issuer param overrides the label prefix
  final issuer = parsed.queryParameters['issuer'];
  if (issuer != null && issuer.isNotEmpty) {
    serviceName = issuer;
  }

  final algorithm = OtpAlgorithm.fromString(parsed.queryParameters['algorithm']);
  final digits = int.tryParse(parsed.queryParameters['digits'] ?? '') ?? 6;
  final period = int.tryParse(parsed.queryParameters['period'] ?? '') ?? 30;

  return OtpEntry(
    serviceName: serviceName,
    username: username,
    secret: secret.toUpperCase(),
    algorithm: algorithm,
    digits: digits,
    period: period,
  );
}

/// Builds an `otpauth://totp/...` URI from an [OtpEntry].
String buildOtpAuthUri(OtpEntry entry) {
  final label = entry.username.isNotEmpty
      ? '${Uri.encodeComponent(entry.serviceName)}:${Uri.encodeComponent(entry.username)}'
      : Uri.encodeComponent(entry.serviceName);

  final params = <String, String>{
    'secret': entry.secret,
    'issuer': entry.serviceName,
    'algorithm': entry.algorithm.toJsonString(),
    'digits': entry.digits.toString(),
    'period': entry.period.toString(),
  };

  final query = params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');

  return 'otpauth://totp/$label?$query';
}
