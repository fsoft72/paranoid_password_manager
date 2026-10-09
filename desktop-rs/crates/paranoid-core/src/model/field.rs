use super::Extra;
use serde::{Deserialize, Serialize};

pub struct FieldType;
impl FieldType {
    pub const TEXT: &'static str = "text";
    pub const DATE: &'static str = "date";
    pub const NUMBER: &'static str = "number";
    pub const URL: &'static str = "url";
    pub const SECTION: &'static str = "section";
    pub const FILE: &'static str = "file";
    pub const ALL: [(&'static str, &'static str); 6] = [
        ("Section Title", Self::SECTION),
        ("date", Self::DATE),
        ("number", Self::NUMBER),
        ("text", Self::TEXT),
        ("url", Self::URL),
        ("File", Self::FILE),
    ];
}

fn text() -> String {
    FieldType::TEXT.to_string()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct FieldDescription {
    pub id: String,
    pub name: String,
    #[serde(default = "text", rename = "type")]
    pub field_type: String,
    #[serde(default)]
    pub sensitive: bool,
    #[serde(default)]
    pub url: bool,
    #[serde(default)]
    pub required: bool,
    #[serde(flatten)]
    pub extra: Extra,
}

impl FieldDescription {
    pub fn new(name: &str, field_type: &str, sensitive: bool) -> Self {
        Self {
            id: super::new_id(),
            name: name.to_lowercase(),
            field_type: field_type.to_string(),
            sensitive,
            url: field_type == FieldType::URL,
            required: false,
            extra: Extra::new(),
        }
    }
}
