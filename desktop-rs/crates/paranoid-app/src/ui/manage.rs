//! Templates and workspaces management.

use super::entry::icon_picker_window;
use super::widgets::*;
use super::{Env, Nav};
use crate::theme;
use crate::view::{Confirm, ConfirmAction, View};
use eframe::egui::{self, RichText, Ui};
use paranoid_core::model::*;

// ---------------------------------------------------------------------------
// Templates
// ---------------------------------------------------------------------------

pub fn templates(ui: &mut Ui, env: &mut Env) -> Option<Nav> {
    let mut nav = None;
    let list: Vec<FormTemplate> = env.session.vault().templates.clone();
    ui.horizontal(|ui| {
        heading(ui, "Templates");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button("Close").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
            if primary_button(ui, "+ New template").clicked() {
                nav = Some(Nav::To(View::EditTemplate(Box::new(
                    TemplateForm::new_template(),
                ))));
            }
        });
    });
    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
            for t in &list {
                card(ui, |ui| {
                    ui.horizontal(|ui| {
                        icon_badge(ui, t.icon.as_deref(), t.icon_color.as_deref(), 36.0);
                        ui.vertical(|ui| {
                            ui.label(RichText::new(&t.name).strong());
                            muted(ui, &format!("{} fields", t.fields.len()));
                        });
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            if icon_button(ui, "🗑", "Delete").clicked() {
                                let used = env
                                    .session
                                    .vault()
                                    .template_in_use(&t.id)
                                    .map(str::to_string);
                                match used {
                                    Some(title) => {
                                        env.toasts.err(format!("Template in use by \"{title}\""))
                                    }
                                    None => {
                                        *env.confirm = Some(Confirm {
                                            title: "Delete template".into(),
                                            body: format!("Delete the template \"{}\"?", t.name),
                                            action: ConfirmAction::DeleteTemplate(t.id.clone()),
                                        })
                                    }
                                }
                            }
                            if icon_button(ui, "🗐", "Duplicate").clicked() {
                                env.session.vault().duplicate_template(&t.id);
                                env.session.mark_dirty();
                            }
                            if icon_button(ui, "✏", "Edit").clicked() {
                                nav = Some(Nav::To(View::EditTemplate(Box::new(
                                    TemplateForm::edit(t.clone()),
                                ))));
                            }
                            let star = if t.preferred { "★" } else { "☆" };
                            if icon_button(ui, star, "Preferred").clicked() {
                                let mut v = env.session.vault();
                                if let Some(x) = v.templates.iter_mut().find(|x| x.id == t.id) {
                                    x.preferred = !x.preferred;
                                    x.last_modified = now_ms();
                                }
                                drop(v);
                                env.session.mark_dirty();
                            }
                        });
                    });
                });
            }
        });
    nav
}

pub struct TemplateForm {
    pub tpl: FormTemplate,
    pub is_new: bool,
    pub icon_picker: bool,
    pub error: Option<String>,
}

impl TemplateForm {
    pub fn new_template() -> Self {
        let mut t = FormTemplate::new("");
        t.add("name", "text", false);
        Self {
            tpl: t,
            is_new: true,
            icon_picker: false,
            error: None,
        }
    }
    pub fn edit(tpl: FormTemplate) -> Self {
        Self {
            tpl,
            is_new: false,
            icon_picker: false,
            error: None,
        }
    }
}

