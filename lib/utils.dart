/// Crypto utilities barrel.
///
/// The implementation lives under `lib/crypto/`, split by concern:
///   - `crypto/constants.dart` - shared sizes / scheme identifiers
///   - `crypto/kdf.dart`       - PBKDF2 / HKDF key derivation + sync hashing
///   - `crypto/aes.dart`       - AES-SIC and AES-256-GCM primitives
///   - `crypto/legacy.dart`    - deprecated MD5 helpers (delete at 3.0.0 sunset)
///
/// This file re-exports them so existing `import '../utils.dart'` call sites
/// keep working unchanged.
library;

import 'package:uuid/uuid.dart';

export 'crypto/constants.dart';
export 'crypto/kdf.dart';
export 'crypto/aes.dart';
export 'crypto/legacy.dart';

/// Generates a unique ID string using UUID v4.
String generateID() {
  var uuid = const Uuid();
  return uuid.v4();
}
