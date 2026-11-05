//! Parser for the unencrypted JSON export of Enpass. Enpass exports its tags
//! in the `folders` list.

use super::{ImportAttachment, ImportField, ImportItem, ImportParseResult};
use crate::model::FieldType;
use crate::{Error, Result};
use serde_json::Value;
use std::collections::HashMap;

const NOTE_LABEL: &str = "Notes";
const UNNAMED_FIELD_LABEL: &str = "Field";
const DEFAULT_CATEGORY: &str = "Uncategorized";

/// True when an Enpass 0/1 flag is set.
fn flag(v: &Value) -> bool {
    v.as_i64() == Some(1) || v.as_bool() == Some(true)
}

fn str_of<'a>(v: &'a Value, key: &str) -> &'a str {
    v.get(key).and_then(Value::as_str).unwrap_or("")
}

/// Enpass dates are free text in practice, so they map to text.
fn field_type(t: &str) -> &'static str {
    match t {
        "section" => FieldType::SECTION,
        "password" => FieldType::PASSWORD,
        "url" => FieldType::URL,
        "numeric" | "number" => FieldType::NUMBER,
        "multiline" => FieldType::TEXTAREA,
        _ => FieldType::TEXT,
    }
}

fn parse_fields(raw: &Value) -> Vec<ImportField> {
    let mut list: Vec<&Value> = raw
        .as_array()
        .map(|a| {
            a.iter()
                .filter(|f| f.is_object() && !flag(&f["deleted"]))
                .collect()
        })
        .unwrap_or_default();
    list.sort_by_key(|f| f["order"].as_i64().unwrap_or(0));

    let mut out = Vec::new();
    let mut pending: Option<ImportField> = None;
    for f in list {
        let t = field_type(str_of(f, "type"));
        let label = str_of(f, "label").trim();
        let name = if label.is_empty() {
            UNNAMED_FIELD_LABEL
        } else {
            label
        };

        if t == FieldType::SECTION {
            pending = Some(ImportField {
                name: name.into(),
                field_type: t.into(),
                sensitive: false,
                value: String::new(),
            });
            continue;
        }
        let value = str_of(f, "value");
        if value.is_empty() {
            continue;
        }
        out.extend(pending.take());
        out.push(ImportField {
            name: name.into(),
            field_type: t.into(),
            sensitive: flag(&f["sensitive"]),
            value: value.into(),
        });
    }
    out
}

fn parse_attachments(raw: &Value) -> Vec<ImportAttachment> {
    raw.as_array()
        .map(|a| {
            a.iter()
                .filter_map(|x| {
                    let data = str_of(x, "data");
                    if data.is_empty() {
                        return None;
                    }
                    let name = str_of(x, "name").trim();
                    Some(ImportAttachment {
                        name: if name.is_empty() {
                            "Attachment".into()
                        } else {
                            name.into()
                        },
                        data_base64: data.into(),
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn category_name(item: &Value) -> String {
    let name = str_of(item, "category_name").trim();
    if !name.is_empty() {
        return name.into();
    }
    let cat = str_of(item, "category").trim();
    if cat.is_empty() {
        DEFAULT_CATEGORY.into()
    } else {
        cat.into()
    }
}

/// Parses an Enpass JSON export. Trashed and archived items are skipped and counted.
pub fn parse_enpass(source: &str) -> Result<ImportParseResult> {
    let root: Value = serde_json::from_str(source)
        .map_err(|e| Error::Format(format!("not a valid JSON file: {e}")))?;
    let raw_items = root
        .get("items")
        .and_then(Value::as_array)
        .ok_or_else(|| Error::Format("not an Enpass export: \"items\" list is missing".into()))?;

    let folders: HashMap<&str, &str> = root
        .get("folders")
        .and_then(Value::as_array)
        .map(|a| {
            a.iter()
                .filter_map(|f| {
                    let title = str_of(f, "title").trim();
                    (!title.is_empty()).then(|| (str_of(f, "uuid"), title))
                })
                .collect()
        })
        .unwrap_or_default();

    let mut result = ImportParseResult::default();
    for raw in raw_items.iter().filter(|r| r.is_object()) {
        if flag(&raw["trashed"]) {
            result.skipped_trashed += 1;
            continue;
        }
        if flag(&raw["archived"]) {
            result.skipped_archived += 1;
            continue;
        }

        let mut fields = parse_fields(&raw["fields"]);
        let note = str_of(raw, "note");
        if !note.trim().is_empty() {
            fields.push(ImportField {
                name: NOTE_LABEL.into(),
                field_type: FieldType::TEXT.into(),
                sensitive: false,
                value: note.into(),
            });
        }
        let tags = raw["folders"]
            .as_array()
            .map(|a| {
                a.iter()
                    .filter_map(|u| {
                        u.as_str()
                            .and_then(|u| folders.get(u))
                            .map(|t| t.to_string())
                    })
                    .collect()
            })
            .unwrap_or_default();

        result.items.push(ImportItem {
            title: str_of(raw, "title").trim().into(),
            category_name: category_name(raw),
            fields,
            tags,
            attachments: parse_attachments(&raw["attachments"]),
        });
    }
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Enpass `multiline` fields keep their multi-line nature as text areas.
    #[test]
    fn multiline_maps_to_textarea() {
        assert_eq!(field_type("multiline"), FieldType::TEXTAREA);
        assert_eq!(field_type("unknown"), FieldType::TEXT);
    }
}
