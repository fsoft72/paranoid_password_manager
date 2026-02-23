import 'dart:io';

import 'package:flutter/services.dart';
import 'package:liwe3/utils/debug.dart';

const _channel = MethodChannel('it.os3.paranoid/signing_info');

/// Returns the SHA-1 fingerprint of the APK signing certificate at runtime.
///
/// Only works on Android. Returns null on other platforms or on error.
final getSigningCertSha1 = () async {
  if (!Platform.isAndroid) return null;

  try {
    final sha1 = await _channel.invokeMethod<String>('getSigningCertSha1');
    zprint('=== SigningInfo: APK SHA-1 = $sha1');
    return sha1;
  } catch (e) {
    zprint('=== SigningInfo: failed to get SHA-1: $e');
    return null;
  }
};
