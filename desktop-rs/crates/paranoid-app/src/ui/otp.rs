//! 2FA tokens: list with live codes, edit form, import/export tools.

use super::entry::icon_picker_window;
use super::widgets::*;
use super::{Env, Nav};
use crate::dialogs::PathSlot;
use crate::theme;
use crate::view::{Confirm, ConfirmAction, View};
use eframe::egui::{self, RichText, Ui};
use paranoid_core::model::*;
use paranoid_core::otp::*;

/// Token list shown in the left panel of the 2FA tab.
pub fn otp_list(ui: &mut Ui, env: &mut Env, search: &str) -> Option<Nav> {
    let mut nav = None;
    let rows: Vec<OtpEntry> = {
        let v = env.session.vault();
        let ws = env.workspace.clone();
        let mut r: Vec<OtpEntry> = v
            .otp
            .iter()
            .filter(|e| ws.is_empty() || e.workspace_ids.contains(&ws))
            .filter(|e| search.trim().is_empty() || e.matches(search))
            .cloned()
            .collect();
        r.sort_by(|a, b| {
            a.order.cmp(&b.order).then(
                a.service_name
                    .to_lowercase()
                    .cmp(&b.service_name.to_lowercase()),
            )
        });
        r
    };
    if rows.is_empty() {
        ui.add_space(20.0);
        ui.vertical_centered(|ui| muted(ui, "No tokens yet. Use “+ New token”."));
    }
    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
            for e in &rows {
                let code = generate_totp(e);
                let left = seconds_remaining(e.period);
                let resp = card_resp(ui, |ui| {
                    ui.horizontal(|ui| {
                        super::widgets::icon_badge(
                            ui,
                            e.icon.as_deref(),
                            e.icon_color.as_deref(),
                            36.0,
                        );
                        ui.vertical(|ui| {
                            ui.spacing_mut().item_spacing.y = 2.0;
                            ui.label(super::widgets::semibold(e.service_name.clone(), 14.0));
                            if !e.username.is_empty() {
                                muted(ui, &e.username);
                            }
                            ui.label(RichText::new(&code).monospace().size(22.0).color(
                                if left <= 5 {
                                    theme::ERROR
                                } else {
                                    theme::TERTIARY
                                },
                            ));
                            // Time left in the current period, as a thin bar.
                            let (bar, _) =
                                ui.allocate_exact_size(egui::vec2(96.0, 3.0), egui::Sense::hover());
                            let frac = (left as f32 / e.period.max(1) as f32).clamp(0.0, 1.0);
                            ui.painter().rect_filled(
                                bar,
                                egui::CornerRadius::same(1),
                                theme::FIELD_ROW_BORDER,
                            );
                            let mut fill = bar;
                            fill.set_width(bar.width() * frac);
                            ui.painter().rect_filled(
                                fill,
                                egui::CornerRadius::same(1),
                                if left <= 5 {
                                    theme::ERROR
                                } else {
                                    theme::PRIMARY
                                },
                            );
                        });
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            if icon_button(ui, "🗑", "Delete").clicked() {
                                *env.confirm = Some(Confirm {
                                    title: "Delete token".into(),
                                    body: format!("Delete the token for \"{}\"?", e.service_name),
                                    action: ConfirmAction::DeleteOtp(e.id.clone()),
                                });
                            }
                            if icon_button(ui, "✏", "Edit").clicked() {
                                nav = Some(Nav::To(View::EditOtp(Box::new(OtpForm::edit(
                                    e.clone(),
                                )))));
                            }
                            ui.label(RichText::new(format!("{left}s")).color(if left <= 5 {
                                theme::ERROR
                            } else {
                                theme::MUTED
                            }));
                        });
                    });
                });
                if resp
                    .response
                    .interact(egui::Sense::click())
                    .on_hover_text("Click to copy the code")
                    .clicked()
                {
                    env.copy(&code.replace(' ', ""), true);
                    env.toasts.info("Code copied");
                }
            }
        });
    ui.ctx()
        .request_repaint_after(std::time::Duration::from_millis(500));
    nav
}

pub struct OtpForm {
    pub entry: OtpEntry,
    pub is_new: bool,
    pub show_secret: bool,
    pub uri: String,
    pub icon_picker: bool,
    /// Text typed in the workspace tag input.
    pub ws_query: String,
    pub error: Option<String>,
}

