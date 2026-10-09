use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum TombstoneType {
    Entry,
    Template,
    Otp,
    Workspace,
}

impl TombstoneType {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Entry => "entry",
            Self::Template => "template",
            Self::Otp => "otp",
            Self::Workspace => "workspace",
        }
    }
}

/// Record of a deleted item so deletions propagate across devices.
/// `type` is kept as a string so unknown future types survive round-trips.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Tombstone {
    pub id: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub deleted_at: i64,
}

impl Tombstone {
    pub fn new(id: &str, kind: TombstoneType) -> Self {
        Self {
            id: id.to_string(),
            kind: kind.as_str().to_string(),
            deleted_at: super::now_ms(),
        }
    }
    pub fn is(&self, kind: TombstoneType) -> bool {
        self.kind == kind.as_str()
    }
}
