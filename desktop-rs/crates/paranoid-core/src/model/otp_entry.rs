use super::{new_id, now_ms, Extra};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum OtpAlgorithm {
    #[default]
    Sha1,
    Sha256,
    Sha512,
}

impl OtpAlgorithm {
    pub fn parse(s: Option<&str>) -> Self {
        match s.map(str::to_uppercase).as_deref() {
            Some("SHA256") => Self::Sha256,
            Some("SHA512") => Self::Sha512,
            _ => Self::Sha1,
        }
    }
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Sha1 => "SHA1",
            Self::Sha256 => "SHA256",
            Self::Sha512 => "SHA512",
        }
    }
}

impl Serialize for OtpAlgorithm {
    fn serialize<S: serde::Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        s.serialize_str(self.as_str())
    }
}
impl<'de> Deserialize<'de> for OtpAlgorithm {
    fn deserialize<D: serde::Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let v = Option::<String>::deserialize(d)?;
        Ok(Self::parse(v.as_deref()))
    }
}

fn six() -> u32 {
    6
}
fn thirty() -> u32 {
    30
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OtpEntry {
    #[serde(default = "new_id")]
    pub id: String,
    #[serde(default)]
    pub service_name: String,
    #[serde(default)]
    pub username: String,
    #[serde(default)]
    pub secret: String,
    #[serde(default)]
    pub algorithm: OtpAlgorithm,
    #[serde(default = "six")]
    pub digits: u32,
    #[serde(default = "thirty")]
    pub period: u32,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub icon_color: Option<String>,
    #[serde(default)]
    pub order: i64,
    #[serde(default)]
    pub last_modified: i64,
    #[serde(default)]
    pub workspace_ids: Vec<String>,
    #[serde(flatten)]
    pub extra: Extra,
}

impl OtpEntry {
    pub fn new(service_name: &str, secret: &str) -> Self {
        Self {
            id: new_id(),
            service_name: service_name.to_string(),
            username: String::new(),
            secret: secret.to_string(),
            algorithm: OtpAlgorithm::Sha1,
            digits: 6,
            period: 30,
            icon: None,
            icon_color: None,
            order: 0,
            last_modified: now_ms(),
            workspace_ids: vec![],
            extra: Extra::new(),
        }
    }

    pub fn matches(&self, query: &str) -> bool {
        let q = query.trim().to_lowercase();
        self.service_name.to_lowercase().contains(&q) || self.username.to_lowercase().contains(&q)
    }
}
