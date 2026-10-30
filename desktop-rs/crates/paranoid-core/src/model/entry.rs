use super::field::META_PREFIX;
use super::{make_key, new_id, now_ms, validate_label, EntryField, Extra, FieldType, FormTemplate};
use indexmap::IndexMap;
use serde::de::Error as _;
use serde::ser::SerializeMap;
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use serde_json::Value;

const K_ID: &str = "__id";
const K_TITLE: &str = "__title";
const K_ICON: &str = "__icon";
const K_ICON_COLOR: &str = "__iconColor";
const K_WORKSPACES: &str = "__workspaceIds";
const K_TAGS: &str = "__tags";
const K_CREATED: &str = "__created";
const K_UPDATED: &str = "__updated";
const K_FIELDS: &str = "__fields";

/// Canonical form of a tag: trimmed and always lower case.
pub fn normalize_tag(tag: &str) -> String {
    tag.trim().to_lowercase()
}

/// A self-describing vault entry (data format 2).
///
/// On disk every metadata key starts with `__` and every other key is a field
/// object; `__fields` holds the field order. See the design spec for the shape.
#[derive(Debug, Clone, PartialEq)]
pub struct VaultEntry {
    pub id: String,
    pub title: String,
    pub icon: Option<String>,
    pub icon_color: Option<String>,
    pub workspace_ids: Vec<String>,
    /// Free-form tags, always normalized by [`normalize_tag`] and unique.
    pub tags: Vec<String>,
    /// Creation time, ms since epoch UTC.
    pub created: i64,
    /// Last modification, ms since epoch UTC (sync merge key).
    pub updated: i64,
    /// Fields by key, in display order.
    pub fields: IndexMap<String, EntryField>,
    /// Unknown `__` metadata (and stray non-object keys), preserved on round-trip.
    pub meta: Extra,
}

impl Serialize for VaultEntry {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        let mut m = s.serialize_map(None)?;
        m.serialize_entry(K_ID, &self.id)?;
        m.serialize_entry(K_TITLE, &self.title)?;
        m.serialize_entry(K_ICON, &self.icon)?;
        m.serialize_entry(K_ICON_COLOR, &self.icon_color)?;
        m.serialize_entry(K_WORKSPACES, &self.workspace_ids)?;
        // Written only when present, so entries without tags keep their shape.
        if !self.tags.is_empty() {
            m.serialize_entry(K_TAGS, &self.tags)?;
        }
        m.serialize_entry(K_CREATED, &self.created)?;
        m.serialize_entry(K_UPDATED, &self.updated)?;
        for (k, v) in self
            .meta
            .iter()
            .filter(|(k, _)| !self.fields.contains_key(*k))
        {
            m.serialize_entry(k, v)?;
        }
        m.serialize_entry(K_FIELDS, &self.fields.keys().collect::<Vec<_>>())?;
        for (k, f) in &self.fields {
            m.serialize_entry(k, f)?;
        }
        m.end()
    }
}

impl<'de> Deserialize<'de> for VaultEntry {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let mut obj = serde_json::Map::<String, Value>::deserialize(d)?;
        let id = match obj.remove(K_ID) {
            Some(Value::String(s)) => s,
            _ => return Err(D::Error::custom("entry without __id")),
        };
        let take = |obj: &mut serde_json::Map<String, Value>, k: &str| -> Value {
            obj.remove(k).unwrap_or(Value::Null)
        };
        let opt_str = |v: Value| v.as_str().map(str::to_string);
        let title = opt_str(take(&mut obj, K_TITLE)).unwrap_or_default();
        let icon = opt_str(take(&mut obj, K_ICON));
        let icon_color = opt_str(take(&mut obj, K_ICON_COLOR));
        let workspace_ids: Vec<String> = match take(&mut obj, K_WORKSPACES) {
            Value::Null => vec![],
            v => serde_json::from_value(v).map_err(D::Error::custom)?,
        };
        let raw_tags: Vec<String> = match take(&mut obj, K_TAGS) {
            Value::Null => vec![],
            v => serde_json::from_value(v).map_err(D::Error::custom)?,
        };
        let created = take(&mut obj, K_CREATED).as_i64().unwrap_or(0);
        let updated = take(&mut obj, K_UPDATED).as_i64().unwrap_or(0);
        let order: Vec<String> = match take(&mut obj, K_FIELDS) {
            Value::Array(a) => a
                .into_iter()
                .filter_map(|v| v.as_str().map(str::to_string))
                .collect(),
            _ => vec![],
        };

        // Every non-metadata object is a field; anything else is kept verbatim.
        let mut found: IndexMap<String, EntryField> = IndexMap::new();
        let mut meta = Extra::new();
        for (k, v) in obj {
            if k.starts_with(META_PREFIX) || !v.is_object() {
                meta.insert(k, v);
                continue;
            }
            let f: EntryField = serde_json::from_value(v)
                .map_err(|e| D::Error::custom(format!("field {k}: {e}")))?;
            found.insert(k, f);
        }
        // `__fields` order first (unknown keys ignored), then the rest in object order.
        let mut fields = IndexMap::new();
        for k in order {
            if let Some(f) = found.shift_remove(&k) {
                fields.insert(k, f);
            }
        }
        fields.extend(found);

