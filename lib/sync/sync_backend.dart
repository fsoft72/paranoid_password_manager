import '../models/sync_manifest.dart';

/// Holds all data needed for a sync upload/download operation.
class SyncPayload {
  /// The triple-encrypted vault entries (contents of vault.enc).
  final String encryptedVault;

  /// The plain JSON templates file.
  final String templatesJson;

  /// The plain JSON tombstones file.
  final String tombstonesJson;

  /// The sync manifest.
  final SyncManifest manifest;

  /// The triple-encrypted OTP entries (contents of otp.enc).
  /// Null for backward compatibility with older clients that don't have OTP.
  final String? encryptedOtp;

  /// The triple-encrypted workspaces (contents of workspaces.enc).
  /// Null for backward compatibility with clients without workspaces.
  final String? encryptedWorkspaces;

  /// Creates a new SyncPayload.
  const SyncPayload({
    required this.encryptedVault,
    required this.templatesJson,
    required this.tombstonesJson,
    required this.manifest,
    this.encryptedOtp,
    this.encryptedWorkspaces,
  });
}

/// Error with a user-facing message raised during a sync.
///
/// [toString] returns only the message so the scheduler can show it as is.
class SyncException implements Exception {
  final String message;

  const SyncException(this.message);

  @override
  String toString() => message;
}

/// Shown when the Google sign-in expired, was revoked or never happened.
const SIGN_IN_AGAIN_MESSAGE = 'Google sign-in expired: open Config and connect to Google Drive again';

/// Abstract interface for pluggable sync backends (Google Drive, FTP, WebDAV, etc.).
///
/// Each backend must implement file upload/download for the sync payload
/// and provide a mechanism to fetch just the manifest for quick "is newer?" checks.
abstract class SyncBackend {
  /// Initializes the backend with configuration (credentials, paths, etc.).
  /// Throws on failure.
  Future<void> initialize(Map<String, String> config);

  /// Downloads only the remote sync manifest for a quick version check.
  /// Returns null if no remote data exists yet (first sync).
  Future<SyncManifest?> fetchRemoteManifest();

  /// Downloads the full sync payload (vault, templates, tombstones, manifest).
  /// Throws if no remote data exists.
  Future<SyncPayload> fetchRemoteData();

  /// Uploads the full sync payload to the remote backend.
  Future<void> uploadData(SyncPayload payload);

  /// Tests the connection and credentials without transferring data.
  /// Returns true if the backend is reachable and configured correctly.
  Future<bool> testConnection();

  /// A human-readable name for this backend (e.g. "Google Drive", "FTP").
  String get backendName;

  /// Whether this backend is currently authenticated / connected.
  bool get isAuthenticated;

  /// Disconnects / signs out from the backend.
  Future<void> disconnect();
}
