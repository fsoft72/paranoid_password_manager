//! Backup export / import (`.zip` plain, `.xzip` encrypted — same files as the Flutter app).

use super::widgets::*;
use super::{Env, Nav};
use crate::dialogs::PathSlot;
use crate::theme;
use crate::view::{Confirm, ConfirmAction, View};
use eframe::egui::{self, Ui};
use paranoid_core::backup::*;

#[derive(Default)]
pub struct BackupForm {
    pub export_pw: String,
    pub export_pw2: String,
    pub export_path: String,
    pub export_slot: PathSlot,
    pub show: bool,
    pub import_path: String,
    pub import_pw: String,
    pub import_slot: PathSlot,
    pub loaded: Option<Box<BackupData>>,
    pub summary: String,
}

pub fn backup(ui: &mut Ui, env: &mut Env, f: &mut BackupForm) -> Option<Nav> {
    if let Some(p) = f.export_slot.take() {
        f.export_path = p.display().to_string();
    }
    if let Some(p) = f.import_slot.take() {
        f.import_path = p.display().to_string();
        f.loaded = None;
    }
    let mut nav = None;
    ui.horizontal(|ui| {
        heading(ui, "Backup");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button("Close").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
        });
    });
    egui::ScrollArea::vertical().auto_shrink([false, false]).show(ui, |ui| {
        card(ui, |ui| {
            field_label(ui, "Export");
            muted(ui, "Without a password the .zip contains your data in CLEAR TEXT. With a password it is saved as an encrypted .xzip.");
            secret_input(ui, &mut f.export_pw, &mut f.show, "Backup password (optional)");
            if !f.export_pw.is_empty() {
                let mut hidden = f.export_pw2.clone();
                ui.add(egui::TextEdit::singleline(&mut hidden).password(!f.show).hint_text("Repeat password").desired_width(f32::INFINITY));
                f.export_pw2 = hidden;
            }
            let ext = if f.export_pw.is_empty() { "zip" } else { "xzip" };
            ui.horizontal(|ui| {
                ui.add(egui::TextEdit::singleline(&mut f.export_path).hint_text(format!("paranoid-export.{ext}")).desired_width(ui.available_width() - 206.0));
                if ui.button("Browse…").clicked() {
                    f.export_slot.pick_save(&format!("paranoid-export.{ext}"), env.repaint.clone());
                }
                if primary_button(ui, "Export").clicked() {
                    do_export(env, f);
                }
            });
        });
        card(ui, |ui| {
            field_label(ui, "Import");
            muted(ui, "Replaces your passwords (and tokens / workspaces if present in the backup). Templates are merged.");
            ui.horizontal(|ui| {
                ui.add(egui::TextEdit::singleline(&mut f.import_path).hint_text(".zip or .xzip file").desired_width(ui.available_width() - 206.0));
                if ui.button("Browse…").clicked() {
                    f.import_slot.pick_open(env.repaint.clone());
                }
            });
            ui.add(egui::TextEdit::singleline(&mut f.import_pw).password(true).hint_text("Password (for .xzip)").desired_width(f32::INFINITY));
            if ui.button("Read backup").clicked() {
                match std::fs::read(clean_path(&f.import_path)).map_err(|e| e.to_string()).and_then(|b| read_backup(&b, Some(&f.import_pw)).map_err(|e| e.to_string())) {
                    Ok(d) => {
                        f.summary = format!(
                            "{} passwords, {} templates, {} tokens, {} workspaces",
                            d.entries.len(),
                            d.templates.len(),
                            d.otp.as_ref().map_or(0, Vec::len),
                            d.workspaces.as_ref().map_or(0, Vec::len)
                        );
                        f.loaded = Some(Box::new(d));
                    }
                    Err(e) => {
                        f.loaded = None;
                        env.toasts.err(format!("Cannot read backup: {e}"));
                    }
                }
            }
            if f.loaded.is_some() {
                ui.colored_label(theme::OK, format!("Backup contains {}", f.summary));
                if danger_button(ui, "Replace my data with this backup").clicked() {
                    let data = f.loaded.take().unwrap();
                    *env.confirm = Some(Confirm {
                        title: "Import backup".into(),
                        body: format!("This replaces your current passwords with the {}. Continue?", f.summary),
                        action: ConfirmAction::ApplyBackup(data),
                    });
                }
            }
        });
    });
    nav
}

fn do_export(env: &mut Env, f: &mut BackupForm) {
    if !f.export_pw.is_empty() && f.export_pw != f.export_pw2 {
        env.toasts.err("The two passwords do not match");
        return;
    }
    if f.export_path.trim().is_empty() {
        env.toasts.err("Choose a destination file first");
        return;
    }
    let bytes = create_backup(&env.session.vault(), Some(&f.export_pw));
    match bytes
        .map_err(|e| e.to_string())
        .and_then(|b| std::fs::write(clean_path(&f.export_path), b).map_err(|e| e.to_string()))
    {
        Ok(()) => {
            env.toasts.ok("Backup exported");
            f.export_pw.clear();
            f.export_pw2.clear();
        }
        Err(e) => env.toasts.err(format!("Export failed: {e}")),
    }
}
