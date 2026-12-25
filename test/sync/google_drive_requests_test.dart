import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:paranoid_password_manager/models/sync_manifest.dart';
import 'package:paranoid_password_manager/sync/google_drive_backend.dart';
import 'package:paranoid_password_manager/sync/sync_backend.dart';

/// Drive round trips are the slowest part of a sync: pins how many are used.
void main() {
  late List<http.Request> requests;
  late Map<String, String> remote;
  late GoogleDriveBackend backend;

  /// Extra metadata Drive reports for every stored file.
  late Map<String, Object> metadata;

  int count(bool Function(http.Request) test) => requests.where(test).length;
  bool isList(http.Request r) => r.method == 'GET' && r.url.path == '/drive/v3/files';

  http.Response json(Object body) =>
      http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

  setUp(() {
    requests = [];
    metadata = {};
    remote = {
      'sync_manifest.json': '{"version":3,"lastModified":1,"deviceId":"x","format":2}',
      'vault.enc': 'VAULT è',
      'templates.json': 'TEMPLATES',
    };
    final client = MockClient((request) async {
      requests.add(request);
      if (isList(request)) {
        final found = request.url.queryParameters['q']!.contains('trashed = false');
        expect(found, isTrue, reason: 'trashed files must never be used');
        return json({
          'files': [
            for (final name in remote.keys) {'id': 'id-$name', 'name': name},
          ],
        });
      }
      if (request.method == 'GET' && request.url.queryParameters['alt'] != 'media') {
        return json({'id': request.url.pathSegments.last, ...metadata});
      }
      if (request.method == 'GET') {
        final name = request.url.pathSegments.last.substring(3);
        return http.Response.bytes(utf8.encode('${remote[name]}\n'), 200, headers: {'content-type': 'text/plain'});
      }
      if (request.method == 'POST') {
        return json({'id': 'id-created', 'name': 'created'});
      }
      return json({'id': request.url.pathSegments.last});
    });
    backend = GoogleDriveBackend()..useApiForTesting(drive.DriveApi(client), 'folder');
  });

  test('the manifest check is one listing and one download', () async {
    final manifest = await backend.fetchRemoteManifest();
    expect(manifest!.version, 3);
    expect(requests, hasLength(2));
  });

  test('no manifest yet: null', () async {
    remote.clear();
    expect(await backend.fetchRemoteManifest(), isNull);
  });

  test('downloading everything lists the folder once and decodes UTF-8', () async {
    final payload = await backend.fetchRemoteData();
    expect(payload.encryptedVault, 'VAULT è');
    expect(payload.encryptedOtp, isNull);
    expect(count(isList), 1);
  });

  test('uploads reuse the listing, update known files and create new ones', () async {
    await backend.fetchRemoteManifest();
    requests.clear();

    await backend.uploadData(SyncPayload(
      encryptedVault: 'v',
      templatesJson: 't',
      tombstonesJson: 'x',
      manifest: SyncManifest(),
    ));

    expect(count(isList), 0);
    expect(count((r) => r.method == 'PATCH'), 3);
    expect(count((r) => r.method == 'POST'), 1); // tombstones.json is new
    expect(requests.last.url.path, endsWith('id-sync_manifest.json'));
  });

  test('an upload without a previous listing lists once', () async {
    await backend.uploadData(SyncPayload(
      encryptedVault: 'v',
      templatesJson: 't',
      tombstonesJson: 'x',
      manifest: SyncManifest(),
    ));
    expect(count(isList), 1);
  });

  test('a file created by an upload is updated by the next one', () async {
    final payload = SyncPayload(
      encryptedVault: 'v',
      templatesJson: 't',
      tombstonesJson: 'x',
      manifest: SyncManifest(),
    );
    await backend.uploadData(payload);
    requests.clear();
    await backend.uploadData(payload);
    expect(count((r) => r.method == 'POST'), 0);
    expect(count(isList), 0);
  });

  group('upload verification', () {
    final payload = SyncPayload(
      encryptedVault: 'same',
      templatesJson: 'same',
      tombstonesJson: 'same',
      manifest: SyncManifest(),
    );

    test('content that differs from what was sent is an error', () async {
      metadata = {'sha256Checksum': 'not-the-checksum'};
      await expectLater(backend.uploadData(payload), throwsA(isA<SyncException>()));
    });

    test('a file in the trash is an error', () async {
      metadata = {'trashed': true};
      await expectLater(backend.uploadData(payload), throwsA(isA<SyncException>()));
    });
  });

  test('a folder that lost its files is looked up again', () async {
    remote.clear(); // the cached folder is in the trash: its files are not listed
    expect(await backend.fetchRemoteManifest(), isNull);
    expect(count((r) => isList(r) && r.url.queryParameters['q']!.contains('mimeType')), 1);
  });
}
