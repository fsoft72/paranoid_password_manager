use crate::migrate::DATA_FORMAT;
use serde::{Deserialize, Serialize};

/// Format of a manifest written before the field existed.
fn format_one() -> i64 {
    1
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncManifest {
    #[serde(default)]
    pub version: i64,
    #[serde(default)]
    pub last_modified: i64,
    #[serde(default)]
    pub device_id: String,
    /// Data format of the files this manifest describes (missing = 1).
    #[serde(default = "format_one")]
    pub format: i64,
}

impl Default for SyncManifest {
    fn default() -> Self {
        Self {
            version: 0,
            last_modified: 0,
            device_id: String::new(),
            format: format_one(),
        }
    }
}

impl SyncManifest {
    /// New version written by `device_id` now, in the current data format.
    pub fn bump(&mut self, device_id: &str) {
        self.version += 1;
        self.last_modified = super::now_ms();
        self.device_id = device_id.to_string();
        self.format = DATA_FORMAT;
    }

    /// True when `remote` is newer than `self`.
    pub fn is_older_than(&self, remote: &SyncManifest) -> bool {
        remote.version > self.version
            || (remote.version == self.version && remote.last_modified > self.last_modified)
    }
}
