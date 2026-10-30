// ignore_for_file: constant_identifier_names

import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart' as auth_io;
import 'package:http/http.dart' as http;
import 'package:liwe3/utils/debug.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../config/secure_storage_options.dart';
import '../models/sync_manifest.dart';
import 'sync_backend.dart';

/// Google Drive scope for app-specific data.
const _DRIVE_SCOPE = 'https://www.googleapis.com/auth/drive.file';

/// File names stored in Google Drive.
const _MANIFEST_FILE = 'sync_manifest.json';
const _VAULT_FILE = 'vault.enc';
const _TEMPLATES_FILE = 'templates.json';
const _TOMBSTONES_FILE = 'tombstones.json';
const _OTP_FILE = 'otp.enc';
const _WORKSPACES_FILE = 'workspaces.enc';

/// Secure storage key for persisted desktop OAuth credentials.
const _CREDENTIALS_STORAGE_KEY = 'google_drive_credentials';

/// Uploads the files of [payload] with [upload] in a safe order.
///
/// The vault goes first, on its own: an interrupted upload can then only leave
/// a new vault next to old templates, which decodes fine (each payload is
/// migrated by its own format), while an old vault next to new templates would
/// relabel every migrated value as `Field N`. The other data files follow in
/// parallel and the manifest goes last, so a reader never sees a new manifest
/// with old data.
Future<void> uploadPayloadInOrder(
  SyncPayload payload,
  Future<void> Function(String name, String content) upload,
) async {
  await upload(_VAULT_FILE, payload.encryptedVault);
  await Future.wait([
    upload(_TEMPLATES_FILE, payload.templatesJson),
    upload(_TOMBSTONES_FILE, payload.tombstonesJson),
    if (payload.encryptedOtp != null) upload(_OTP_FILE, payload.encryptedOtp!),
    if (payload.encryptedWorkspaces != null) upload(_WORKSPACES_FILE, payload.encryptedWorkspaces!),
  ]);
  await upload(_MANIFEST_FILE, payload.manifest.toJsonString());
}

/// Implements [SyncBackend] using Google Drive as the remote storage.
///
/// On mobile (Android/iOS) uses [google_sign_in] for OAuth2 authentication.
/// On desktop (Linux/Windows/macOS) uses [googleapis_auth] with a browser-based
/// OAuth2 consent flow (local redirect server).
///
/// Files are stored in a user-configurable folder
/// (default: "ParanoidPasswordManager").
class GoogleDriveBackend implements SyncBackend {
  // --- Mobile auth ---
  GoogleSignIn? _googleSignIn;
  GoogleSignInAccount? _account;

  // --- Desktop auth ---
  auth_io.AutoRefreshingAuthClient? _desktopClient;
  String? _clientId;
  String? _clientSecret;

  // --- Shared ---
  drive.DriveApi? _driveApi;
  String _remoteFolderName = 'ParanoidPasswordManager';
  String? _folderId;

  /// Drive id of every file in the folder, by name, as of the last listing.
  /// Drive keeps the id when a file is updated, so uploads can reuse it; each
  /// sync cycle lists again, so files changed by other devices are seen.
  Map<String, String>? _fileIds;

  // Must use the same dedicated file/backend as the rest of the app so the
  // persisted OAuth credentials survive cold starts (see [kSecureAndroidOptions]).
  final FlutterSecureStorage _secureStorage =
      const FlutterSecureStorage(aOptions: kSecureAndroidOptions);

  @override
  String get backendName => 'Google Drive';

  @override
  bool get isAuthenticated => IS_DESKTOP ? _desktopClient != null : _account != null;

  /// Initializes the Google Drive backend.
  ///
  /// Config keys:
  ///   - `remotePath`: folder name in Google Drive (default: "ParanoidPasswordManager")
  ///   - `clientId`: OAuth2 Client ID (required for desktop)
  ///   - `clientSecret`: OAuth2 Client Secret (required for desktop)
  @override
  Future<void> initialize(Map<String, String> config) async {
    _remoteFolderName = config['remotePath'] ?? 'ParanoidPasswordManager';
    _clientId = config['clientId'];
    _clientSecret = config['clientSecret'];

    zprint('=== GoogleDriveBackend initialize: remotePath=$_remoteFolderName isDesktop=$IS_DESKTOP');

    if (IS_DESKTOP) {
      await _tryRestoreDesktopCredentials();
    } else {
      _googleSignIn = GoogleSignIn(scopes: [_DRIVE_SCOPE]);
      zprint('=== GoogleDriveBackend initialize: attempting signInSilently...');
      try {
        _account = await _googleSignIn!.signInSilently();
        zprint(
            '=== GoogleDriveBackend initialize: signInSilently result=${_account != null ? '(authenticated)' : 'null'}');
      } catch (e) {
        zprint('=== GoogleDriveBackend initialize: signInSilently error: type=${e.runtimeType}');
      }
      if (_account != null) {
        await _initDriveApiMobile();
      }
    }
  }

