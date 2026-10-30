//! Import from other password managers. Parsers produce source-neutral
//! [`ImportItem`]s; [`apply_import`] turns them into self-describing entries with tags.

mod enpass;

pub use enpass::parse_enpass;

use crate::model::{validate_label, EntryField, FieldType, VaultEntry};
use crate::store::Vault;
use std::collections::{HashMap, HashSet};

/// Label used when a source label is empty or made only of `_`.
const FALLBACK_LABEL: &str = "Field";

/// One field of an imported item.
#[derive(Debug, Clone, PartialEq)]
pub struct ImportField {
    pub name: String,
    pub field_type: String,
    pub sensitive: bool,
    /// Empty for section headers.
    pub value: String,
}

/// A file attached to an imported item.
#[derive(Debug, Clone, PartialEq)]
pub struct ImportAttachment {
    pub name: String,
    pub data_base64: String,
}

/// One imported item (a future vault entry).
#[derive(Debug, Clone, PartialEq)]
pub struct ImportItem {
    pub title: String,
    pub category_name: String,
    pub fields: Vec<ImportField>,
    /// Source tags, stored as entry tags. Never mapped to workspaces.
    pub tags: Vec<String>,
    pub attachments: Vec<ImportAttachment>,
}

/// Result of parsing an export file.
#[derive(Debug, Clone, Default)]
pub struct ImportParseResult {
    pub items: Vec<ImportItem>,
    pub skipped_trashed: usize,
    pub skipped_archived: usize,
}

/// What to do with an item whose title already exists in the vault.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConflictDecision {
    Overwrite,
    Skip,
}

/// Counters reported after an import.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ImportSummary {
    pub created: usize,
    pub overwritten: usize,
    pub skipped_duplicates: usize,
}

fn title_key(title: &str) -> String {
    title.trim().to_lowercase()
}

/// Indexes (into `items`) of the items whose title matches an entry already in the vault.
pub fn find_conflicts(vault: &Vault, items: &[ImportItem]) -> Vec<usize> {
    let existing: HashSet<String> = vault.entries.iter().map(|e| title_key(&e.title)).collect();
    items
        .iter()
        .enumerate()
        .filter(|(_, i)| existing.contains(&title_key(&i.title)))
        .map(|(idx, _)| idx)
        .collect()
}

/// A valid entry label for a source label: leading `_` are stripped so it
/// never starts with the metadata prefix; empty becomes [`FALLBACK_LABEL`].
fn import_label(name: &str) -> String {
    let t = name.trim();
    if validate_label(t).is_ok() {
        return t.to_string();
    }
    let stripped = t.trim_start_matches('_').trim();
    if stripped.is_empty() {
        FALLBACK_LABEL.to_string()
    } else {
        stripped.to_string()
    }
}

/// Appends a field to `entry` (key derived from the label, unique in the entry).
fn push_field(entry: &mut VaultEntry, name: &str, field_type: &str, sensitive: bool, value: &str) {
    let label = import_label(name);
    let key = entry.free_key(&label);
    let mut f = EntryField::new(&label, field_type);
    f.sensitive |= sensitive;
    f.value = value.to_string();
    entry.fields.insert(key, f);
}

/// Builds the entry of `item`: its fields in source order (sensitive ones as
/// `password`), then the attachments as `file` fields, plus the item tags.
fn build_entry(item: &ImportItem) -> VaultEntry {
    let mut entry = VaultEntry::new(&item.title);
    for f in &item.fields {
        let is_section = f.field_type == FieldType::SECTION;
        let field_type = if f.sensitive && !is_section {
            FieldType::PASSWORD
        } else {
            f.field_type.as_str()
        };
        let value = if is_section { "" } else { f.value.as_str() };
        push_field(
            &mut entry,
            &f.name,
            field_type,
            f.sensitive && !is_section,
            value,
        );
    }
    for a in &item.attachments {
        push_field(&mut entry, &a.name, FieldType::FILE, false, &a.data_base64);
    }

    for tag in &item.tags {
        entry.add_tag(tag);
    }
    entry
}

/// Imports `items` into `vault`.
///
/// `decide(index, item)` is called for every item whose title already exists
/// (see [`find_conflicts`]) and picks overwrite or skip. Overwriting keeps the
/// id and the workspaces of the existing entry, so sync sees an update and the
/// source (which has no workspaces) cannot remove the entry from them.
pub fn apply_import(
    vault: &mut Vault,
    items: &[ImportItem],
    decide: &mut dyn FnMut(usize, &ImportItem) -> ConflictDecision,
) -> ImportSummary {
    let mut summary = ImportSummary::default();
    let mut existing: HashMap<String, String> = HashMap::new();
    for e in &vault.entries {
        existing
            .entry(title_key(&e.title))
            .or_insert_with(|| e.id.clone());
    }
    let mut overwritten: HashSet<String> = HashSet::new();

    for (idx, item) in items.iter().enumerate() {
        let hit = existing
            .get(&title_key(&item.title))
            .filter(|id| !overwritten.contains(*id))
            .cloned();
        match hit {
            Some(id) => {
                if decide(idx, item) == ConflictDecision::Skip {
                    summary.skipped_duplicates += 1;
                    continue;
                }
                let mut entry = build_entry(item);
                entry.id = id.clone();
                match vault.entries.iter_mut().find(|e| e.id == id) {
                    Some(slot) => {
                        entry.workspace_ids = std::mem::take(&mut slot.workspace_ids);
                        *slot = entry;
                    }
                    None => vault.entries.push(entry),
                }
                overwritten.insert(id);
                summary.overwritten += 1;
            }
            None => {
                vault.entries.push(build_entry(item));
                summary.created += 1;
            }
        }
    }
    summary
}