        let mut entry = Self {
            id,
            title,
            icon,
            icon_color,
            workspace_ids,
            tags: vec![],
            created,
            updated,
            fields,
            meta,
        };
        for t in &raw_tags {
            entry.add_tag(t);
        }
        Ok(entry)
    }
}

impl VaultEntry {
    /// A new entry without fields.
    pub fn new(title: &str) -> Self {
        let now = now_ms();
        Self {
            id: new_id(),
            title: title.to_string(),
            icon: None,
            icon_color: None,
            workspace_ids: vec![],
            tags: vec![],
            created: now,
            updated: now,
            fields: IndexMap::new(),
            meta: Extra::new(),
        }
    }

    /// A new entry with the fields (empty values), icon and icon color of `t`.
    pub fn from_template(t: &FormTemplate, title: &str) -> Self {
        let mut e = Self::new(title);
        e.icon = t.icon.clone();
        e.icon_color = t.icon_color.clone();
        for tf in &t.fields {
            let key = e.free_key(&tf.label);
            e.fields.insert(
                key,
                EntryField {
                    label: tf.label.clone(),
                    field_type: tf.field_type.clone(),
                    value: String::new(),
                    sensitive: tf.sensitive || tf.field_type == FieldType::PASSWORD,
                    required: tf.required,
                    extra: tf.extra.clone(),
                },
            );
        }
        e
    }

    /// A key derived from `label` that no field of this entry uses yet.
    pub fn free_key(&self, label: &str) -> String {
        let existing: Vec<&str> = self.fields.keys().map(String::as_str).collect();
        make_key(label, &existing)
    }

    /// Value of the field `key` ("" when missing).
    pub fn value(&self, key: &str) -> &str {
        self.fields.get(key).map(|f| f.value.as_str()).unwrap_or("")
    }

    /// Appends an empty field. Returns its key, or the label validation error.
    pub fn add_field(&mut self, label: &str, field_type: &str) -> Result<String, String> {
        validate_label(label)?;
        let label = label.trim();
        let key = self.free_key(label);
        self.fields
            .insert(key.clone(), EntryField::new(label, field_type));
        Ok(key)
    }

    /// Changes the label of `key`; the key itself never changes.
    pub fn rename_field(&mut self, key: &str, label: &str) -> Result<(), String> {
        validate_label(label)?;
        let f = self
            .fields
            .get_mut(key)
            .ok_or_else(|| format!("Unknown field {key}"))?;
        f.label = label.trim().to_string();
        Ok(())
    }

    /// Changes the type of `key`, keeping its value. Switching to `password`
    /// makes the field sensitive; switching away leaves `sensitive` as it was.
    pub fn set_field_type(&mut self, key: &str, field_type: &str) {
        let Some(f) = self.fields.get_mut(key) else {
            return;
        };
        f.field_type = field_type.to_string();
        if field_type == FieldType::PASSWORD {
            f.sensitive = true;
        }
    }

    /// Deletes the field `key` and its value.
    pub fn remove_field(&mut self, key: &str) {
        self.fields.shift_remove(key);
    }

    /// Moves the field `key` to `new_index` (clamped to the last position).
    pub fn move_field(&mut self, key: &str, new_index: usize) {
        let Some(from) = self.fields.get_index_of(key) else {
            return;
        };
        let to = new_index.min(self.fields.len() - 1);
        self.fields.move_index(from, to);
    }

    /// Labels of the required fields that are still empty (sections excluded).
    pub fn missing_required(&self) -> Vec<String> {
        self.fields
            .values()
            .filter(|f| f.required && f.field_type != FieldType::SECTION)
            .filter(|f| f.value.trim().is_empty())
            .map(|f| f.label.clone())
            .collect()
    }

    /// Adds `tag` in its normalized form. Returns false when it is empty or
    /// already present.
    pub fn add_tag(&mut self, tag: &str) -> bool {
        let tag = normalize_tag(tag);
        if tag.is_empty() || self.tags.contains(&tag) {
            return false;
        }
        self.tags.push(tag);
        true
    }

    /// True when the entry has `tag` (compared in its normalized form).
    pub fn has_tag(&self, tag: &str) -> bool {
        self.tags.contains(&normalize_tag(tag))
    }

    /// Case-insensitive match on title, tags, non-sensitive field values and
    /// the labels of fields that hold a value (a label is never secret, so the
    /// labels of sensitive fields match too). A `password` field is never
    /// matched by value, even with `sensitive` unticked.
    pub fn matches(&self, query: &str) -> bool {
        let q = query.trim().to_lowercase();
        if self.title.to_lowercase().contains(&q) {
            return true;
        }
        if self.tags.iter().any(|t| t.contains(&q)) {
            return true;
        }
        self.fields
            .values()
            .filter(|f| !f.value.is_empty())
            .any(|f| {
                f.label.to_lowercase().contains(&q)
                    || (!f.sensitive
                        && f.field_type != FieldType::PASSWORD
                        && f.value.to_lowercase().contains(&q))
            })
    }

    /// Marks the entry as modified now.
    pub fn touch(&mut self) {
        self.updated = now_ms();
    }
}
