use super::{new_id, now_ms, Extra};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Workspace {
    pub id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub last_modified: i64,
    #[serde(flatten)]
    pub extra: Extra,
}

impl Workspace {
    pub fn new(name: &str) -> Self {
        Self {
            id: new_id(),
            name: name.to_string(),
            last_modified: now_ms(),
            extra: Extra::new(),
        }
    }
}
