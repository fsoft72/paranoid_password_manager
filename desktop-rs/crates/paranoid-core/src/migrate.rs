//! Data format versions of the `vault` / `templates` payloads and the
//! format 1 -> 2 migration (template-linked entries to self-describing ones).
//!
//! The migration is a pure JSON -> JSON step, identical in the Flutter app; the
//! shared fixtures in `fixtures/migration/` pin its output.

use crate::model::{make_key, new_id, EntryField, FieldType, FormTemplate, VaultEntry};
use crate::{Error, Result};
use indexmap::IndexMap;
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use std::collections::HashSet;

/// Data format written by this version.
pub const DATA_FORMAT: i64 = 2;

/// Shown when local, remote or backup data has a format newer than [`DATA_FORMAT`].
pub const FORMAT_TOO_NEW_MESSAGE: &str =
    "Synced data was written by a newer version of Paranoid: update the app.";

/// Label prefix of migrated values whose field definition is unknown.
const ORPHAN_LABEL: &str = "Field";

/// Entries and templates decoded from a payload pair, migrated when needed.
#[derive(Debug, Clone, Default)]
pub struct Decoded {
    pub entries: Vec<VaultEntry>,
    pub templates: Vec<FormTemplate>,
    /// True when at least one of the payloads was in an older format.
    pub migrated: bool,
}

/// `format` of a decoded payload (`1` when missing).
pub fn payload_format(v: &Value) -> i64 {
    v.get("format").and_then(Value::as_i64).unwrap_or(1)
}

/// Parses a payload; an empty string is an empty payload in the current format.
fn parse_payload(json_text: &str, list_key: &str) -> Result<Value> {
    if json_text.trim().is_empty() {
        return Ok(json!({"format": DATA_FORMAT, list_key: []}));
    }
    Ok(serde_json::from_str(json_text)?)
}

/// The list stored under `key` (missing or `null` = empty).
fn list<T: serde::de::DeserializeOwned>(v: &Value, key: &str) -> Result<Vec<T>> {
    match v.get(key) {
        None | Some(Value::Null) => Ok(vec![]),
        Some(l) => Ok(serde_json::from_value(l.clone())?),
    }
}

/// Decodes the plaintext `vault` and `templates` payloads (local files, remote
/// sync data or backup), migrating format 1 data with the templates of the same
/// payload. Data newer than [`DATA_FORMAT`] is refused with [`Error::FormatTooNew`].
pub fn decode_payload(vault_json: &str, templates_json: &str) -> Result<Decoded> {
    let vault = parse_payload(vault_json, "entries")?;
    let templates = parse_payload(templates_json, "templates")?;
    let (vf, tf) = (payload_format(&vault), payload_format(&templates));
    if vf > DATA_FORMAT || tf > DATA_FORMAT {
        return Err(Error::FormatTooNew);
    }
    let migrated = vf < DATA_FORMAT || tf < DATA_FORMAT;
    let (vault, templates) = if migrated {
        let (mv, mt) = migrate_v1(&vault, &templates);
        (
            if vf < DATA_FORMAT { mv } else { vault },
            if tf < DATA_FORMAT { mt } else { templates },
        )
    } else {
        (vault, templates)
    };
    Ok(Decoded {
        entries: list(&vault, "entries")?,
        templates: list(&templates, "templates")?,
        migrated,
    })
}

/// Label shown for a format 1 field name: `_` become spaces, first letter
/// upper case, the rest lower case (`imap_port` -> `Imap port`).
fn migrated_label(name: &str) -> String {
    let spaced = name.replace('_', " ");
    let mut chars = spaced.chars();
    match chars.next() {
        None => String::new(),
        Some(first) => first
            .to_uppercase()
            .chain(chars.flat_map(char::to_lowercase))
            .collect(),
    }
}

fn str_of<'a>(v: &'a Value, key: &str) -> Option<&'a str> {
    v.get(key).and_then(Value::as_str)
}

fn bool_of(v: &Value, key: &str) -> bool {
    v.get(key).and_then(Value::as_bool).unwrap_or(false)
}

/// Format 2 `(type, sensitive)` of a format 1 field definition.
fn migrated_type(def: &Value) -> (String, bool) {
    let t = str_of(def, "type").unwrap_or(FieldType::TEXT);
    let sensitive = bool_of(def, "sensitive");
    let t = if t == FieldType::TEXT && sensitive {
        FieldType::PASSWORD
    } else if t != FieldType::URL && bool_of(def, "url") {
        FieldType::URL
    } else {
        t
    };
    (t.to_string(), sensitive || t == FieldType::PASSWORD)
}

/// Format 2 template field of a format 1 field definition (field id dropped).
fn migrate_template_field(def: &Value) -> Value {
    let (t, sensitive) = migrated_type(def);
    json!({
        "label": migrated_label(str_of(def, "name").unwrap_or("")),
        "type": t,
        "sensitive": sensitive,
        "required": bool_of(def, "required"),
    })
}

/// Format 2 template: every key kept, only the field shape changes.
fn migrate_template(t: &Value) -> Value {
    let Some(obj) = t.as_object() else {
        return t.clone();
    };
    let mut out = obj.clone();
    let fields: Vec<Value> = obj
        .get("fields")
        .and_then(Value::as_array)
        .map(|a| a.iter().map(migrate_template_field).collect())
        .unwrap_or_default();
    out.insert("fields".into(), Value::Array(fields));
    Value::Object(out)
}

/// Inserts a field with a key derived from its label.
fn push(fields: &mut IndexMap<String, EntryField>, f: EntryField) {
    let existing: Vec<&str> = fields.keys().map(String::as_str).collect();
    let key = make_key(&f.label, &existing);
    fields.insert(key, f);
}

