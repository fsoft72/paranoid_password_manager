//! Google Drive sync backend: OAuth2 loopback flow with PKCE + Drive v3 REST.
//! Stores `sync_manifest.json`, `vault.enc`, `templates.json`, `tombstones.json`,
//! `otp.enc`, `workspaces.enc` in a Drive folder — same layout as the Flutter app.

mod auth;
mod drive;
mod report;

pub use auth::{Credentials, Endpoints, DRIVE_SCOPE};
pub use drive::{escape_query_value, GoogleDriveBackend};
pub use report::{hint_for, DiagStep, DiagnosticReport, StepStatus};
