// ignore_for_file: non_constant_identifier_names

import 'package:otp/otp.dart';

import 'otp_entry.dart';

/// Generates a TOTP code string for the given [entry] at the current time.
///
/// Returns a formatted code string with the appropriate number of digits
/// (e.g. "123 456" for 6-digit codes, "1234 5678" for 8-digit codes).
/// Returns a placeholder string if the secret is invalid base32.
String generateTotp(OtpEntry entry) {
  final secret = _sanitizeBase32(entry.secret);
  if (secret.isEmpty) return '—' * entry.digits;

  final now = DateTime.now().millisecondsSinceEpoch;
  final algo = _mapAlgorithm(entry.algorithm);

  try {
    final code = OTP.generateTOTPCodeString(
      secret,
      now,
      algorithm: algo,
      length: entry.digits,
      interval: entry.period,
      isGoogle: true,
    );

    return _formatCode(code, entry.digits);
  } catch (_) {
    return '—' * entry.digits;
  }
}

/// Regex matching characters outside the base32 alphabet (RFC 4648).
final _INVALID_BASE32 = RegExp(r'[^A-Z2-7]');

/// Sanitizes a secret string for base32 decoding.
///
/// Uppercases, strips spaces/dashes/padding, and removes any characters
/// outside the base32 alphabet. Returns empty string if nothing valid remains.
String _sanitizeBase32(String secret) {
  return secret.toUpperCase().replaceAll(RegExp(r'[\s\-=]'), '').replaceAll(_INVALID_BASE32, '');
}

/// Returns the number of seconds remaining in the current TOTP period.
int secondsRemaining(int period) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return period - (now % period);
}

/// Formats a numeric code string with a space in the middle for readability.
String _formatCode(String code, int digits) {
  if (code.length <= 4) return code;
  final mid = code.length ~/ 2;
  return '${code.substring(0, mid)} ${code.substring(mid)}';
}

/// Maps [OtpAlgorithm] to the `otp` package's [Algorithm] enum.
Algorithm _mapAlgorithm(OtpAlgorithm algo) {
  switch (algo) {
    case OtpAlgorithm.sha256:
      return Algorithm.SHA256;
    case OtpAlgorithm.sha512:
      return Algorithm.SHA512;
    case OtpAlgorithm.sha1:
      return Algorithm.SHA1;
  }
}