/// Entry field of a format 1 definition holding `value`.
fn field_from_def(def: &Value, value: &str) -> EntryField {
    let (t, sensitive) = migrated_type(def);
    EntryField {
        label: migrated_label(str_of(def, "name").unwrap_or("")),
        field_type: t,
        value: value.to_string(),
        sensitive,
        required: bool_of(def, "required"),
        extra: Map::new(),
    }
}

/// Format 2 entry of a format 1 entry; `template` is the linked one, if any.
fn migrate_entry(e: &Value, template: Option<&Value>) -> VaultEntry {
    let empty = Map::new();
    let values = e.get("values").and_then(Value::as_object).unwrap_or(&empty);
    let value_of = |id: &str| {
        values
            .get(id)
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
    };

    let defs: Vec<&Value> = template
        .and_then(|t| t.get("fields"))
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .chain(
            e.get("customFields")
                .and_then(Value::as_array)
                .into_iter()
                .flatten(),
        )
        .collect();

    // Defined fields: template order, then custom fields. A section is kept
    // only when a copied field follows it before the next section.
    let mut fields: IndexMap<String, EntryField> = IndexMap::new();
    let mut consumed: HashSet<&str> = HashSet::new();
    let mut pending_section: Option<&Value> = None;
    for def in defs {
        let id = str_of(def, "id").unwrap_or("");
        if str_of(def, "type") == Some(FieldType::SECTION) {
            pending_section = Some(def);
            continue;
        }
        if consumed.contains(id) {
            continue;
        }
        let Some(value) = value_of(id) else { continue };
        if let Some(section) = pending_section.take() {
            push(&mut fields, field_from_def(section, ""));
        }
        push(&mut fields, field_from_def(def, value));
        consumed.insert(id);
    }

    // Orphans: every other non-empty value, hidden by default.
    let mut n = 0;
    for (id, v) in values {
        let Some(value) = v.as_str().filter(|s| !s.is_empty()) else {
            continue;
        };
        if consumed.contains(id.as_str()) {
            continue;
        }
        n += 1;
        let mut f = EntryField::new(&format!("{ORPHAN_LABEL} {n}"), FieldType::TEXT);
        f.sensitive = true;
        f.value = value.to_string();
        push(&mut fields, f);
    }

    let own_or_template = |key: &str| {
        str_of(e, key)
            .or_else(|| template.and_then(|t| str_of(t, key)))
            .map(str::to_string)
    };
    let updated = e.get("lastModified").and_then(Value::as_i64).unwrap_or(0);
    VaultEntry {
        id: str_of(e, "id").map(str::to_string).unwrap_or_else(new_id),
        title: str_of(e, "title").unwrap_or("").to_string(),
        icon: own_or_template("icon"),
        icon_color: own_or_template("iconColor"),
        workspace_ids: e
            .get("workspaceIds")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .filter_map(|x| x.as_str().map(str::to_string))
                    .collect()
            })
            .unwrap_or_default(),
        tags: vec![],
        created: updated,
        updated,
        fields,
        meta: Map::new(),
    }
}

/// Migrates format 1 `{"entries": [...]}` and `{"templates": [...]}` payloads
/// to format 2. Entries are migrated with the (format 1) `templates` given.
pub fn migrate_v1(vault: &Value, templates: &Value) -> (Value, Value) {
    let empty = vec![];
    let old_templates = templates
        .get("templates")
        .and_then(Value::as_array)
        .unwrap_or(&empty);
    let template_of = |id: &str| old_templates.iter().find(|t| str_of(t, "id") == Some(id));

    let entries: Vec<Value> = vault
        .get("entries")
        .and_then(Value::as_array)
        .unwrap_or(&empty)
        .iter()
        .map(|e| {
            let t = str_of(e, "idTemplate").and_then(template_of);
            serde_json::to_value(migrate_entry(e, t)).expect("entries always serialize")
        })
        .collect();
    let new_templates: Vec<Value> = old_templates.iter().map(migrate_template).collect();
    (
        json!({"format": DATA_FORMAT, "entries": entries}),
        json!({"format": DATA_FORMAT, "templates": new_templates}),
    )
}

/// Hex SHA-256 of the canonical form of `e`, used to break ties between two
/// versions of an entry with the same `__updated` (the greater hash wins).
///
/// Canonical form (UTF-8): title, icon, icon color and the sorted workspace ids
/// joined by `,`, one per line; then, only when the entry has tags, the sorted
/// tags joined by `,` on their own line; then one line per field in `__fields` order:
/// key, label, type, value, sensitive (`1`/`0`), required (`1`/`0`) separated by tabs.
pub fn tie_break_hash(e: &VaultEntry) -> String {
    let mut ws: Vec<&str> = e.workspace_ids.iter().map(String::as_str).collect();
    ws.sort_unstable();
    let flag = |b: bool| if b { "1" } else { "0" };
    let mut s = format!(
        "{}\n{}\n{}\n{}\n",
        e.title,
        e.icon.as_deref().unwrap_or(""),
        e.icon_color.as_deref().unwrap_or(""),
        ws.join(",")
    );
    if !e.tags.is_empty() {
        let mut tags: Vec<&str> = e.tags.iter().map(String::as_str).collect();
        tags.sort_unstable();
        s.push_str(&tags.join(","));
        s.push('\n');
    }
    for (k, f) in &e.fields {
        s.push_str(&format!(
            "{k}\t{}\t{}\t{}\t{}\t{}\n",
            f.label,
            f.field_type,
            f.value,
            flag(f.sensitive),
            flag(f.required)
        ));
    }
    Sha256::digest(s.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}
