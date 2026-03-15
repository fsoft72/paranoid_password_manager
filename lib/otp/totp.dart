import 'package:otp/otp.dart';

import 'otp_entry.dart';

/// Generates a TOTP code string for the given [entry] at the current time.
///
/// Returns a formatted code string with the appropriate number of digits
/// (e.g. "123 456" for 6-digit codes, "1234 5678" for 8-digit codes).
String generateTotp(OtpEntry entry) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final algo = _mapAlgorithm(entry.algorithm);

  final code = OTP.generateTOTPCodeString(
    entry.secret,
    now,
    algorithm: algo,
    length: entry.digits,
    interval: entry.period,
    isGoogle: true,
  );

  return _formatCode(code, entry.digits);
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
