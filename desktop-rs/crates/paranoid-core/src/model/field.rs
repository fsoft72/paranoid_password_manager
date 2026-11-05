use super::Extra;
use serde::{Deserialize, Serialize};

/// Prefix of the metadata keys of an entry; a field key or label never starts with it.
pub const META_PREFIX: &str = "__";
/// Key used when a label has no `[a-z0-9]` character at all.
const FALLBACK_KEY: &str = "field";

/// Field type names, identical in the Flutter app.
pub struct FieldType;
impl FieldType {
    pub const TEXT: &'static str = "text";
    pub const PASSWORD: &'static str = "password";
    pub const DATE: &'static str = "date";
    pub const NUMBER: &'static str = "number";
    pub const URL: &'static str = "url";
    pub const SECTION: &'static str = "section";
    pub const FILE: &'static str = "file";
    /// Multi-line free text (text area).
    pub const TEXTAREA: &'static str = "textarea";
    /// `(UI name, type)` of every type, in the order shown by the type pickers.
    pub const ALL: [(&'static str, &'static str); 8] = [
        ("Section Title", Self::SECTION),
        ("Text", Self::TEXT),
        ("Text Area", Self::TEXTAREA),
        ("Password", Self::PASSWORD),
        ("URL", Self::URL),
        ("Date", Self::DATE),
        ("Number", Self::NUMBER),
        ("File", Self::FILE),
    ];

    /// UI name of `field_type` (the raw type for unknown ones).
    pub fn label(field_type: &str) -> &str {
        Self::ALL
            .iter()
            .find(|(_, t)| *t == field_type)
            .map(|(l, _)| *l)
            .unwrap_or(field_type)
    }
}

fn text() -> String {
    FieldType::TEXT.to_string()
}

/// One field of a vault entry: definition and value together.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct EntryField {
    #[serde(default)]
    pub label: String,
    #[serde(default = "text", rename = "type")]
    pub field_type: String,
    /// Empty for sections; base64 content for files.
    #[serde(default)]
    pub value: String,
    #[serde(default)]
    pub sensitive: bool,
    #[serde(default)]
    pub required: bool,
    /// Unknown properties, preserved on round-trip.
    #[serde(flatten)]
    pub extra: Extra,
}

impl EntryField {
    /// A new empty field; `password` fields start sensitive.
    pub fn new(label: &str, field_type: &str) -> Self {
        Self {
            label: label.to_string(),
            field_type: field_type.to_string(),
            value: String::new(),
            sensitive: field_type == FieldType::PASSWORD,
            required: false,
            extra: Extra::new(),
        }
    }
}

/// One field of a template: an entry field without value.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TemplateField {
    #[serde(default)]
    pub label: String,
    #[serde(default = "text", rename = "type")]
    pub field_type: String,
    #[serde(default)]
    pub sensitive: bool,
    #[serde(default)]
    pub required: bool,
    /// Unknown properties, preserved on round-trip.
    #[serde(flatten)]
    pub extra: Extra,
}

impl TemplateField {
    /// A new template field; `password` fields start sensitive.
    pub fn new(label: &str, field_type: &str) -> Self {
        Self {
            label: label.to_string(),
            field_type: field_type.to_string(),
            sensitive: field_type == FieldType::PASSWORD,
            required: false,
            extra: Extra::new(),
        }
    }
}

/// Derives a field key from `label`, unique among `existing`.
///
/// Lowercase, every run of characters outside `[a-z0-9]` becomes `_`, leading
/// and trailing `_` trimmed, empty becomes `field`; a taken key gets the first
/// free numeric suffix (`name`, `name1`, `name2`, ...).
pub fn make_key(label: &str, existing: &[&str]) -> String {
    let mut base = String::new();
    let mut gap = false;
    for c in label.to_lowercase().chars() {
        if !(c.is_ascii_lowercase() || c.is_ascii_digit()) {
            gap = true;
            continue;
        }
        if gap && !base.is_empty() {
            base.push('_');
        }
        gap = false;
        base.push(c);
    }
    if base.is_empty() {
        base = FALLBACK_KEY.to_string();
    }
    if !existing.contains(&base.as_str()) {
        return base;
    }
    (1..)
        .map(|n| format!("{base}{n}"))
        .find(|k| !existing.contains(&k.as_str()))
        .expect("a free key always exists")
}

/// Checks a field label typed by the user.
pub fn validate_label(label: &str) -> Result<(), String> {
    let t = label.trim();
    if t.is_empty() {
        return Err("Label is required".into());
    }
    if t.starts_with(META_PREFIX) {
        return Err("Labels cannot start with __".into());
    }
    Ok(())
}
