import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:share_plus/share_plus.dart';

import '../config/env.dart';
import '../config/store.dart';
import '../utils/snackbar_helper.dart';
import 'otp_entry.dart';

/// Imports OTP entries from a 2FAS JSON file.
///
/// Opens a file picker, reads the 2FAS-format JSON, parses `services[]`,
/// and adds non-duplicate entries to the OTP vault.
/// Returns the number of entries imported.
Future<int> import2fasJson() async {
  final XFile? result = await openFile(
    acceptedTypeGroups: [
      const XTypeGroup(label: '2FAS / JSON files', extensions: ['json', '2fas']),
    ],
  );

  if (result == null) return 0;

  try {
    final contents = await result.readAsString();
    final entries = parse2fasJson(contents);

    int imported = 0;
    for (final entry in entries) {
      if (!_isDuplicate(entry)) {
        appStore.otpVault.addEntry(entry, persist: false);
        imported++;
      }
    }

    if (imported > 0) await appStore.otpVault.save();

    zprint('=== OTP import: $imported new entries from ${entries.length} total');
    return imported;
  } catch (e) {
    zprint('=== OTP import error: $e');
    showSafeSnackbar(
      title: 'Import Error',
      message: 'Failed to parse 2FAS JSON: $e',
      backgroundColor: Colors.red.withAlpha(200),
    );
    return 0;
  }
}

/// Exports all OTP entries as a 2FAS-compatible JSON file.
Future<void> export2fasJson() async {
  final entries = appStore.otpVault.entries;
  if (entries.isEmpty) {
    showSafeSnackbar(
      title: 'Export',
      message: 'No tokens to export',
      backgroundColor: Colors.orange.withAlpha(200),
    );
    return;
  }

  final json = build2fasJson(entries);
  final directory = appStore.appDirectory.value;
  final tmpFile = File('${directory.path}/Paranoid/2fa_export.json');
  await tmpFile.writeAsString(json);

  if (!IS_DESKTOP) {
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(tmpFile.path)]));
    } catch (e) {
      zprint('=== OTP export share error: $e');
    }
  } else {
    final location = await getSaveLocation(
      suggestedName: '2fa_export.json',
      acceptedTypeGroups: [
        const XTypeGroup(label: 'JSON files', extensions: ['json']),
      ],
    );
    if (location != null) {
      await tmpFile.copy(location.path);
    }
  }

  await tmpFile.delete();
}

/// Parses a 2FAS JSON string into a list of [OtpEntry] objects.
///
/// Maps 2FAS fields:
///   - `name` / `otp.issuer` → serviceName
///   - `otp.account` / `otp.label` → username
///   - `secret` → secret (base32)
///   - `otp.algorithm` → algorithm (default SHA1)
///   - `otp.digits` → digits (default 6)
///   - `otp.period` → period (default 30)
///   - `order.position` → order
List<OtpEntry> parse2fasJson(String jsonString) {
  final map = jsonDecode(jsonString) as Map<String, dynamic>;
  final services = map['services'] as List<dynamic>? ?? [];

  return services.map((s) {
    final service = s as Map<String, dynamic>;
    final otp = service['otp'] as Map<String, dynamic>? ?? {};
    final order = service['order'] as Map<String, dynamic>? ?? {};

    final serviceName = (otp['issuer'] as String?)?.isNotEmpty == true
        ? otp['issuer'] as String
        : service['name'] as String? ?? '';

    final username = (otp['account'] as String?)?.isNotEmpty == true
        ? otp['account'] as String
        : otp['label'] as String? ?? '';

    return OtpEntry(
      serviceName: serviceName,
      username: username,
      secret: (service['secret'] as String? ?? '').toUpperCase(),
      algorithm: OtpAlgorithm.fromString(otp['algorithm'] as String?),
      digits: otp['digits'] as int? ?? 6,
      period: otp['period'] as int? ?? 30,
      order: order['position'] as int? ?? 0,
    );
  }).toList();
}

/// Builds a 2FAS-compatible JSON string from a list of [OtpEntry] objects.
String build2fasJson(List<OtpEntry> entries) {
  final services = entries.asMap().entries.map((e) {
    final idx = e.key;
    final entry = e.value;
    return {
      'name': entry.serviceName,
      'secret': entry.secret,
      'updatedAt': entry.lastModified,
      'otp': {
        'issuer': entry.serviceName,
        'account': entry.username,
        'label': entry.username,
        'algorithm': entry.algorithm.toJsonString(),
        'digits': entry.digits,
        'period': entry.period,
        'tokenType': 'TOTP',
      },
      'order': {
        'position': entry.order > 0 ? entry.order : idx,
      },
    };
  }).toList();

  return const JsonEncoder.withIndent('  ').convert({
    'schemaVersion': 4,
    'services': services,
    'groups': [],
    'updatedAt': DateTime.now().millisecondsSinceEpoch,
  });
}

/// Returns true if an entry with the same secret and service name already exists.
bool _isDuplicate(OtpEntry entry) {
  return appStore.otpVault.entries.any(
    (e) => e.secret == entry.secret && e.serviceName == entry.serviceName,
  );
}
