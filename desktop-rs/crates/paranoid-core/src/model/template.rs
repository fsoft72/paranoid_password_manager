use super::{new_id, now_ms, Extra, FieldType, TemplateField, VaultEntry};
use serde::{Deserialize, Serialize, Serializer};

fn lower<S: Serializer>(v: &str, s: S) -> Result<S::Ok, S::Error> {
    // The Flutter app persists template names lowercased.
    s.serialize_str(&v.to_lowercase())
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FormTemplate {
    pub id: String,
    #[serde(serialize_with = "lower")]
    pub name: String,
    /// Fields suggested to a new entry (copied, never linked).
    #[serde(default)]
    pub fields: Vec<TemplateField>,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub icon_color: Option<String>,
    #[serde(default)]
    pub preferred: bool,
    #[serde(default)]
    pub last_modified: i64,
    #[serde(flatten)]
    pub extra: Extra,
}

impl FormTemplate {
    pub fn new(name: &str) -> Self {
        Self {
            id: new_id(),
            name: name.to_string(),
            fields: vec![],
            icon: None,
            icon_color: None,
            preferred: false,
            last_modified: now_ms(),
            extra: Extra::new(),
        }
    }

    pub fn with_id(mut self, id: &str) -> Self {
        self.id = id.to_string();
        self
    }

    /// Appends a field and returns it.
    pub fn add(&mut self, label: &str, field_type: &str) -> &mut TemplateField {
        self.fields.push(TemplateField::new(label, field_type));
        self.fields.last_mut().unwrap()
    }

    /// A new template with the fields (label, type, sensitive, required) and
    /// icon of `e`, without values ("Save as template").
    pub fn from_entry(e: &VaultEntry, name: &str) -> Self {
        let mut t = Self::new(name);
        t.icon = e.icon.clone();
        t.icon_color = e.icon_color.clone();
        t.fields = e
            .fields
            .values()
            .map(|f| TemplateField {
                label: f.label.clone(),
                field_type: f.field_type.clone(),
                sensitive: f.sensitive,
                required: f.required,
                extra: f.extra.clone(),
            })
            .collect();
        t
    }

    /// Copy with a fresh id and a "(copy)" suffix, like `TemplateManager.duplicateTemplate`.
    pub fn duplicate(&self) -> Self {
        let mut t = self.clone();
        t.id = new_id();
        t.name = format!("{} (copy)", self.name);
        t.last_modified = now_ms();
        t
    }

    /// The default `website` and `email` templates (`AppStore.createTemplates`).
    pub fn defaults() -> Vec<FormTemplate> {
        let mut web = FormTemplate::new("website").with_id("website");
        web.add("Name", FieldType::TEXT);
        web.add("URL", FieldType::URL);
        web.add("Username", FieldType::TEXT);
        web.add("Password", FieldType::PASSWORD);
        let mut email = FormTemplate::new("email").with_id("email");
        email.add("Email", FieldType::TEXT);
        email.add("Password", FieldType::PASSWORD);
        email.add("IMAP", FieldType::TEXT);
        email.add("SMTP", FieldType::TEXT);
        email.add("IMAP port", FieldType::NUMBER);
        email.add("SMTP port", FieldType::NUMBER);
        vec![web, email]
    }
}
