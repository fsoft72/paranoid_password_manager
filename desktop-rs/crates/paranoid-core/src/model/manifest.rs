use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncManifest {
    #[serde(default)]
    pub version: i64,
    #[serde(default)]
    pub last_modified: i64,
    #[serde(default)]
    pub device_id: String,
}

impl SyncManifest {
    pub fn bump(&mut self, device_id: &str) {
        self.version += 1;
        self.last_modified = super::now_ms();
        self.device_id = device_id.to_string();
    }

    /// True when `remote` is newer than `self`.
    pub fn is_older_than(&self, remote: &SyncManifest) -> bool {
        remote.version > self.version
            || (remote.version == self.version && remote.last_modified > self.last_modified)
    }
}