  /// Triggers the interactive sign-in flow (platform-aware).
  /// Returns true if sign-in succeeded.
  Future<bool> signIn() async {
    if (IS_DESKTOP) return _signInDesktop();
    return _signInMobile();
  }

  @override
  Future<void> disconnect() async {
    if (IS_DESKTOP) {
      _desktopClient?.close();
      _desktopClient = null;
      await _secureStorage.delete(key: _CREDENTIALS_STORAGE_KEY);
    } else {
      await _googleSignIn?.signOut();
      _account = null;
    }
    _driveApi = null;
    _folderId = null;
    _fileIds = null;
  }

  /// Uses [api] and the folder [folderId] without signing in.
  @visibleForTesting
  void useApiForTesting(drive.DriveApi api, String folderId) {
    _driveApi = api;
    _folderId = folderId;
  }

  @override
  Future<bool> testConnection() async {
    if (!isAuthenticated) return false;

    try {
      await _ensureFolder();
      return true;
    } catch (e) {
      zprint('=== GoogleDriveBackend testConnection error: $e');
      return false;
    }
  }

  @override
  Future<SyncManifest?> fetchRemoteManifest() async {
    _ensureAuth();
    await _ensureFolder();

    final fileId = (await _listFiles())[_MANIFEST_FILE];
    if (fileId == null) return null;

    final content = await _downloadFileContent(fileId);
    return SyncManifest.fromJsonString(content);
  }

  @override
  Future<SyncPayload> fetchRemoteData() async {
    _ensureAuth();
    await _ensureFolder();

    final fileIds = await _listFiles();
    final manifestId = fileIds[_MANIFEST_FILE];
    final vaultId = fileIds[_VAULT_FILE];
    final templatesId = fileIds[_TEMPLATES_FILE];
    final tombstonesId = fileIds[_TOMBSTONES_FILE];
    final otpId = fileIds[_OTP_FILE];
    final workspacesId = fileIds[_WORKSPACES_FILE];

    if (manifestId == null) {
      throw Exception('No remote data found');
    }
    if (vaultId == null || templatesId == null) {
      throw Exception('Incomplete remote data (missing vault or templates)');
    }

    final downloads = await Future.wait([
      _downloadFileContent(manifestId),
      _downloadFileContent(vaultId),
      _downloadFileContent(templatesId),
      tombstonesId != null ? _downloadFileContent(tombstonesId) : Future.value('{"tombstones":[]}'),
      otpId != null ? _downloadFileContent(otpId) : Future.value(''),
      workspacesId != null ? _downloadFileContent(workspacesId) : Future.value(''),
    ]);
    final manifest = SyncManifest.fromJsonString(downloads[0]);
    final encryptedVault = downloads[1];
    final templatesJson = downloads[2];
    final tombstonesJson = downloads[3];
    final encryptedOtp = downloads[4].isNotEmpty ? downloads[4] : null;
    final encryptedWorkspaces = downloads[5].isNotEmpty ? downloads[5] : null;

    return SyncPayload(
      encryptedVault: encryptedVault,
      templatesJson: templatesJson,
      tombstonesJson: tombstonesJson,
      manifest: manifest,
      encryptedOtp: encryptedOtp,
      encryptedWorkspaces: encryptedWorkspaces,
    );
  }

  @override
  Future<void> uploadData(SyncPayload payload) async {
    _ensureAuth();
    await _ensureFolder();
    _fileIds ?? await _listFiles();

    await uploadPayloadInOrder(payload, _uploadFile);

    zprint('=== GoogleDriveBackend: Upload complete');
  }

  // ---------------------------------------------------------------------------
  // Mobile auth helpers
  // ---------------------------------------------------------------------------

