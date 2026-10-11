//! Password entries: read-only view and edit form.

use super::widgets::*;
use super::{Env, Nav};
use crate::dialogs::PathSlot;
use crate::view::{Confirm, ConfirmAction, View};
use crate::{icons, theme};
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use eframe::egui::{self, Color32, RichText, Ui};
use paranoid_core::model::*;
use paranoid_core::security::generate_password;
use std::collections::HashSet;

pub struct EntryViewState {
    pub id: String,
    pub reveal: HashSet<String>,
    pub save_slot: PathSlot,
    pub save_field: Option<String>,
}

impl EntryViewState {
    pub fn new(id: &str) -> Self {
        Self {
            id: id.to_string(),
            reveal: HashSet::new(),
            save_slot: PathSlot::default(),
            save_field: None,
        }
    }
}

pub fn show_entry(ui: &mut Ui, env: &mut Env, st: &mut EntryViewState) -> Option<Nav> {
    let (entry, template) = {
        let v = env.session.vault();
        let Some(e) = v.entry(&st.id).cloned() else {
            return Some(Nav::To(View::Welcome));
        };
        let t = v.template(&e.id_template).cloned();
        (e, t)
    };
    let mut nav = None;

    // Pending "save attachment" dialog result
    if let (Some(path), Some(fid)) = (st.save_slot.take(), st.save_field.clone()) {
        match B64
            .decode(entry.value(&fid))
            .map(|b| std::fs::write(&path, b))
        {
            Ok(Ok(())) => env.toasts.ok(format!("Saved to {}", path.display())),
            _ => env.toasts.err("Cannot save the attached file"),
        }
    }

    ui.horizontal(|ui| {
        icon_badge(ui, entry.icon.as_deref(), entry.icon_color.as_deref(), 44.0);
        ui.vertical(|ui| {
            heading(ui, &entry.title);
            let tname = template
                .as_ref()
                .map(|t| t.name.clone())
                .unwrap_or_else(|| "Missing template".into());
            muted(ui, &tname);
        });
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if danger_button(ui, "Delete").clicked() {
                *env.confirm = Some(Confirm {
                    title: "Delete entry".into(),
                    body: format!("Delete \"{}\"? This cannot be undone.", entry.title),
                    action: ConfirmAction::DeleteEntry(entry.id.clone()),
                });
            }
            if primary_button(ui, "Edit").clicked() {
                nav = Some(Nav::To(View::EditEntry(Box::new(EntryForm::edit(
                    entry.clone(),
                )))));
            }
        });
    });

    // workspaces chips
    {
        let v = env.session.vault();
        let names: Vec<String> = entry
            .workspace_ids
            .iter()
            .filter_map(|id| v.workspace(id).map(|w| w.name.clone()))
            .collect();
        if !names.is_empty() {
            ui.horizontal_wrapped(|ui| {
                for n in names {
                    ui.label(
                        RichText::new(format!("  {n}  "))
                            .background_color(theme::INPUT_FILL_BLUE)
                            .color(theme::SECONDARY)
                            .size(12.0),
                    );
                }
            });
        }
    }
    ui.add_space(6.0);

    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
            let mut fields: Vec<(FieldDescription, bool)> = vec![];
            if let Some(t) = &template {
                fields.extend(t.fields.iter().cloned().map(|f| (f, false)));
            }
            fields.extend(entry.custom_fields.iter().cloned().map(|f| (f, true)));
            let visible = visible_fields(&entry, fields.into_iter().map(|(f, _)| f).collect());
            for f in &visible {
                field_row(ui, env, st, &entry, f);
            }
            if visible.is_empty() {
                muted(ui, "This entry has no values.");
            }
        });
    nav
}

