use super::{new_id, now_ms, Extra, FieldDescription, FormTemplate};
use indexmap::IndexMap;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VaultEntry {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub values: IndexMap<String, String>,
    pub id_template: String,
    #[serde(default)]
    pub custom_fields: Vec<FieldDescription>,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub icon_color: Option<String>,
    #[serde(default)]
    pub last_modified: i64,
    #[serde(default)]
    pub workspace_ids: Vec<String>,
    #[serde(flatten)]
    pub extra: Extra,
}

impl VaultEntry {
    pub fn new(title: &str, id_template: &str) -> Self {
        Self {
            id: new_id(),
            title: title.to_string(),
            values: IndexMap::new(),
            id_template: id_template.to_string(),
            custom_fields: vec![],
            icon: None,
            icon_color: None,
            last_modified: now_ms(),
            workspace_ids: vec![],
            extra: Extra::new(),
        }
    }

    pub fn value(&self, field_id: &str) -> &str {
        self.values.get(field_id).map(String::as_str).unwrap_or("")
    }

    pub fn add_custom_field(&mut self, mut f: FieldDescription) {
        f.id = new_id();
        self.values.insert(f.id.clone(), String::new());
        self.custom_fields.push(f);
    }

    /// Case-insensitive match on title, non-sensitive field values and the
    /// labels of fields that hold a value (a label is never secret, so the
    /// labels of sensitive fields match too).
    pub fn matches(&self, query: &str, template: Option<&FormTemplate>) -> bool {
        let q = query.trim().to_lowercase();
        if self.title.to_lowercase().contains(&q) {
            return true;
        }
        let in_field = |f: &FieldDescription| {
            let Some(v) = self.values.get(&f.id).filter(|v| !v.is_empty()) else {
                return false;
            };
            f.name.to_lowercase().contains(&q)
                || (!f.sensitive && v.to_lowercase().contains(&q))
        };
        template.is_some_and(|t| t.fields.iter().any(in_field))
            || self.custom_fields.iter().any(in_field)
    }
}