  /// Stores the last sign-in error message for UI display.
  String? lastSignInError;

  /// Interactive Google Sign-In for mobile platforms.
  Future<bool> _signInMobile() async {
    lastSignInError = null;
    _googleSignIn ??= GoogleSignIn(scopes: [_DRIVE_SCOPE]);

    zprint('=== GoogleDriveBackend _signInMobile: starting sign-in...');
    zprint('=== GoogleDriveBackend _signInMobile: scopes=[$_DRIVE_SCOPE]');

    try {
      _account = await _googleSignIn!.signIn();
      if (_account != null) {
        zprint('=== GoogleDriveBackend _signInMobile: signed in successfully');
        await _initDriveApiMobile();
        return true;
      } else {
        zprint('=== GoogleDriveBackend _signInMobile: signIn returned null (user cancelled)');
        lastSignInError = 'Sign-in was cancelled by the user';
      }
    } catch (e) {
      zprint('=== GoogleDriveBackend signIn (mobile) error: type=${e.runtimeType}');
      lastSignInError = '$e';
    }
    return false;
  }

  /// Builds a Drive API client from the mobile [GoogleSignInAccount].
  ///
  /// Uses a client that refreshes auth headers on every request to avoid
  /// stale token issues on Android.
  Future<void> _initDriveApiMobile() async {
    final client = _GoogleAuthClient(_account!);
    _driveApi = drive.DriveApi(client);
  }

  // ---------------------------------------------------------------------------
  // Desktop auth helpers
  // ---------------------------------------------------------------------------

  /// Interactive OAuth2 flow for desktop: opens the browser for consent,
  /// catches the redirect on a temporary local HTTP server.
  Future<bool> _signInDesktop() async {
    lastSignInError = null;

    if (_clientId == null || _clientSecret == null || _clientId!.isEmpty || _clientSecret!.isEmpty) {
      zprint('=== GoogleDriveBackend: Client ID / Secret not configured');
      lastSignInError = 'Client ID / Secret not configured';
      return false;
    }

    try {
      final clientId = auth_io.ClientId(_clientId!, _clientSecret!);
      final client = await auth_io.clientViaUserConsent(
        clientId,
        [_DRIVE_SCOPE],
        (url) {
          // Force consent prompt so Google always returns a refresh token.
          final promptUrl = url.contains('?') ? '$url&prompt=consent' : '$url?prompt=consent';
          zprint('=== GoogleDriveBackend _signInDesktop: opening auth URL');
          launchUrl(Uri.parse(promptUrl));
        },
      );

      _desktopClient = client;
      _driveApi = drive.DriveApi(client);

      // Persist credentials for next session.
      await _saveDesktopCredentials(client.credentials);
      zprint('=== GoogleDriveBackend _signInDesktop: sign-in succeeded');

      return true;
    } catch (e) {
      zprint('=== GoogleDriveBackend signIn (desktop) error: type=${e.runtimeType}');
      lastSignInError = '$e';
      return false;
    }
  }

  /// Tries to restore previously persisted desktop OAuth credentials.
  Future<void> _tryRestoreDesktopCredentials() async {
    if (_clientId == null || _clientSecret == null || _clientId!.isEmpty || _clientSecret!.isEmpty) return;

    final stored = await _secureStorage.read(key: _CREDENTIALS_STORAGE_KEY);
    if (stored == null) return;

    try {
      final creds = _credentialsFromJson(stored);
      final clientId = auth_io.ClientId(_clientId!, _clientSecret!);
      final client = auth_io.autoRefreshingClient(
        clientId,
        creds,
        http.Client(),
      );

      _desktopClient = client;
      _driveApi = drive.DriveApi(client);
      zprint('=== GoogleDriveBackend: Restored desktop credentials');
    } catch (e) {
      zprint('=== GoogleDriveBackend: Failed to restore credentials: $e');
      await _secureStorage.delete(key: _CREDENTIALS_STORAGE_KEY);
    }
  }

  /// Saves [AccessCredentials] as JSON to secure storage.
  Future<void> _saveDesktopCredentials(auth_io.AccessCredentials creds) async {
    final json = jsonEncode({
      'accessToken': {
        'data': creds.accessToken.data,
        'type': creds.accessToken.type,
        'expiry': creds.accessToken.expiry.toIso8601String(),
      },
      'refreshToken': creds.refreshToken,
      'scopes': creds.scopes,
    });
    await _secureStorage.write(key: _CREDENTIALS_STORAGE_KEY, value: json);
  }

