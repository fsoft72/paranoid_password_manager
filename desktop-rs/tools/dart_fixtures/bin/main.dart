import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dart_fixtures/paranoid_crypto.dart';
import 'package:otp/otp.dart';

const password = 'correct horse battery staple ☕';
const backupPassword = 'backup-pässword-1';
const syncPassword = 'sync secret';

String hex(List<int> b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

void gen(String out) {
  Directory(out).createSync(recursive: true);
  final salt = randomBytes(SALT_LENGTH);
  final km = deriveV2(password, salt, PBKDF2_ITERATIONS);

  final templates = {
    'templates': [
      {
        'id': 'website', 'name': 'website',
        'fields': [
          {'id': 'f1', 'name': 'name', 'type': 'text', 'sensitive': false, 'url': false, 'required': false},
          {'id': 'f2', 'name': 'url', 'type': 'url', 'sensitive': false, 'url': false, 'required': false},
          {'id': 'f3', 'name': 'username', 'type': 'text', 'sensitive': false, 'url': false, 'required': false},
          {'id': 'f4', 'name': 'password', 'type': 'text', 'sensitive': true, 'url': false, 'required': true},
        ],
        'icon': 'web', 'iconColor': '#3E6AE6', 'preferred': true, 'lastModified': 1700000000000,
      },
      {
        'id': 'email', 'name': 'email',
        'fields': [
          {'id': 'g1', 'name': 'email', 'type': 'text', 'sensitive': false, 'url': false, 'required': false},
          {'id': 'g2', 'name': 'imap_port', 'type': 'number', 'sensitive': false, 'url': false, 'required': false},
        ],
        'icon': null, 'iconColor': null, 'preferred': false, 'lastModified': 1700000001000,
      },
    ],
  };
  final vault = {
    'entries': [
      {
        'id': '11111111-1111-4111-8111-111111111111',
        'title': 'Zürich Bank ☕',
        'values': {'f1': 'Bank', 'f2': 'https://bank.example', 'f3': 'user@x.ch', 'f4': 'p@ss"w\\ord\n€', 'cf1': 'custom'},
        'idTemplate': 'website',
        'customFields': [
          {'id': 'cf1', 'name': 'pin', 'type': 'text', 'sensitive': true, 'url': false, 'required': false}
        ],
        'icon': 'bank', 'iconColor': '#FF0000', 'lastModified': 1700000002000,
        'workspaceIds': ['22222222-2222-4222-8222-222222222222'],
      },
      {
        'id': '33333333-3333-4333-8333-333333333333',
        'title': 'Mail', 'values': {'g1': 'me@mail.test', 'g2': '993'},
        'idTemplate': 'email', 'customFields': [], 'icon': null, 'iconColor': null,
        'lastModified': 1700000003000, 'workspaceIds': [],
      },
    ],
  };
  final otpJson = {
    'otpEntries': [
      {
        'id': '44444444-4444-4444-8444-444444444444', 'serviceName': 'GitHub', 'username': 'octo',
        'secret': 'JBSWY3DPEHPK3PXP', 'algorithm': 'SHA1', 'digits': 6, 'period': 30,
        'icon': null, 'iconColor': null, 'order': 0, 'lastModified': 1700000004000, 'workspaceIds': [],
      },
      {
        'id': '55555555-5555-4555-8555-555555555555', 'serviceName': 'Bank', 'username': '',
        'secret': 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', 'algorithm': 'SHA256', 'digits': 8, 'period': 60,
        'icon': 'bank', 'iconColor': '#00FF00', 'order': 1, 'lastModified': 1700000005000,
        'workspaceIds': ['22222222-2222-4222-8222-222222222222'],
      },
    ],
  };
  final workspaces = {
    'version': 1,
    'workspaces': [
      {'id': '22222222-2222-4222-8222-222222222222', 'name': 'Work', 'lastModified': 1700000006000}
    ],
  };
  final tombstones = {
    'tombstones': [
      {'id': '66666666-6666-4666-8666-666666666666', 'type': 'entry', 'deletedAt': 1700000007000},
      {'id': '77777777-7777-4777-8777-777777777777', 'type': 'workspace', 'deletedAt': 1700000008000},
    ],
  };
  final manifest = {'version': 7, 'lastModified': 1700000009000, 'deviceId': 'dev-fixture'};

  final plain = {
    'templates.json': templates, 'vault.json': vault, 'otp.json': otpJson,
    'workspaces.json': workspaces, 'tombstones.json': tombstones,
  };
  final enc = {
    'templates.enc': 'templates.json', 'vault.enc': 'vault.json', 'otp.enc': 'otp.json',
    'workspaces.enc': 'workspaces.json', 'tombstones.enc': 'tombstones.json',
  };
  plain.forEach((n, v) => File('$out/$n').writeAsStringSync(jsonEncode(v)));
  enc.forEach((n, src) => File('$out/$n').writeAsStringSync(enc3(jsonEncode(plain[src]), km)));
  File('$out/sync_manifest.json').writeAsStringSync(jsonEncode(manifest));
  File('$out/vault.meta').writeAsStringSync(jsonEncode({
    'version': '2.0.1', 'dt': 1700000010000, 'enc': mkEncCheck(km), 'format': 4,
    'salt': base64.encode(salt), 'iterations': PBKDF2_ITERATIONS, 'kdf': KDF_PBKDF2_HKDF,
  }));

  // Backups (zip + xzip)
  final archive = Archive();
  for (final n in ['vault.json', 'templates.json', 'otp.json', 'workspaces.json']) {
    final bytes = utf8.encode(jsonEncode(plain[n]));
    archive.addFile(ArchiveFile(n, bytes.length, bytes));
  }
  final zipBytes = ZipEncoder().encode(archive)!;
  File('$out/backup.zip').writeAsBytesSync(zipBytes);
  final bsalt = randomBytes(SALT_LENGTH);
  final bkm = deriveKeyMaterial(backupPassword, bsalt);
  File('$out/backup.xzip').writeAsBytesSync([...bsalt, ...encBytes3(zipBytes, bkm)]);

  // Sync key vectors
  final syncHash = hashSyncPassword(syncPassword);
  final skm = syncKeyMaterial(syncHash);
  File('$out/sync_vault.enc').writeAsStringSync(enc3(jsonEncode(vault), skm));

  // TOTP vectors at fixed time
  const t = 1700000000000;
  final totp = <String, String>{};
  for (final (algo, name) in [(Algorithm.SHA1, 'SHA1'), (Algorithm.SHA256, 'SHA256'), (Algorithm.SHA512, 'SHA512')]) {
    totp['$name/6/30'] = OTP.generateTOTPCodeString('JBSWY3DPEHPK3PXP', t,
        algorithm: algo, length: 6, interval: 30, isGoogle: true);
    totp['$name/8/60'] = OTP.generateTOTPCodeString('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', t,
        algorithm: algo, length: 8, interval: 60, isGoogle: true);
  }

  File('$out/expected.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
    'password': password,
    'backupPassword': backupPassword,
    'syncPassword': syncPassword,
    'iterations': PBKDF2_ITERATIONS,
    'derivedKeyHex': hex(km),
    'syncHash': syncHash,
    'syncKeyHex': hex(skm),
    'hkdfVector': {
      'prkHex': hex(Uint8List.fromList(List.generate(32, (i) => i))),
      'okmHex': hex(hkdfExpand(Uint8List.fromList(List.generate(32, (i) => i)), utf8.encode(HKDF_INFO), 96)),
    },
    'totpTimeMs': t,
    'totp': totp,
  }));
  stdout.writeln('fixtures written to $out');
}

