import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Android options for the app's primary secure-storage file.
///
/// Every general-purpose secure-storage instance (settings, cached derived key,
/// sync config/tokens) MUST use this single configuration so they all read and
/// write the same file with the same backend.
///
/// History / why this exists: earlier versions used the default options (and
/// thus the default file name) for the main store, while a second instance
/// wrote to that SAME default Android file with `encryptedSharedPreferences:
/// true`. Two different backends on one file poisons it - writes succeed
/// in-session (served from the in-memory cache) but every key reads back null
/// after a cold start. Using a dedicated [sharedPreferencesName] with one
/// consistent backend fixes it. The fast-unlock blob lives in its own separate
/// file (see `_fastUnlockStorage`).
const AndroidOptions kSecureAndroidOptions = AndroidOptions(
  encryptedSharedPreferences: true,
  sharedPreferencesName: 'paranoid_secure',
);