/// Keeps only fields that have a value, plus section headers that are
/// followed by at least one kept field.
fn visible_fields(entry: &VaultEntry, fields: Vec<FieldDescription>) -> Vec<FieldDescription> {
    let mut out: Vec<FieldDescription> = vec![];
    let mut pending_section: Option<FieldDescription> = None;
    for f in fields {
        if f.field_type == FieldType::SECTION {
            pending_section = Some(f);
            continue;
        }
        if entry.value(&f.id).is_empty() {
            continue;
        }
        out.extend(pending_section.take());
        out.push(f);
    }
    out
}

fn field_row(
    ui: &mut Ui,
    env: &mut Env,
    st: &mut EntryViewState,
    entry: &VaultEntry,
    f: &FieldDescription,
) {
    if f.field_type == FieldType::SECTION {
        ui.add_space(10.0);
        ui.label(
            RichText::new(&f.name)
                .color(theme::PRIMARY)
                .size(15.0)
                .strong(),
        );
        ui.separator();
        return;
    }
    let value = entry.value(&f.id);
    card(ui, |ui| {
        ui.horizontal(|ui| {
            ui.vertical(|ui| {
                field_label(ui, &f.name);
                if f.field_type == FieldType::FILE {
                    if value.is_empty() {
                        muted(ui, "No file attached");
                    } else {
                        let bytes = B64.decode(value).map(|b| b.len()).unwrap_or(0);
                        ui.label(format!("File attached ({:.1} KB)", bytes as f64 / 1024.0));
                    }
                } else if f.sensitive && !st.reveal.contains(&f.id) {
                    ui.label(RichText::new("••••••••••").size(15.0));
                } else if f.field_type == FieldType::URL || f.url {
                    ui.hyperlink_to(value, normalize_url(value));
                } else {
                    ui.add(
                        egui::Label::new(RichText::new(value).size(15.0))
                            .selectable(true)
                            .wrap(),
                    );
                }
            });
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if f.field_type == FieldType::FILE {
                    if !value.is_empty() && icon_button(ui, "💾", "Save file…").clicked() {
                        st.save_field = Some(f.id.clone());
                        st.save_slot.pick_save(&f.name, env.repaint.clone());
                    }
                    return;
                }
                if value.is_empty() {
                    return;
                }
                copy_button(ui, env, value, f.sensitive, &f.name);
                if f.sensitive {
                    let shown = st.reveal.contains(&f.id);
                    if icon_button(
                        ui,
                        if shown { "🙈" } else { "👁" },
                        if shown { "Hide" } else { "Show" },
                    )
                    .clicked()
                    {
                        if shown {
                            st.reveal.remove(&f.id);
                        } else {
                            st.reveal.insert(f.id.clone());
                        }
                    }
                }
                if (f.field_type == FieldType::URL || f.url)
                    && icon_button(ui, "↗", "Open in browser").clicked()
                {
                    let _ = open::that(normalize_url(value));
                }
            });
        });
    });
}

pub fn normalize_url(v: &str) -> String {
    let t = v.trim();
    if t.contains("://") {
        t.to_string()
    } else {
        format!("https://{t}")
    }
}

// ---------------------------------------------------------------------------
// Edit form
// ---------------------------------------------------------------------------

pub struct NewField {
    pub name: String,
    pub kind: &'static str,
    pub sensitive: bool,
}

impl Default for NewField {
    fn default() -> Self {
        Self {
            name: String::new(),
            kind: FieldType::TEXT,
            sensitive: false,
        }
    }
}

pub struct GeneratorState {
    pub field: String,
    pub len: usize,
    pub upper: bool,
    pub digits: bool,
    pub symbols: bool,
    pub preview: String,
}

pub struct EntryForm {
    pub entry: VaultEntry,
    pub is_new: bool,
    pub show: HashSet<String>,
    pub new_field: NewField,
    pub icon_picker: bool,
    pub gen: Option<GeneratorState>,
    pub attach_slot: PathSlot,
    pub attach_field: Option<String>,
    pub error: Option<String>,
}

impl EntryForm {
    pub fn new_entry(template_id: &str, workspace: &str) -> Self {
        let mut e = VaultEntry::new("", template_id);
        if !workspace.is_empty() {
            e.workspace_ids.push(workspace.to_string());
        }
        Self::wrap(e, true)
    }