pub fn edit_template(ui: &mut Ui, env: &mut Env, f: &mut TemplateForm) -> Option<Nav> {
    let mut nav = None;
    ui.horizontal(|ui| {
        heading(
            ui,
            if f.is_new {
                "New template"
            } else {
                "Edit template"
            },
        );
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if primary_button(ui, "Save").clicked() {
                if f.tpl.name.trim().is_empty() {
                    f.error = Some("Template name is required".into());
                } else if f.tpl.fields.iter().any(|x| x.name.trim().is_empty()) {
                    f.error = Some("Every field needs a name".into());
                } else {
                    f.tpl.name = f.tpl.name.trim().to_string();
                    for fd in &mut f.tpl.fields {
                        fd.name = fd.name.trim().to_lowercase();
                        fd.url = fd.field_type == FieldType::URL;
                    }
                    env.session.vault().add_template(f.tpl.clone());
                    env.session.mark_dirty();
                    env.toasts.ok("Template saved");
                    nav = Some(Nav::To(View::Templates));
                }
            }
            if ui.button("Cancel").clicked() {
                nav = Some(Nav::To(View::Templates));
            }
        });
    });
    if let Some(e) = &f.error {
        ui.colored_label(theme::ERROR, e);
    }
    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                icon_badge(ui, f.tpl.icon.as_deref(), f.tpl.icon_color.as_deref(), 40.0);
                if ui.button("Change icon…").clicked() {
                    f.icon_picker = true;
                }
            });
            field_label(ui, "Name");
            text_input(ui, &mut f.tpl.name, "Template name");
            ui.add_space(6.0);
            field_label(ui, "Fields");
            let n = f.tpl.fields.len();
            let (mut up, mut down, mut del): (Option<usize>, Option<usize>, Option<usize>) =
                (None, None, None);
            for i in 0..n {
                let fd = &mut f.tpl.fields[i];
                card(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.add(
                            egui::TextEdit::singleline(&mut fd.name)
                                .hint_text("field name")
                                .desired_width(170.0),
                        );
                        let label = FieldType::ALL
                            .iter()
                            .find(|x| x.1 == fd.field_type)
                            .map(|x| x.0)
                            .unwrap_or("text");
                        egui::ComboBox::from_id_salt(("ft", i))
                            .selected_text(label)
                            .width(120.0)
                            .show_ui(ui, |ui| {
                                for (l, k) in FieldType::ALL {
                                    ui.selectable_value(&mut fd.field_type, k.to_string(), l);
                                }
                            });
                        if fd.field_type != FieldType::SECTION {
                            ui.checkbox(&mut fd.sensitive, "Sensitive");
                            ui.checkbox(&mut fd.required, "Required");
                        }
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            if icon_button(ui, "🗑", "Remove").clicked() {
                                del = Some(i);
                            }
                            if i + 1 < n && icon_button(ui, "⏷", "Move down").clicked() {
                                down = Some(i);
                            }
                            if i > 0 && icon_button(ui, "⏶", "Move up").clicked() {
                                up = Some(i);
                            }
                        });
                    });
                });
            }
            if let Some(i) = up {
                f.tpl.fields.swap(i, i - 1);
            }
            if let Some(i) = down {
                f.tpl.fields.swap(i, i + 1);
            }
            if let Some(i) = del {
                f.tpl.fields.remove(i);
            }
            if ui.button("+ Add field").clicked() {
                f.tpl.add("", "text", false);
            }
        });
    icon_picker_window(
        ui.ctx(),
        &mut f.icon_picker,
        &mut f.tpl.icon,
        &mut f.tpl.icon_color,
    );
    nav
}

// ---------------------------------------------------------------------------
// Workspaces
// ---------------------------------------------------------------------------

#[derive(Default)]
pub struct WorkspacesForm {
    pub new_name: String,
    pub renaming: Option<(String, String)>,
}

pub fn workspaces(ui: &mut Ui, env: &mut Env, f: &mut WorkspacesForm) -> Option<Nav> {
    let mut nav = None;
    let list: Vec<Workspace> = env.session.vault().workspaces.clone();
    ui.horizontal(|ui| {
        heading(ui, "Workspaces");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button("Close").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
        });
    });
    muted(
        ui,
        "Group passwords and 2FA tokens. An item can belong to several workspaces.",
    );
    card(ui, |ui| {
        ui.horizontal(|ui| {
            let r = ui.add(
                egui::TextEdit::singleline(&mut f.new_name)
                    .hint_text("New workspace name")
                    .desired_width(ui.available_width() - 106.0),
            );
            let enter = r.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
            if primary_button(ui, "Create").clicked() || enter {
                let created = env.session.vault().create_workspace(&f.new_name);
                match created {
                    Ok(_) => {
                        f.new_name.clear();
                        env.session.mark_dirty();
                    }
                    Err(e) => env.toasts.err(e.to_string()),
                }
            }
        });
    });
    if list.is_empty() {
        muted(ui, "No workspaces yet.");
    }
    egui::ScrollArea::vertical().auto_shrink([false, false]).show(ui, |ui| {
        for w in &list {
            card(ui, |ui| {
                ui.horizontal(|ui| {
                    let renaming_this = f.renaming.as_ref().is_some_and(|(id, _)| *id == w.id);
                    if renaming_this {
                        let (_, text) = f.renaming.as_mut().unwrap();
                        ui.add(egui::TextEdit::singleline(text).desired_width(220.0));
                        if primary_button(ui, "Save").clicked() {
                            let (id, name) = f.renaming.clone().unwrap();
                            let renamed = env.session.vault().rename_workspace(&id, &name);
                            match renamed {
                                Ok(()) => {
                                    env.session.mark_dirty();
                                    f.renaming = None;
                                }
                                Err(e) => env.toasts.err(e.to_string()),
                            }
                        }
                        if ui.button("Cancel").clicked() {
                            f.renaming = None;
                        }
                    } else {
                        let current = *env.workspace == w.id;
                        if ui.selectable_label(current, RichText::new(&w.name).strong()).on_hover_text("Click to switch to this workspace").clicked() {
                            *env.workspace = w.id.clone();
                            env.settings.current_workspace_id = w.id.clone();
                            env.save_settings();
                        }
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            if icon_button(ui, "🗑", "Delete").clicked() {
                                *env.confirm = Some(Confirm {
                                    title: "Delete workspace".into(),
                                    body: format!("Delete \"{}\"? Items stay in your vault, they just lose this tag.", w.name),
                                    action: ConfirmAction::DeleteWorkspace(w.id.clone()),
                                });
                            }
                            if icon_button(ui, "✏", "Rename").clicked() {
                                f.renaming = Some((w.id.clone(), w.name.clone()));
                            }
                        });
                    }
                });
            });
        }
    });
    nav
}