/// Opens a vault directory (e.g. produced by the Rust port) with the exact Dart crypto.
void verify(String dir, String pwd) {
  final meta = jsonDecode(File('$dir/vault.meta').readAsStringSync()) as Map<String, dynamic>;
  if (meta['format'] != 4) throw 'unsupported format ${meta['format']}';
  final salt = Uint8List.fromList(base64.decode(meta['salt']));
  final iters = meta['iterations'] as int;
  final km = meta['kdf'] == KDF_PBKDF2_HKDF
      ? deriveV2(pwd, salt, iters)
      : deriveKeyMaterial(pwd, salt, iterations: iters);
  if (!verifyEncCheck(meta['enc'], km)) throw 'wrong password / bad check token';
  final out = <String, dynamic>{};
  for (final n in ['vault.enc', 'templates.enc', 'otp.enc', 'workspaces.enc', 'tombstones.enc']) {
    final f = File('$dir/$n');
    if (f.existsSync()) out[n] = jsonDecode(dec3(f.readAsStringSync(), km));
  }
  stdout.writeln(jsonEncode(out));
}

/// Opens a .zip/.xzip backup exactly like Vault.backupImport and prints the file names + vault.json.
void verifyBackup(String file, String pwd) {
  var bytes = File(file).readAsBytesSync();
  if (!(bytes[0] == 0x50 && bytes[1] == 0x4b)) {
    final salt = Uint8List.fromList(bytes.sublist(0, SALT_LENGTH));
    final km = deriveKeyMaterial(pwd, salt);
    bytes = Uint8List.fromList(decBytes3(bytes.sublist(SALT_LENGTH), km));
  }
  final zip = ZipDecoder().decodeBytes(bytes);
  final vault = zip.firstWhere((f) => f.name == 'vault.json');
  stdout.writeln(jsonEncode({
    'files': zip.map((f) => f.name).toList(),
    'vault': jsonDecode(utf8.decode(vault.content as List<int>)),
  }));
}

void main(List<String> args) {
  if (args.length >= 3 && args[0] == 'verify-backup') return verifyBackup(args[1], args[2]);
  if (args.length >= 2 && args[0] == 'gen') return gen(args[1]);
  if (args.length >= 3 && args[0] == 'verify') return verify(args[1], args[2]);
  stderr.writeln('usage: gen <outdir> | verify <dir> <password>');
  exit(2);
}
