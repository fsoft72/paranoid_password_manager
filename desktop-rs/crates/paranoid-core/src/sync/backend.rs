use crate::model::SyncManifest;
use crate::Result;

/// Everything exchanged with the remote. `templates_json` and `tombstones_json`
/// are plaintext JSON (as in the Flutter app); the rest is triple-AES-GCM text.
#[derive(Debug, Clone, PartialEq)]
pub struct SyncPayload {
    pub encrypted_vault: String,
    pub templates_json: String,
    pub tombstones_json: String,
    pub manifest: SyncManifest,
    pub encrypted_otp: Option<String>,
    pub encrypted_workspaces: Option<String>,
}

/// Blocking storage backend (Google Drive, in-memory for tests, …).
pub trait SyncBackend: Send {
    fn name(&self) -> &str;
    fn is_authenticated(&self) -> bool;
    /// Remote manifest only; `None` when nothing was ever uploaded.
    fn fetch_remote_manifest(&mut self) -> Result<Option<SyncManifest>>;
    /// Full remote data; `None` when there is no (complete) remote data yet.
    fn fetch_remote_data(&mut self) -> Result<Option<SyncPayload>>;
    /// Uploads data files first and the manifest last.
    fn upload_data(&mut self, payload: &SyncPayload) -> Result<()>;
    fn test_connection(&mut self) -> Result<bool>;
    fn disconnect(&mut self) -> Result<()>;
}