impl OtpForm {
    pub fn new_token(workspace: &str) -> Self {
        let mut e = OtpEntry::new("", "");
        if !workspace.is_empty() {
            e.workspace_ids.push(workspace.to_string());
        }
        Self {
            entry: e,
            is_new: true,
            show_secret: false,
            uri: String::new(),
            icon_picker: false,
            ws_query: String::new(),
            error: None,
        }
    }
    pub fn edit(entry: OtpEntry) -> Self {
        Self {
            entry,
            is_new: false,
            show_secret: false,
            uri: String::new(),
            icon_picker: false,
            ws_query: String::new(),
            error: None,
        }
    }
}

pub fn edit_otp(ui: &mut Ui, env: &mut Env, form: &mut OtpForm) -> Option<Nav> {
    let mut nav = None;
    let workspaces: Vec<(String, String)> = env
        .session
        .vault()
        .workspaces
        .iter()
        .map(|w| (w.id.clone(), w.name.clone()))
        .collect();
    ui.horizontal(|ui| {
        heading(
            ui,
            if form.is_new {
                "New token"
            } else {
                "Edit token"
            },
        );
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if primary_button(ui, "Save").clicked() {
                nav = save_otp(env, form);
            }
            if ui.button("Cancel").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
        });
    });
    if let Some(e) = &form.error {
        ui.colored_label(theme::ERROR, e);
    }
    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
            if form.is_new {
                card(ui, |ui| {
                    field_label(ui, "Paste an otpauth:// link");
                    ui.horizontal(|ui| {
                        ui.add(
                            crate::ui::widgets::input(&mut form.uri)
                                .hint_text("otpauth://totp/…")
                                .desired_width(ui.available_width() - 96.0),
                        );
                        if ui.button("Fill").clicked() {
                            match parse_otpauth_uri(&form.uri) {
                                Some(p) => {
                                    let (id, ws, ic, col) = (
                                        form.entry.id.clone(),
                                        form.entry.workspace_ids.clone(),
                                        form.entry.icon.clone(),
                                        form.entry.icon_color.clone(),
                                    );
                                    form.entry = OtpEntry {
                                        id,
                                        workspace_ids: ws,
                                        icon: ic,
                                        icon_color: col,
                                        ..p
                                    };
                                    form.uri.clear();
                                    form.error = None;
                                }
                                None => form.error = Some("Not a valid otpauth://totp link".into()),
                            }
                        }
                    });
                });
            }
            ui.horizontal(|ui| {
                icon_badge(
                    ui,
                    form.entry.icon.as_deref(),
                    form.entry.icon_color.as_deref(),
                    40.0,
                );
                if ui.button("Change icon…").clicked() {
                    form.icon_picker = true;
                }
            });
            field_label(ui, "Service");
            text_input(ui, &mut form.entry.service_name, "e.g. GitHub");
            field_label(ui, "Account / username");
            text_input(ui, &mut form.entry.username, "optional");
            field_label(ui, "Secret (base32)");
            secret_input(
                ui,
                &mut form.entry.secret,
                &mut form.show_secret,
                "JBSWY3DPEHPK3PXP",
            );
            ui.horizontal(|ui| {
                ui.vertical(|ui| {
                    field_label(ui, "Algorithm");
                    egui::ComboBox::from_id_salt("alg")
                        .selected_text(form.entry.algorithm.as_str())
                        .show_ui(ui, |ui| {
                            for a in [
                                OtpAlgorithm::Sha1,
                                OtpAlgorithm::Sha256,
                                OtpAlgorithm::Sha512,
                            ] {
                                ui.selectable_value(&mut form.entry.algorithm, a, a.as_str());
                            }
                        });
                });
                ui.vertical(|ui| {
                    field_label(ui, "Digits");
                    egui::ComboBox::from_id_salt("dig")
                        .selected_text(form.entry.digits.to_string())
                        .show_ui(ui, |ui| {
                            for d in [6u32, 7, 8] {
                                ui.selectable_value(&mut form.entry.digits, d, d.to_string());
                            }
                        });
                });
                ui.vertical(|ui| {
                    field_label(ui, "Period (s)");
                    ui.add(egui::DragValue::new(&mut form.entry.period).range(10..=300));
                });
            });
            if !form.entry.secret.trim().is_empty() {
                ui.label(
                    RichText::new(format!("Preview: {}", generate_totp(&form.entry)))
                        .monospace()
                        .color(theme::TERTIARY),
                );
            }
            if !workspaces.is_empty() {
                ui.add_space(8.0);
                field_label(ui, "Workspaces");
                workspace_tags(
                    ui,
                    &mut form.entry.workspace_ids,
                    &workspaces,
                    &mut form.ws_query,
                );
            }
        });
    icon_picker_window(
        ui.ctx(),
        &mut form.icon_picker,
        &mut form.entry.icon,
        &mut form.entry.icon_color,
    );
    nav
}