    pub fn edit(entry: VaultEntry) -> Self {
        Self::wrap(entry, false)
    }

    fn wrap(entry: VaultEntry, is_new: bool) -> Self {
        Self {
            entry,
            is_new,
            show: HashSet::new(),
            new_field: NewField::default(),
            icon_picker: false,
            gen: None,
            attach_slot: PathSlot::default(),
            attach_field: None,
            error: None,
        }
    }
}

pub fn edit_entry(ui: &mut Ui, env: &mut Env, form: &mut EntryForm) -> Option<Nav> {
    let mut nav = None;
    let (templates, workspaces, template) = {
        let v = env.session.vault();
        (
            v.templates
                .iter()
                .map(|t| (t.id.clone(), t.name.clone()))
                .collect::<Vec<_>>(),
            v.workspaces
                .iter()
                .map(|w| (w.id.clone(), w.name.clone()))
                .collect::<Vec<_>>(),
            v.template(&form.entry.id_template).cloned(),
        )
    };

    // attachment picked?
    if let (Some(path), Some(fid)) = (form.attach_slot.take(), form.attach_field.clone()) {
        match std::fs::read(&path) {
            Ok(b) if b.len() <= 20 * 1024 * 1024 => {
                form.entry.values.insert(fid, B64.encode(b));
            }
            Ok(_) => env.toasts.err("File too large (max 20 MB)"),
            Err(e) => env.toasts.err(format!("Cannot read file: {e}")),
        }
    }

    ui.horizontal(|ui| {
        heading(
            ui,
            if form.is_new {
                "New entry"
            } else {
                "Edit entry"
            },
        );
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if primary_button(ui, "Save").clicked() {
                nav = save_entry(env, form);
            }
            if ui.button("Cancel").clicked() {
                nav = Some(Nav::To(if form.is_new {
                    View::Welcome
                } else {
                    View::Entry(EntryViewState::new(&form.entry.id))
                }));
            }
        });
    });
    if let Some(e) = &form.error {
        ui.colored_label(theme::ERROR, e);
    }

    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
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
            field_label(ui, "Title");
            text_input(ui, &mut form.entry.title, "Title");
            field_label(ui, "Template");
            let current = templates
                .iter()
                .find(|t| t.0 == form.entry.id_template)
                .map(|t| t.1.clone())
                .unwrap_or_else(|| "Missing template".into());
            egui::ComboBox::from_id_salt("tpl")
                .selected_text(current)
                .width(260.0)
                .show_ui(ui, |ui| {
                    for (id, name) in &templates {
                        ui.selectable_value(&mut form.entry.id_template, id.clone(), name);
                    }
                });
            ui.add_space(6.0);

            let mut fields: Vec<(FieldDescription, bool)> = vec![];
            if let Some(t) = &template {
                fields.extend(t.fields.iter().cloned().map(|f| (f, false)));
            }
            fields.extend(form.entry.custom_fields.iter().cloned().map(|f| (f, true)));
            let mut remove_custom: Option<String> = None;
            for (f, custom) in &fields {
                if edit_field(ui, env, form, f, *custom) {
                    remove_custom = Some(f.id.clone());
                }
            }
            if let Some(id) = remove_custom {
                form.entry.custom_fields.retain(|f| f.id != id);
                form.entry.values.shift_remove(&id);
            }

            ui.add_space(8.0);
            card(ui, |ui| {
                field_label(ui, "Add custom field");
                ui.horizontal(|ui| {
                    ui.add(
                        crate::ui::widgets::input(&mut form.new_field.name)
                            .hint_text("Field name")
                            .desired_width(160.0),
                    );
                    egui::ComboBox::from_id_salt("newft")
                        .selected_text(form.new_field.kind)
                        .show_ui(ui, |ui| {
                            for (label, kind) in FieldType::ALL {
                                ui.selectable_value(&mut form.new_field.kind, kind, label);
                            }
                        });
                    ui.checkbox(&mut form.new_field.sensitive, "Sensitive");
                    if ui.button("Add").clicked() && !form.new_field.name.trim().is_empty() {
                        let nf = std::mem::take(&mut form.new_field);
                        form.entry.add_custom_field(FieldDescription::new(
                            nf.name.trim(),
                            nf.kind,
                            nf.sensitive,
                        ));
                    }
                });
            });

            if !workspaces.is_empty() {
                ui.add_space(8.0);
                field_label(ui, "Workspaces");
                for (id, name) in &workspaces {
                    let mut on = form.entry.workspace_ids.contains(id);
                    if ui.checkbox(&mut on, name).changed() {
                        if on {
                            form.entry.workspace_ids.push(id.clone());
                        } else {
                            form.entry.workspace_ids.retain(|x| x != id);
                        }
                    }
                }
            }
        });

    icon_picker_window(
        ui.ctx(),
        &mut form.icon_picker,
        &mut form.entry.icon,
        &mut form.entry.icon_color,
    );
    password_generator_window(ui.ctx(), form);
    nav
}

