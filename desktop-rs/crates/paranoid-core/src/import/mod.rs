//! Import from other password managers. Parsers produce source-neutral
//! [`ImportItem`]s; [`apply_import`] turns them into entries, templates and workspaces.

mod enpass;

pub use enpass::parse_enpass;

use crate::model::{new_id, now_ms, FieldDescription, FieldType, FormTemplate, VaultEntry, Workspace};
use crate::store::Vault;
use std::collections::{HashMap, HashSet};

/// Prefix of the templates created by the importers.
pub const IMPORT_TEMPLATE_PREFIX: &str = "Enpass - ";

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
    pub folder_names: Vec<String>,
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
    pub templates_created: usize,
    pub workspaces_created: usize,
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

/// Key of a field: lower case name, type and occurrence index within its list.
fn field_key(name: &str, field_type: &str, used: &mut HashMap<String, usize>) -> String {
    let base = format!("{}|{}", name.to_lowercase(), field_type);
    let n = used.entry(base.clone()).or_insert(0);
    let key = format!("{base}|{n}");
    *n += 1;
    key
}

fn template_keys(t: &FormTemplate) -> HashMap<String, usize> {
    let mut used = HashMap::new();
    t.fields
        .iter()
        .enumerate()
        .map(|(i, f)| (field_key(&f.name, &f.field_type, &mut used), i))
        .collect()
}

/// Finds (or creates) the template of `item` and makes sure it has all its fields.
/// Returns the template index.
fn template_for(vault: &mut Vault, item: &ImportItem, summary: &mut ImportSummary) -> usize {
    let name = format!("{IMPORT_TEMPLATE_PREFIX}{}", item.category_name);
    let idx = match vault.templates.iter().position(|t| t.name.to_lowercase() == name.to_lowercase()) {
        Some(i) => i,
        None => {
            vault.templates.push(FormTemplate::new(&name));
            summary.templates_created += 1;
            vault.templates.len() - 1
        }
    };

    let template = &mut vault.templates[idx];
    let mut known: HashSet<String> = template_keys(template).into_keys().collect();
    let mut used = HashMap::new();
    let mut changed = false;
    for f in &item.fields {
        let key = field_key(&f.name, &f.field_type, &mut used);
        if known.insert(key) {
            template.add(&f.name, &f.field_type, f.sensitive);
            changed = true;
        }
    }
    if changed {
        template.last_modified = now_ms();
    }
    idx
}

fn workspace_for(vault: &mut Vault, name: &str, summary: &mut ImportSummary) -> Option<String> {
    let name = name.trim();
    if name.is_empty() {
        return None;
    }
    if let Some(w) = vault.workspaces.iter().find(|w| w.name.to_lowercase() == name.to_lowercase()) {
        return Some(w.id.clone());
    }
    let ws = Workspace::new(name);
    let id = ws.id.clone();
    vault.workspaces.push(ws);
    vault.workspaces.sort_by_key(|w| w.name.to_lowercase());
    summary.workspaces_created += 1;
    Some(id)
}

fn build_entry(vault: &mut Vault, item: &ImportItem, summary: &mut ImportSummary) -> VaultEntry {
    let tidx = template_for(vault, item, summary);
    let template = vault.templates[tidx].clone();
    let mut entry = VaultEntry::new(&item.title, &template.id);

    let keys = template_keys(&template);
    let mut used = HashMap::new();
    for f in &item.fields {
        let key = field_key(&f.name, &f.field_type, &mut used);
        if f.field_type == FieldType::SECTION {
            continue;
        }
        if let Some(&i) = keys.get(&key) {
            entry.values.insert(template.fields[i].id.clone(), f.value.clone());
        }
    }

    for a in &item.attachments {
        let mut fd = FieldDescription::new(&a.name, FieldType::FILE, false);
        fd.id = new_id();
        // Keep the file name as typed: FieldDescription::new lowercases it.
        fd.name = a.name.clone();
        entry.values.insert(fd.id.clone(), a.data_base64.clone());
        entry.custom_fields.push(fd);
    }

    for folder in &item.folder_names {
        if let Some(id) = workspace_for(vault, folder, summary) {
            if !entry.workspace_ids.contains(&id) {
                entry.workspace_ids.push(id);
            }
        }
    }
    entry
}

/// Imports `items` into `vault`.
///
/// `decide(index, item)` is called for every item whose title already exists
/// (see [`find_conflicts`]) and picks overwrite or skip. Overwriting keeps the
/// id of the existing entry so sync sees an update.
pub fn apply_import(
    vault: &mut Vault,
    items: &[ImportItem],
    decide: &mut dyn FnMut(usize, &ImportItem) -> ConflictDecision,
) -> ImportSummary {
    let mut summary = ImportSummary::default();
    let mut existing: HashMap<String, String> = HashMap::new();
    for e in &vault.entries {
        existing.entry(title_key(&e.title)).or_insert_with(|| e.id.clone());
    }
    let mut overwritten: HashSet<String> = HashSet::new();

    for (idx, item) in items.iter().enumerate() {
        let hit = existing.get(&title_key(&item.title)).filter(|id| !overwritten.contains(*id)).cloned();
        match hit {
            Some(id) => {
                if decide(idx, item) == ConflictDecision::Skip {
                    summary.skipped_duplicates += 1;
                    continue;
                }
                let mut entry = build_entry(vault, item, &mut summary);
                entry.id = id.clone();
                match vault.entries.iter_mut().find(|e| e.id == id) {
                    Some(slot) => *slot = entry,
                    None => vault.entries.push(entry),
                }
                overwritten.insert(id);
                summary.overwritten += 1;
            }
            None => {
                let entry = build_entry(vault, item, &mut summary);
                vault.entries.push(entry);
                summary.created += 1;
            }
        }
    }
    summary
}