fn save_otp(env: &mut Env, form: &mut OtpForm) -> Option<Nav> {
    form.error = None;
    let e = &mut form.entry;
    e.service_name = e.service_name.trim().to_string();
    e.secret = e
        .secret
        .split_whitespace()
        .collect::<String>()
        .to_uppercase();
    if e.service_name.is_empty() {
        form.error = Some("Service name is required".into());
        return None;
    }
    if generate_totp(e).starts_with('—') {
        form.error = Some("The secret is not valid base32".into());
        return None;
    }
    env.session.vault().add_otp(form.entry.clone());
    env.session.mark_dirty();
    env.toasts.ok("Token saved");
    Some(Nav::To(View::Welcome))
}

// ---------------------------------------------------------------------------
// Import / export
// ---------------------------------------------------------------------------

#[derive(Default)]
pub struct OtpToolsForm {
    pub uri: String,
    pub import_path: String,
    pub export_path: String,
    pub import_slot: PathSlot,
    pub export_slot: PathSlot,
}

pub fn otp_tools(ui: &mut Ui, env: &mut Env, f: &mut OtpToolsForm) -> Option<Nav> {
    if let Some(p) = f.import_slot.take() {
        f.import_path = p.display().to_string();
    }
    if let Some(p) = f.export_slot.take() {
        f.export_path = p.display().to_string();
    }
    let mut nav = None;
    ui.horizontal(|ui| {
        heading(ui, "Import / export tokens");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button("Close").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
        });
    });
    card(ui, |ui| {
        field_label(ui, "Add from an otpauth:// link");
        ui.horizontal(|ui| {
            ui.add(
                crate::ui::widgets::input(&mut f.uri)
                    .hint_text("otpauth://totp/…")
                    .desired_width(ui.available_width() - 96.0),
            );
            if ui.button("Add").clicked() {
                match parse_otpauth_uri(&f.uri) {
                    Some(mut e) => {
                        if !env.workspace.is_empty() {
                            e.workspace_ids.push(env.workspace.clone());
                        }
                        let n = env.session.vault().import_otp(vec![e]);
                        env.session.mark_dirty();
                        env.toasts.ok(if n == 1 {
                            "Token added"
                        } else {
                            "Token already present"
                        });
                        f.uri.clear();
                    }
                    None => env.toasts.err("Not a valid otpauth://totp link"),
                }
            }
        });
    });
    card(ui, |ui| {
        field_label(ui, "Import from a 2FAS backup (.json / .2fas)");
        ui.horizontal(|ui| {
            ui.add(
                crate::ui::widgets::input(&mut f.import_path)
                    .hint_text("path to file")
                    .desired_width(ui.available_width() - 206.0),
            );
            if ui.button("Browse…").clicked() {
                f.import_slot.pick_open(env.repaint.clone());
            }
            if ui.button("Import").clicked() {
                match std::fs::read_to_string(clean_path(&f.import_path))
                    .map_err(|e| e.to_string())
                    .and_then(|t| parse_2fas_json(&t).map_err(|e| e.to_string()))
                {
                    Ok(list) => {
                        let total = list.len();
                        let n = env.session.vault().import_otp(list);
                        if n > 0 {
                            env.session.mark_dirty();
                        }
                        env.toasts.ok(format!("Imported {n} of {total} tokens"));
                    }
                    Err(e) => env.toasts.err(format!("Import failed: {e}")),
                }
            }
        });
    });
    card(ui, |ui| {
        field_label(
            ui,
            "Export all tokens as 2FAS JSON (secrets are NOT encrypted)",
        );
        ui.horizontal(|ui| {
            ui.add(
                crate::ui::widgets::input(&mut f.export_path)
                    .hint_text("destination file")
                    .desired_width(ui.available_width() - 206.0),
            );
            if ui.button("Browse…").clicked() {
                f.export_slot
                    .pick_save("2fa_export.json", env.repaint.clone());
            }
            if ui.button("Export").clicked() {
                let list = env.session.vault().otp.clone();
                if list.is_empty() {
                    env.toasts.info("No tokens to export");
                } else {
                    match std::fs::write(clean_path(&f.export_path), build_2fas_json(&list)) {
                        Ok(()) => env.toasts.ok(format!("Exported {} tokens", list.len())),
                        Err(e) => env.toasts.err(format!("Export failed: {e}")),
                    }
                }
            }
        });
    });
    card(ui, |ui| {
        field_label(ui, "Danger zone");
        if danger_button(ui, "Delete all tokens").clicked() {
            *env.confirm = Some(Confirm {
                title: "Delete all tokens".into(),
                body: "All 2FA tokens will be deleted on this and every synced device.".into(),
                action: ConfirmAction::ClearOtp,
            });
        }
    });
    nav
}