fn edit_field(
    ui: &mut Ui,
    env: &mut Env,
    form: &mut EntryForm,
    f: &FieldDescription,
    custom: bool,
) -> bool {
    let mut remove = false;
    if f.field_type == FieldType::SECTION {
        ui.add_space(10.0);
        ui.horizontal(|ui| {
            ui.label(
                RichText::new(&f.name)
                    .color(theme::PRIMARY)
                    .size(15.0)
                    .strong(),
            );
            if custom && icon_button(ui, "🗑", "Remove field").clicked() {
                remove = true;
            }
        });
        ui.separator();
        return remove;
    }
    ui.horizontal(|ui| {
        field_label(ui, &f.name);
        if f.required {
            ui.label(RichText::new("*").color(theme::ERROR));
        }
        if custom && icon_button(ui, "🗑", "Remove field").clicked() {
            remove = true;
        }
    });
    if f.field_type == FieldType::FILE {
        ui.horizontal(|ui| {
            let has = !form.entry.value(&f.id).is_empty();
            if ui
                .button(if has {
                    "Replace file…"
                } else {
                    "Select file…"
                })
                .clicked()
            {
                form.attach_field = Some(f.id.clone());
                form.attach_slot.pick_open(env.repaint.clone());
            }
            if has {
                muted(ui, "File selected");
                if ui.button("Clear").clicked() {
                    form.entry.values.insert(f.id.clone(), String::new());
                }
            }
        });
        return remove;
    }
    let val = form.entry.values.entry(f.id.clone()).or_default();
    if f.sensitive {
        let mut show = form.show.contains(&f.id);
        ui.horizontal(|ui| {
            let w = ui.available_width() - 92.0;
            ui.add(
                crate::ui::widgets::input(val)
                    .password(!show)
                    .desired_width(w),
            );
            if icon_button(ui, if show { "🙈" } else { "👁" }, "Show/hide").clicked() {
                show = !show;
            }
            if icon_button(ui, "🎲", "Generate password").clicked() {
                form.gen = Some(GeneratorState {
                    field: f.id.clone(),
                    len: 20,
                    upper: true,
                    digits: true,
                    symbols: true,
                    preview: generate_password(20, true, true, true),
                });
            }
        });
        if show {
            form.show.insert(f.id.clone());
        } else {
            form.show.remove(&f.id);
        }
    } else {
        let hint = match f.field_type.as_str() {
            FieldType::DATE => "YYYY-MM-DD",
            FieldType::URL => "https://…",
            _ => "",
        };
        text_input(ui, val, hint);
        if f.field_type == FieldType::NUMBER {
            val.retain(|c| c.is_ascii_digit() || matches!(c, '.' | '-' | '+' | ','));
        }
    }
    remove
}