  /// Deserializes [AccessCredentials] from a JSON string.
  auth_io.AccessCredentials _credentialsFromJson(String jsonStr) {
    final map = jsonDecode(jsonStr) as Map<String, dynamic>;
    final atMap = map['accessToken'] as Map<String, dynamic>;
    return auth_io.AccessCredentials(
      auth_io.AccessToken(
        atMap['type'] as String,
        atMap['data'] as String,
        DateTime.parse(atMap['expiry'] as String).toUtc(),
      ),
      map['refreshToken'] as String?,
      List<String>.from(map['scopes'] as List),
    );
  }

  // ---------------------------------------------------------------------------
  // Shared private helpers
  // ---------------------------------------------------------------------------

  /// Throws if not authenticated.
  void _ensureAuth() {
    if (_driveApi == null) {
      throw Exception('Not authenticated with Google Drive');
    }
  }

  /// Escapes a string for safe inclusion in a Drive API query value.
  ///
  /// Drive's query language uses single quotes to delimit string literals,
  /// so any literal `\` or `'` inside the value must be backslash-escaped to
  /// avoid breaking the query (or worse, altering its semantics).
  String _escapeQueryValue(String value) {
    return value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
  }

  /// Finds or creates the app folder in Google Drive.
  Future<void> _ensureFolder() async {
    if (_folderId != null) return;

    final escapedName = _escapeQueryValue(_remoteFolderName);
    final query = "name = '$escapedName' and mimeType = 'application/vnd.google-apps.folder' and trashed = false";
    final result = await _driveApi!.files.list(q: query, spaces: 'drive');

    if (result.files != null && result.files!.isNotEmpty) {
      _folderId = result.files!.first.id;
      return;
    }

    final folderMetadata = drive.File()
      ..name = _remoteFolderName
      ..mimeType = 'application/vnd.google-apps.folder';

    final folder = await _driveApi!.files.create(folderMetadata);
    _folderId = folder.id;
    zprint('=== GoogleDriveBackend: Created folder "$_remoteFolderName" (id: $_folderId)');
  }

  /// Lists the app folder in one request and remembers the ids in [_fileIds].
  Future<Map<String, String>> _listFiles() async {
    final escapedFolderId = _escapeQueryValue(_folderId!);
    final result = await _driveApi!.files.list(
      q: "'$escapedFolderId' in parents and trashed = false",
      spaces: 'drive',
      $fields: 'files(id,name)',
    );

    final ids = <String, String>{};
    for (final file in result.files ?? const <drive.File>[]) {
      final name = file.name;
      final id = file.id;
      if (name != null && id != null) ids.putIfAbsent(name, () => id);
    }
    _fileIds = ids;
    return ids;
  }

  /// Downloads the text content of a file by its ID.
  ///
  /// Trims the result to remove any extraneous whitespace or BOM artifacts.
  Future<String> _downloadFileContent(String fileId) async {
    final media = await _driveApi!.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;

    final bytes = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes()).trim();
  }

  /// Uploads (or updates) a text file in the app folder.
  Future<void> _uploadFile(String fileName, String content) async {
    final bytes = utf8.encode(content);
    final media = drive.Media(Stream.value(bytes), bytes.length);

    final existingId = _fileIds?[fileName];

    if (existingId != null) {
      await _driveApi!.files.update(
        drive.File()..name = fileName,
        existingId,
        uploadMedia: media,
      );
    } else {
      final fileMetadata = drive.File()
        ..name = fileName
        ..parents = [_folderId!];

      final created = await _driveApi!.files.create(
        fileMetadata,
        uploadMedia: media,
      );
      final id = created.id;
      if (id != null) _fileIds?[fileName] = id;
    }
  }
}

/// A simple HTTP client wrapper that injects Google auth headers (mobile only).
///
/// Fetches fresh auth headers on every request to avoid stale token issues.
class _GoogleAuthClient extends http.BaseClient {
  final GoogleSignInAccount _account;
  final http.Client _inner = http.Client();

  _GoogleAuthClient(this._account);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final headers = await _account.authHeaders;
    request.headers.addAll(headers);
    return _inner.send(request);
  }
}
