use super::{new_id, now_ms, Extra, FieldDescription};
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
    #[serde(default)]
    pub fields: Vec<FieldDescription>,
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

    pub fn add(&mut self, name: &str, field_type: &str, sensitive: bool) -> &mut FieldDescription {
        self.fields
            .push(FieldDescription::new(name, field_type, sensitive));
        self.fields.last_mut().unwrap()
    }

    pub fn field(&self, id: &str) -> Option<&FieldDescription> {
        self.fields.iter().find(|f| f.id == id)
    }

    pub fn field_by_name(&self, name: &str) -> Option<&FieldDescription> {
        let n = name.to_lowercase();
        self.fields.iter().find(|f| f.name == n)
    }

    /// Copy with fresh ids and a "(copy)" suffix, like `TemplateManager.duplicateTemplate`.
    pub fn duplicate(&self) -> Self {
        let mut t = self.clone();
        t.id = new_id();
        t.name = format!("{} (copy)", self.name);
        t.last_modified = now_ms();
        for f in &mut t.fields {
            f.id = new_id();
        }
        t
    }

    /// The default `website` and `email` templates (`AppStore.createTemplates`).
    pub fn defaults() -> Vec<FormTemplate> {
        let mut web = FormTemplate::new("website").with_id("website");
        web.add("name", "text", false);
        web.add("url", "url", false);
        web.add("username", "text", false);
        web.add("password", "text", true);
        let mut email = FormTemplate::new("email").with_id("email");
        email.add("email", "text", false);
        email.add("password", "text", true);
        email.add("imap", "text", false);
        email.add("smtp", "text", false);
        email.add("imap_port", "number", false);
        email.add("smtp_port", "number", false);
        vec![web, email]
    }
}