fn save_entry(env: &mut Env, form: &mut EntryForm) -> Option<Nav> {
    form.error = None;
    if form.entry.title.trim().is_empty() {
        form.error = Some("Title is required".into());
        return None;
    }
    let missing = {
        let v = env.session.vault();
        v.template(&form.entry.id_template).and_then(|t| {
            t.fields
                .iter()
                .find(|f| {
                    f.required
                        && f.field_type != FieldType::SECTION
                        && form.entry.value(&f.id).trim().is_empty()
                })
                .map(|f| f.name.clone())
        })
    };
    if let Some(m) = missing {
        form.error = Some(format!("Field \"{m}\" is required"));
        return None;
    }
    form.entry.title = form.entry.title.trim().to_string();
    let id = env.session.vault().add_entry(form.entry.clone());
    env.session.mark_dirty();
    env.toasts.ok("Entry saved");
    Some(Nav::To(View::Entry(EntryViewState::new(&id))))
}

/// Icon + colour chooser shared by entries, OTP tokens and templates.
pub fn icon_picker_window(
    ctx: &egui::Context,
    open: &mut bool,
    icon: &mut Option<String>,
    color: &mut Option<String>,
) {
    if !*open {
        return;
    }
    let mut close = false;
    modal(ctx, "Select icon", |ui| {
        ui.set_min_width(460.0);
        ui.horizontal(|ui| {
            ui.label("Color");
            let mut rgb = color
                .as_deref()
                .and_then(theme::parse_hex_color)
                .unwrap_or(theme::PRIMARY);
            let mut arr = [rgb.r(), rgb.g(), rgb.b()];
            if ui.color_edit_button_srgb(&mut arr).changed() {
                rgb = Color32::from_rgb(arr[0], arr[1], arr[2]);
                *color = Some(theme::to_hex(rgb));
            }
            if ui.button("Reset color").clicked() {
                *color = None;
            }
            if ui.button("No icon").clicked() {
                *icon = None;
                *color = None;
            }
        });
        egui::ScrollArea::vertical()
            .max_height(360.0)
            .show(ui, |ui| {
                for cat in icons::categories() {
                    ui.label(RichText::new(cat).color(theme::SECONDARY).strong());
                    ui.horizontal_wrapped(|ui| {
                        for i in icons::ICONS.iter().filter(|i| i.category == cat) {
                            let selected = icon.as_deref() == Some(i.key);
                            let b = egui::Button::new(RichText::new(i.glyph).size(18.0))
                                .min_size(egui::vec2(44.0, 38.0))
                                .selected(selected);
                            if ui.add(b).on_hover_text(i.key).clicked() {
                                *icon = Some(i.key.to_string());
                            }
                        }
                    });
                }
            });
        ui.separator();
        if primary_button(ui, "Done").clicked() {
            close = true;
        }
    });
    if close {
        *open = false;
    }
}

fn password_generator_window(ctx: &egui::Context, form: &mut EntryForm) {
    let Some(g) = &mut form.gen else { return };
    let (mut apply, mut cancel) = (false, false);
    modal(ctx, "Password generator", |ui| {
        ui.add(egui::Slider::new(&mut g.len, 8..=64).text("Length"));
        let mut changed = false;
        changed |= ui.checkbox(&mut g.upper, "Uppercase").changed();
        changed |= ui.checkbox(&mut g.digits, "Digits").changed();
        changed |= ui.checkbox(&mut g.symbols, "Symbols").changed();
        if changed || ui.button("Regenerate").clicked() {
            g.preview = generate_password(g.len, g.upper, g.digits, g.symbols);
        }
        ui.label(RichText::new(&g.preview).monospace().size(15.0));
        ui.horizontal(|ui| {
            if primary_button(ui, "Use").clicked() {
                apply = true;
            }
            if ui.button("Cancel").clicked() {
                cancel = true;
            }
        });
    });
    if apply {
        let (field, pw) = (g.field.clone(), g.preview.clone());
        form.entry.values.insert(field.clone(), pw);
        form.show.insert(field);
        form.gen = None;
    } else if cancel {
        form.gen = None;
    }
}
