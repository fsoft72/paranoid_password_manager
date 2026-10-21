//! Import from other password managers (Enpass JSON for now).

use super::widgets::*;
use super::{Env, Nav};
use crate::dialogs::PathSlot;
use crate::theme;
use crate::view::View;
use eframe::egui::{self, Ui};
use paranoid_core::import::*;
use std::collections::HashMap;

/// How duplicate titles are handled.
#[derive(Clone, Copy, PartialEq, Eq, Default)]
pub enum Policy {
    Overwrite,
    Skip,
    #[default]
    Ask,
}

#[derive(Default)]
pub struct ImportForm {
    pub path: String,
    pub slot: PathSlot,
    pub policy: Policy,
    pub parsed: Option<ImportParseResult>,
    /// Item indexes whose title already exists in the vault.
    pub conflicts: Vec<usize>,
    /// Decisions collected while asking (item index -> decision).
    pub decisions: HashMap<usize, ConflictDecision>,
    /// Position in `conflicts` while asking; None when not asking.
    pub asking: Option<usize>,
}

pub fn import(ui: &mut Ui, env: &mut Env, f: &mut ImportForm) -> Option<Nav> {
    if let Some(p) = f.slot.take() {
        f.path = p.display().to_string();
        f.parsed = None;
        f.asking = None;
    }
    let mut nav = None;
    ui.horizontal(|ui| {
        heading(ui, "Import from others");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button("Close").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
        });
    });
    egui::ScrollArea::vertical().auto_shrink([false, false]).show(ui, |ui| {
        card(ui, |ui| {
            field_label(ui, "Source: Enpass (unencrypted JSON export)");
            muted(ui, "Trashed and archived items are not imported. Folders become workspaces.");
            ui.horizontal(|ui| {
                ui.add(crate::ui::widgets::input(&mut f.path).hint_text("Enpass .json file").desired_width(ui.available_width() - 90.0));
                if ui.button("Browse…").clicked() {
                    f.slot.pick_open(env.repaint.clone());
                }
            });
            field_label(ui, "If an entry with the same title already exists");
            ui.radio_value(&mut f.policy, Policy::Overwrite, "Overwrite the one in the vault");
            ui.radio_value(&mut f.policy, Policy::Skip, "Skip it (exclude from import)");
            ui.radio_value(&mut f.policy, Policy::Ask, "Ask me every time");
            if ui.button("Read file").clicked() {
                read_file(env, f);
            }
        });

        let Some(parsed) = f.parsed.as_ref() else { return };
        let (n_items, n_trashed, n_archived) = (parsed.items.len(), parsed.skipped_trashed, parsed.skipped_archived);
        card(ui, |ui| {
            ui.colored_label(
                theme::OK,
                format!(
                    "{} items to import ({} trashed and {} archived skipped), {} with a title already in the vault",
                    n_items,
                    n_trashed,
                    n_archived,
                    f.conflicts.len()
                ),
            );
            match f.asking {
                Some(pos) => ask_conflict(ui, f, pos),
                None => {
                    if primary_button(ui, "Import").clicked() {
                        if f.policy == Policy::Ask && !f.conflicts.is_empty() {
                            f.decisions.clear();
                            f.asking = Some(0);
                        } else {
                            nav = run_import(env, f);
                        }
                    }
                }
            }
        });
        if f.asking.is_some_and(|p| p >= f.conflicts.len()) {
            nav = run_import(env, f);
        }
    });
    nav
}

/// Shows the duplicate at `pos` and records the user's answer.
fn ask_conflict(ui: &mut Ui, f: &mut ImportForm, pos: usize) {
    let Some(&idx) = f.conflicts.get(pos) else {
        return;
    };
    let title = f
        .parsed
        .as_ref()
        .map(|p| p.items[idx].title.clone())
        .unwrap_or_default();
    field_label(
        ui,
        &format!("Duplicate {} of {}", pos + 1, f.conflicts.len()),
    );
    ui.label(format!("An entry titled \"{title}\" already exists."));

    let answer = ui
        .horizontal(|ui| {
            let mut a = None;
            if ui.button("Skip").clicked() {
                a = Some((ConflictDecision::Skip, false));
            }
            if ui.button("Skip all").clicked() {
                a = Some((ConflictDecision::Skip, true));
            }
            if ui.button("Overwrite").clicked() {
                a = Some((ConflictDecision::Overwrite, false));
            }
            if ui.button("Overwrite all").clicked() {
                a = Some((ConflictDecision::Overwrite, true));
            }
            a
        })
        .inner;

    let Some((decision, all)) = answer else {
        return;
    };
    let upto = if all { f.conflicts.len() } else { pos + 1 };
    for &i in &f.conflicts[pos..upto] {
        f.decisions.insert(i, decision);
    }
    f.asking = Some(upto);
}

/// Reads and parses the chosen Enpass file.
fn read_file(env: &mut Env, f: &mut ImportForm) {
    f.asking = None;
    f.parsed = None;
    let text = match std::fs::read_to_string(clean_path(&f.path)) {
        Ok(t) => t,
        Err(e) => return env.toasts.err(format!("Cannot read file: {e}")),
    };
    match parse_enpass(&text) {
        Ok(p) => {
            f.conflicts = find_conflicts(&env.session.vault(), &p.items);
            f.parsed = Some(p);
        }
        Err(e) => env.toasts.err(format!("Import failed: {e}")),
    }
}

/// Applies the import with the chosen policy and saves the vault.
fn run_import(env: &mut Env, f: &mut ImportForm) -> Option<Nav> {
    let parsed = f.parsed.take()?;
    f.asking = None;
    let policy = f.policy;
    let decisions = std::mem::take(&mut f.decisions);
    let mut decide = |idx: usize, _: &ImportItem| match policy {
        Policy::Overwrite => ConflictDecision::Overwrite,
        Policy::Skip => ConflictDecision::Skip,
        Policy::Ask => decisions
            .get(&idx)
            .copied()
            .unwrap_or(ConflictDecision::Skip),
    };
    let s = apply_import(&mut env.session.vault(), &parsed.items, &mut decide);
    env.session.mark_dirty();
    if let Err(e) = env.session.flush() {
        env.toasts.err(format!("Save failed: {e}"));
        return None;
    }
    env.toasts.ok(format!(
        "Imported: {} created, {} overwritten, {} skipped duplicates, {} workspaces created",
        s.created, s.overwritten, s.skipped_duplicates, s.workspaces_created
    ));
    Some(Nav::To(View::Welcome))
}
