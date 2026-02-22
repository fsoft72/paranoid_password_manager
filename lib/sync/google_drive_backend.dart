// ignore_for_file: constant_identifier_names

import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:liwe3/utils/debug.dart';

import '../models/sync_manifest.dart';
import 'sync_backend.dart';

/// Google Drive scope for app-specific data.
const _DRIVE_SCOPE = 'https://www.googleapis.com/auth/drive.file';

/// File names stored in Google Drive.
const _MANIFEST_FILE = 'sync_manifest.json';
const _VAULT_FILE = 'vault.enc';
const _TEMPLATES_FILE = 'templates.json';
const _TOMBSTONES_FILE = 'tombstones.json';

/// Implements [SyncBackend] using Google Drive as the remote storage.
///
/// Uses [google_sign_in] for OAuth2 authentication and [googleapis] Drive v3
/// API for file upload/download. Files are stored in a user-configurable
/// folder (default: "ParanoidPasswordManager").
class GoogleDriveBackend implements SyncBackend {
  GoogleSignIn? _googleSignIn;
  GoogleSignInAccount? _account;
  drive.DriveApi? _driveApi;
  String _remoteFolderName = 'ParanoidPasswordManager';
  String? _folderId;

  @override
  String get backendName => 'Google Drive';

  @override
  bool get isAuthenticated => _account != null;

  /// Initializes the Google Drive backend.
  /// Config keys:
  ///   - `remotePath`: folder name in Google Drive (default: "ParanoidPasswordManager")
  @override
  Future<void> initialize(Map<String, String> config) async {
    _remoteFolderName = config['remotePath'] ?? 'ParanoidPasswordManager';

    _googleSignIn = GoogleSignIn(
      scopes: [_DRIVE_SCOPE],
    );

    // Try silent sign-in first
    _account = await _googleSignIn!.signInSilently();

    if (_account != null) {
      await _initDriveApi();
    }
  }

  /// Triggers the interactive Google Sign-In flow.
  /// Returns true if sign-in succeeded.
  Future<bool> signIn() async {
    if (_googleSignIn == null) {
      _googleSignIn = GoogleSignIn(
        scopes: [_DRIVE_SCOPE],
      );
    }

    try {
      _account = await _googleSignIn!.signIn();
      if (_account != null) {
        await _initDriveApi();
        return true;
      }
    } catch (e) {
      zprint('=== GoogleDriveBackend signIn error: $e');
    }
    return false;
  }

  @override
  Future<void> disconnect() async {
    await _googleSignIn?.signOut();
    _account = null;
    _driveApi = null;
    _folderId = null;
  }

  @override
  Future<bool> testConnection() async {
    if (!isAuthenticated) return false;

    try {
      // List the app folder — if this succeeds, we're connected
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

    final fileId = await _findFile(_MANIFEST_FILE);
    if (fileId == null) return null;

    final content = await _downloadFileContent(fileId);
    return SyncManifest.fromJsonString(content);
  }

  @override
  Future<SyncPayload> fetchRemoteData() async {
    _ensureAuth();
    await _ensureFolder();

    final manifestId = await _findFile(_MANIFEST_FILE);
    if (manifestId == null) {
      throw Exception('No remote data found');
    }

    final vaultId = await _findFile(_VAULT_FILE);
    final templatesId = await _findFile(_TEMPLATES_FILE);
    final tombstonesId = await _findFile(_TOMBSTONES_FILE);

    if (vaultId == null || templatesId == null) {
      throw Exception('Incomplete remote data (missing vault or templates)');
    }

    final manifest = SyncManifest.fromJsonString(await _downloadFileContent(manifestId));
    final encryptedVault = await _downloadFileContent(vaultId);
    final templatesJson = await _downloadFileContent(templatesId);
    final tombstonesJson = tombstonesId != null
        ? await _downloadFileContent(tombstonesId)
        : '{"tombstones":[]}';

    return SyncPayload(
      encryptedVault: encryptedVault,
      templatesJson: templatesJson,
      tombstonesJson: tombstonesJson,
      manifest: manifest,
    );
  }

  @override
  Future<void> uploadData(SyncPayload payload) async {
    _ensureAuth();
    await _ensureFolder();

    await _uploadFile(_VAULT_FILE, payload.encryptedVault);
    await _uploadFile(_TEMPLATES_FILE, payload.templatesJson);
    await _uploadFile(_TOMBSTONES_FILE, payload.tombstonesJson);
    await _uploadFile(_MANIFEST_FILE, payload.manifest.toJsonString());

    zprint('=== GoogleDriveBackend: Upload complete');
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Initializes the Drive API client from the signed-in account.
  Future<void> _initDriveApi() async {
    final authHeaders = await _account!.authHeaders;
    final client = _GoogleAuthClient(authHeaders);
    _driveApi = drive.DriveApi(client);
  }

  /// Throws if not authenticated.
  void _ensureAuth() {
    if (_driveApi == null || _account == null) {
      throw Exception('Not authenticated with Google Drive');
    }
  }

  /// Finds or creates the app folder in Google Drive.
  Future<void> _ensureFolder() async {
    if (_folderId != null) return;

    // Search for existing folder
    final query = "name = '$_remoteFolderName' and mimeType = 'application/vnd.google-apps.folder' and trashed = false";
    final result = await _driveApi!.files.list(q: query, spaces: 'drive');

    if (result.files != null && result.files!.isNotEmpty) {
      _folderId = result.files!.first.id;
      return;
    }

    // Create the folder
    final folderMetadata = drive.File()
      ..name = _remoteFolderName
      ..mimeType = 'application/vnd.google-apps.folder';

    final folder = await _driveApi!.files.create(folderMetadata);
    _folderId = folder.id;
    zprint('=== GoogleDriveBackend: Created folder "$_remoteFolderName" (id: $_folderId)');
  }

  /// Finds a file by name in the app folder. Returns its ID or null.
  Future<String?> _findFile(String fileName) async {
    final query = "name = '$fileName' and '$_folderId' in parents and trashed = false";
    final result = await _driveApi!.files.list(q: query, spaces: 'drive');

    if (result.files != null && result.files!.isNotEmpty) {
      return result.files!.first.id;
    }
    return null;
  }

  /// Downloads the text content of a file by its ID.
  Future<String> _downloadFileContent(String fileId) async {
    final media = await _driveApi!.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;

    final bytes = <int>[];
    await for (final chunk in media.stream) {
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }

  /// Uploads (or updates) a text file in the app folder.
  Future<void> _uploadFile(String fileName, String content) async {
    final media = drive.Media(
      Stream.value(utf8.encode(content)),
      utf8.encode(content).length,
    );

    // Check if file already exists
    final existingId = await _findFile(fileName);

    if (existingId != null) {
      // Update existing file
      await _driveApi!.files.update(
        drive.File()..name = fileName,
        existingId,
        uploadMedia: media,
      );
    } else {
      // Create new file
      final fileMetadata = drive.File()
        ..name = fileName
        ..parents = [_folderId!];

      await _driveApi!.files.create(
        fileMetadata,
        uploadMedia: media,
      );
    }
  }
}

/// A simple HTTP client wrapper that injects Google auth headers.
class _GoogleAuthClient extends http.BaseClient {
  final Map<String, String> _headers;
  final http.Client _inner = http.Client();

  _GoogleAuthClient(this._headers);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }
}
