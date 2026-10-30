//! Data models. JSON field names, defaults and timestamp units (ms since epoch)
//! are identical to the Flutter app. Unknown fields are preserved on round-trip.

mod entry;
mod field;
mod manifest;
mod otp_entry;
mod template;
mod tombstone;
mod workspace;

pub use entry::{normalize_tag, VaultEntry};
pub use field::{make_key, validate_label, EntryField, FieldType, TemplateField, META_PREFIX};
pub use manifest::SyncManifest;
pub use otp_entry::{OtpAlgorithm, OtpEntry};
pub use template::FormTemplate;
pub use tombstone::{Tombstone, TombstoneType};
pub use workspace::Workspace;

pub type Extra = serde_json::Map<String, serde_json::Value>;

pub fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

pub fn new_id() -> String {
    uuid::Uuid::new_v4().to_string()
}
