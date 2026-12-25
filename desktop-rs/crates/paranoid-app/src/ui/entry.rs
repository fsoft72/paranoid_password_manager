//! Password entries: read-only view and edit form. Entries are
//! self-describing: every field (label, type, flags, value) lives in the entry.

use super::generator::{generator_window, GeneratorOutcome, GeneratorState};
use super::widgets::*;
use super::{Env, Nav};
use crate::dialogs::PathSlot;
use crate::view::{Confirm, ConfirmAction, View};
use crate::{icons, theme};
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use eframe::egui::{self, Color32, RichText, Ui};
use paranoid_core::model::*;
use std::collections::HashSet;

/// Key in a file field's extra properties holding the original file name.
const FILE_NAME_KEY: &str = "file_name";
/// Largest file accepted as a `file` field value.
const MAX_ATTACHMENT_BYTES: usize = 20 * 1024 * 1024;

pub struct EntryViewState {
    pub id: String,
    /// Keys of the sensitive fields currently shown in clear.
    pub reveal: HashSet<String>,
    pub save_slot: PathSlot,
    pub save_field: Option<String>,
    /// Name typed in the "Save as template" dialog, while it is open.
    pub template_name: Option<String>,
}

impl EntryViewState {
    pub fn new(id: &str) -> Self {
        Self {
            id: id.to_string(),
            reveal: HashSet::new(),
            save_slot: PathSlot::default(),
            save_field: None,
            template_name: None,
        }
    }
}

/// Local date and time (`YYYY-MM-DD HH:MM`) of a ms-since-epoch timestamp; `-` when unset.
pub(crate) fn format_timestamp(ms: i64) -> String {
    if ms <= 0 {
        return "-".into();
    }
    chrono::DateTime::from_timestamp_millis(ms)
        .map(|t| {
            t.with_timezone(&chrono::Local)
                .format("%Y-%m-%d %H:%M")
                .to_string()
        })
        .unwrap_or_else(|| "-".into())
}

/// True when the value of `f` is hidden by default.
fn is_secret(f: &EntryField) -> bool {
    f.sensitive || f.field_type == FieldType::PASSWORD
}

pub fn show_entry(ui: &mut Ui, env: &mut Env, st: &mut EntryViewState) -> Option<Nav> {
    let entry = {
        let v = env.session.vault();
        let Some(e) = v.entry(&st.id).cloned() else {
            return Some(Nav::To(View::Welcome));
        };
        e
    };
    let mut nav = None;

    // Pending "save attachment" dialog result
    if let (Some(path), Some(key)) = (st.save_slot.take(), st.save_field.clone()) {
        match B64
            .decode(entry.value(&key))
            .map(|b| std::fs::write(&path, b))
        {
            Ok(Ok(())) => env.toasts.ok(format!("Saved to {}", path.display())),
            _ => env.toasts.err("Cannot save the attached file"),
        }
    }

    ui.horizontal(|ui| {
        icon_badge(ui, entry.icon.as_deref(), entry.icon_color.as_deref(), 52.0);
        ui.vertical(|ui| {
            heading(ui, &entry.title);
        });
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            ui.vertical(|ui| {
                ui.with_layout(egui::Layout::top_down(egui::Align::Max), |ui| {
                    ui.label(
                        RichText::new(format!(
                            "Created: {}  -  Updated: {}",
                            format_timestamp(entry.created),
                            format_timestamp(entry.updated)
                        ))
                        .size(11.0)
                        .color(theme::FAINT),
                    );
                    ui.horizontal(|ui| {
                        if ui.button("Save as template").clicked() {
                            st.template_name = Some(entry.title.clone());
                        }
                        if primary_button(ui, "Edit").clicked() {
                            nav = Some(Nav::To(View::EditEntry(Box::new(EntryForm::edit(
                                entry.clone(),
                            )))));
                        }
                        if danger_button(ui, "Delete").clicked() {
                            *env.confirm = Some(Confirm {
                                title: "Delete entry".into(),
                                body: format!("Delete \"{}\"? This cannot be undone.", entry.title),
                                action: ConfirmAction::DeleteEntry(entry.id.clone()),
                            });
                        }
                    });
                });
            });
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
                    egui::Frame::new()
                        .fill(theme::INPUT_FILL_BLUE)
                        .corner_radius(egui::CornerRadius::same(theme::RADIUS_CTRL))
                        .inner_margin(egui::Margin::symmetric(8, 2))
                        .show(ui, |ui| {
                            ui.label(RichText::new(n).color(theme::SECONDARY).size(12.0));
                        });
                }
            });
        }
    }
    ui.add_space(6.0);

    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
            let visible = visible_fields(&entry);
            for (key, f) in &visible {
                field_row(ui, env, st, key, f);
            }
            if visible.is_empty() {
                muted(ui, "This entry has no values.");
            }
            if let Some(tag) = tag_buttons(ui, &entry.tags) {
                nav = Some(Nav::FilterTag(tag));
            }
        });
    save_as_template_window(ui.ctx(), env, st, &entry);
    nav
}

/// The tags of an entry as small buttons, below the fields. Returns the clicked tag.
fn tag_buttons(ui: &mut Ui, tags: &[String]) -> Option<String> {
    if tags.is_empty() {
        return None;
    }
    let mut clicked = None;
    ui.add_space(10.0);
    field_label(ui, "Tags");
    ui.horizontal_wrapped(|ui| {
        for tag in tags {
            let text = RichText::new(tag).color(theme::SECONDARY).size(12.0);
            let button = egui::Button::new(text)
                .fill(theme::INPUT_FILL_BLUE)
                .stroke(egui::Stroke::new(
                    1.0_f32,
                    theme::PRIMARY.gamma_multiply(0.35),
                ))
                .corner_radius(egui::CornerRadius::same(theme::RADIUS_CTRL));
            if ui
                .add(button)
                .on_hover_text("Show entries with this tag")
                .clicked()
            {
                clicked = Some(tag.clone());
            }
        }
    });
    clicked
}

/// "Save as template": asks a name and stores the entry fields without values.
fn save_as_template_window(
    ctx: &egui::Context,
    env: &mut Env,
    st: &mut EntryViewState,
    entry: &VaultEntry,
) {
    let Some(name) = &mut st.template_name else {
        return;
    };
    let (mut save, mut cancel) = (false, false);
    modal(ctx, "Save as template", |ui| {
        field_label(ui, "Template name");
        let r = text_input(ui, name, "Template name");
        let enter = r.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
        muted(
            ui,
            "The template gets the fields of this entry, without values.",
        );
        ui.horizontal(|ui| {
            save = primary_button(ui, "Save").clicked() || enter;
            cancel = ui.button("Cancel").clicked();
        });
    });
    if cancel {
        st.template_name = None;
        return;
    }
    if !save {
        return;
    }
    let name = name.trim().to_string();
    if name.is_empty() {
        env.toasts.err("Template name is required");
        return;
    }
    env.session
        .vault()
        .add_template(FormTemplate::from_entry(entry, &name));
    env.session.mark_dirty();
    env.toasts.ok(format!("Template \"{name}\" saved"));
    st.template_name = None;
}

/// Keeps only fields that have a value, plus section headers that are
/// followed by at least one kept field.
fn visible_fields(entry: &VaultEntry) -> Vec<(String, EntryField)> {
    let mut out = vec![];
    let mut pending_section: Option<(String, EntryField)> = None;
    for (k, f) in &entry.fields {
        if f.field_type == FieldType::SECTION {
            pending_section = Some((k.clone(), f.clone()));
            continue;
        }
        if f.value.is_empty() {
            continue;
        }
        out.extend(pending_section.take());
        out.push((k.clone(), f.clone()));
    }
    out
}

fn field_row(ui: &mut Ui, env: &mut Env, st: &mut EntryViewState, key: &str, f: &EntryField) {
    if f.field_type == FieldType::SECTION {
        ui.add_space(10.0);
        ui.label(semibold(f.label.to_uppercase(), 12.0).color(theme::SECONDARY));
        ui.separator();
        return;
    }
    let value = f.value.as_str();
    let secret = is_secret(f);
    let is_url = f.field_type == FieldType::URL;
    card(ui, |ui| {
        ui.horizontal(|ui| {
            ui.vertical(|ui| {
                field_label(ui, &f.label);
                if f.field_type == FieldType::FILE {
                    let bytes = B64.decode(value).map(|b| b.len()).unwrap_or(0);
                    ui.label(format!("File attached ({:.1} KB)", bytes as f64 / 1024.0));
                } else if secret && !st.reveal.contains(key) {
                    ui.label(RichText::new("\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}").size(15.0).monospace().color(theme::MUTED));
                } else if is_url {
                    ui.hyperlink_to(value, normalize_url(value));
                } else {
                    let mut t = RichText::new(value).size(15.0);
                    if secret {
                        t = t.monospace();
                    }
                    ui.add(egui::Label::new(t).selectable(true).wrap());
                }
            });
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if f.field_type == FieldType::FILE {
                    if icon_button(ui, "💾", "Save file…").clicked() {
                        st.save_field = Some(key.to_string());
                        let name = f
                            .extra
                            .get(FILE_NAME_KEY)
                            .and_then(|v| v.as_str())
                            .filter(|n| !n.is_empty())
                            .unwrap_or(&f.label);
                        st.save_slot.pick_save(name, env.repaint.clone());
                    }
                    return;
                }
                copy_button(ui, env, value, secret, &f.label);
                if secret {
                    let shown = st.reveal.contains(key);
                    if icon_button(
                        ui,
                        if shown { "🙈" } else { "👁" },
                        if shown { "Hide" } else { "Show" },
                    )
                    .clicked()
                    {
                        if shown {
                            st.reveal.remove(key);
                        } else {
                            st.reveal.insert(key.to_string());
                        }
                    }
                }
                if is_url && icon_button(ui, "↗", "Open in browser").clicked() {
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

/// The "Add field" row of the edit form.
pub struct NewField {
    pub label: String,
    pub kind: &'static str,
    pub error: Option<String>,
}

impl Default for NewField {
    fn default() -> Self {
        Self {
            label: String::new(),
            kind: FieldType::TEXT,
            error: None,
        }
    }
}

pub struct EntryForm {
    pub entry: VaultEntry,
    /// The entry as last loaded or saved, to detect unsaved changes.
    original: VaultEntry,
    pub is_new: bool,
    /// Template the new entry was created from (template chooser, new entries only).
    pub template_id: Option<String>,
    /// Keys of the secret fields currently shown in clear.
    pub show: HashSet<String>,
    pub new_field: NewField,
    /// Key of the field waiting for the remove confirmation.
    pub confirm_remove: Option<String>,
    pub icon_picker: bool,
    pub gen: Option<GeneratorState>,
    pub attach_slot: PathSlot,
    pub attach_field: Option<String>,
    /// Text typed in the workspace tag input.
    pub ws_query: String,
    /// Text typed in the tag input.
    pub tag_query: String,
    pub error: Option<String>,
    /// Insertion slot shown by the last frame of a field drag: the release
    /// drops there, so the field lands exactly where the line was seen.
    drop_slot: Option<usize>,
}

impl EntryForm {
    /// Form for a new entry with the fields of `template` (none: no fields).
    pub fn new_entry(template: Option<&FormTemplate>, workspace: &str) -> Self {
        let mut e = match template {
            Some(t) => VaultEntry::from_template(t, ""),
            None => VaultEntry::new(""),
        };
        if !workspace.is_empty() {
            e.workspace_ids.push(workspace.to_string());
        }
        let mut f = Self::wrap(e, true);
        f.template_id = template.map(|t| t.id.clone());
        f
    }

    pub fn edit(entry: VaultEntry) -> Self {
        Self::wrap(entry, false)
    }

    fn wrap(entry: VaultEntry, is_new: bool) -> Self {
        Self {
            original: entry.clone(),
            entry,
            is_new,
            template_id: None,
            show: HashSet::new(),
            new_field: NewField::default(),
            confirm_remove: None,
            icon_picker: false,
            gen: None,
            attach_slot: PathSlot::default(),
            attach_field: None,
            ws_query: String::new(),
            tag_query: String::new(),
            error: None,
            drop_slot: None,
        }
    }

    /// Replaces the fields, icon and icon color with those of `t`, keeping
    /// id, title, workspaces and tags (template chooser of a new entry).
    fn apply_template(&mut self, t: &FormTemplate) {
        let mut e = VaultEntry::from_template(t, &self.entry.title);
        e.id = self.entry.id.clone();
        e.workspace_ids = std::mem::take(&mut self.entry.workspace_ids);
        e.tags = std::mem::take(&mut self.entry.tags);
        self.entry = e;
        self.template_id = Some(t.id.clone());
        self.show.clear();
        // Picking a template is not an edit: only what the user typed counts.
        let mut o = VaultEntry::from_template(t, &self.original.title);
        o.id = self.original.id.clone();
        o.workspace_ids = self.original.workspace_ids.clone();
        o.tags = self.original.tags.clone();
        self.original = o;
    }

    /// True when the entry differs from the one last loaded or saved
    /// (timestamps are ignored).
    pub fn is_dirty(&self) -> bool {
        let mut e = self.entry.clone();
        e.created = self.original.created;
        e.updated = self.original.updated;
        e != self.original
    }

    /// Marks the current entry as saved: [`EntryForm::is_dirty`] is false again.
    pub fn mark_saved(&mut self) {
        self.original = self.entry.clone();
    }
}

/// What the user asked for on one field row.
#[derive(Clone, Copy, PartialEq, Eq)]
enum RowAction {
    None,
    Remove,
}

/// Distance from the form edge that triggers auto-scroll while dragging.
const AUTOSCROLL_EDGE: f32 = 48.0;
/// Auto-scroll step per frame, in points.
const AUTOSCROLL_SPEED: f32 = 14.0;

pub fn edit_entry(ui: &mut Ui, env: &mut Env, form: &mut EntryForm) -> Option<Nav> {
    let mut nav = None;
    let (templates, workspaces, all_tags) = {
        let v = env.session.vault();
        (
            v.templates.clone(),
            v.workspaces
                .iter()
                .map(|w| (w.id.clone(), w.name.clone()))
                .collect::<Vec<_>>(),
            v.all_tags(),
        )
    };

    // attachment picked?
    if let (Some(path), Some(key)) = (form.attach_slot.take(), form.attach_field.clone()) {
        match std::fs::read(&path) {
            Ok(b) if b.len() <= MAX_ATTACHMENT_BYTES => {
                if let Some(f) = form.entry.fields.get_mut(&key) {
                    f.value = B64.encode(b);
                    // Remember the original name so saving restores it.
                    match path.file_name().and_then(|n| n.to_str()) {
                        Some(n) => {
                            f.extra.insert(FILE_NAME_KEY.to_string(), n.into());
                        }
                        None => {
                            f.extra.remove(FILE_NAME_KEY);
                        }
                    }
                }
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
            if form.is_new && !templates.is_empty() {
                template_chooser(ui, form, &templates);
            }
            ui.add_space(6.0);

            let keys: Vec<String> = form.entry.fields.keys().cloned().collect();
            let dragging = egui::DragAndDrop::payload::<usize>(ui.ctx()).map(|p| *p);
            if dragging.is_some() && !ui.input(|i| i.pointer.any_released()) {
                autoscroll_while_dragging(ui);
            }
            let mut remove: Option<usize> = None;
            let mut rows: Vec<egui::Rect> = Vec::with_capacity(keys.len());
            for (i, key) in keys.iter().enumerate() {
                let row = ui.scope(|ui| edit_field(ui, env, form, key, i));
                if row.inner == RowAction::Remove {
                    remove = Some(i);
                }
                rows.push(row.response.rect);
            }
            match dragging.filter(|&d| d < keys.len()) {
                Some(from) => drag_over_fields(ui, form, &keys, &rows, from),
                None => form.drop_slot = None,
            }
            if let Some(i) = remove {
                form.confirm_remove = Some(keys[i].clone());
            }

            ui.add_space(8.0);
            add_field_card(ui, form);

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

            ui.add_space(8.0);
            field_label(ui, "Tags");
            tag_editor(ui, &mut form.entry, &all_tags, &mut form.tag_query);
        });

    icon_picker_window(
        ui.ctx(),
        &mut form.icon_picker,
        &mut form.entry.icon,
        &mut form.entry.icon_color,
    );
    password_generator_window(ui.ctx(), form);
    remove_field_window(ui.ctx(), form);
    nav
}

/// Template combo of a new entry: picking one replaces the suggested fields.
fn template_chooser(ui: &mut Ui, form: &mut EntryForm, templates: &[FormTemplate]) {
    field_label(ui, "Template");
    let current = form
        .template_id
        .as_ref()
        .and_then(|id| templates.iter().find(|t| &t.id == id))
        .map(|t| t.name.clone())
        .unwrap_or_else(|| "None".into());
    let mut picked: Option<&FormTemplate> = None;
    egui::ComboBox::from_id_salt("tpl")
        .selected_text(current)
        .width(260.0)
        .show_ui(ui, |ui| {
            for t in templates {
                let selected = form.template_id.as_deref() == Some(t.id.as_str());
                if ui.selectable_label(selected, &t.name).clicked() && !selected {
                    picked = Some(t);
                }
            }
        });
    if let Some(t) = picked {
        form.apply_template(t);
    }
}

/// "Add field": label and type, validated by [`VaultEntry::add_field`].
fn add_field_card(ui: &mut Ui, form: &mut EntryForm) {
    card(ui, |ui| {
        field_label(ui, "Add field");
        ui.horizontal(|ui| {
            ui.add(
                crate::ui::widgets::input(&mut form.new_field.label)
                    .hint_text("Label")
                    .desired_width(160.0),
            );
            egui::ComboBox::from_id_salt("newft")
                .selected_text(FieldType::label(form.new_field.kind))
                .show_ui(ui, |ui| {
                    for (label, kind) in FieldType::ALL {
                        ui.selectable_value(&mut form.new_field.kind, kind, label);
                    }
                });
            if ui.button("Add").clicked() {
                let label = form.new_field.label.clone();
                match form.entry.add_field(&label, form.new_field.kind) {
                    Ok(_) => form.new_field = NewField::default(),
                    Err(e) => form.new_field.error = Some(e),
                }
            }
        });
        if let Some(e) = &form.new_field.error {
            ui.colored_label(theme::ERROR, e);
        }
    });
}

/// Frame of a field drag: ghost, highlight and insertion line; on release
/// moves field `from` to the slot shown on the previous frame. Releasing
/// away from the list (or where the line was hidden) cancels the drag.
fn drag_over_fields(
    ui: &mut Ui,
    form: &mut EntryForm,
    keys: &[String],
    rows: &[egui::Rect],
    from: usize,
) {
    drag_ghost(ui.ctx(), form.entry.fields.get(&keys[from]));
    highlight_dragged_row(ui, rows[from]);
    let over = ui
        .ctx()
        .pointer_latest_pos()
        .filter(|p| pointer_over_list(ui.clip_rect(), rows, *p));
    if ui.input(|i| i.pointer.any_released()) {
        let shown = form.drop_slot.take();
        egui::DragAndDrop::clear_payload(ui.ctx());
        if let (Some(_), Some(slot)) = (over, shown) {
            form.entry
                .move_field(&keys[from], slot_to_index(from, slot));
        }
        return;
    }
    form.drop_slot = over
        .map(|p| slot_for_pointer(rows, p.y))
        .filter(|&slot| drop_slot_visible(from, slot));
    if let Some(slot) = form.drop_slot {
        paint_insertion_line(ui, rows, slot);
    }
}

/// Grip that starts dragging the field at `index` (payload: its index).
fn drag_handle(ui: &mut Ui, index: usize) {
    let (rect, resp) = ui.allocate_exact_size(egui::vec2(20.0, 28.0), egui::Sense::drag());
    #[cfg(test)]
    ui.ctx()
        .data_mut(|d| d.insert_temp(egui::Id::new(("drag_handle", index)), rect));
    let resp = resp
        .on_hover_text("Drag to reorder")
        .on_hover_cursor(egui::CursorIcon::Grab);
    if resp.drag_started() {
        egui::DragAndDrop::set_payload(ui.ctx(), index);
    }
    if resp.dragged() {
        ui.ctx().set_cursor_icon(egui::CursorIcon::Grabbing);
    }
    let c = if resp.hovered() || resp.dragged() {
        theme::SECONDARY
    } else {
        theme::LABEL
    };
    crate::glyphs::paint(ui.painter(), rect, crate::glyphs::Ico::Grip, c);
}

/// True when a drop target before field `slot` is useful while dragging field
/// `from` (the two slots next to the dragged field would not move it).
fn drop_slot_visible(from: usize, slot: usize) -> bool {
    slot != from && slot != from + 1
}

/// Final index of a field dragged from `from` and dropped on `slot`.
fn slot_to_index(from: usize, slot: usize) -> usize {
    if slot > from {
        slot - 1
    } else {
        slot
    }
}

/// Extra vertical room above the first and below the last row that still
/// counts as "over the list" while dragging.
const DROP_MARGIN: f32 = 24.0;

/// True when `pointer` is inside the visible form area and vertically close
/// enough to the field rows for a drop to make sense.
fn pointer_over_list(view: egui::Rect, rows: &[egui::Rect], pointer: egui::Pos2) -> bool {
    let (Some(first), Some(last)) = (rows.first(), rows.last()) else {
        return false;
    };
    if !view.contains(pointer) {
        return false;
    }
    pointer.y >= first.top() - DROP_MARGIN && pointer.y <= last.bottom() + DROP_MARGIN
}

/// Insertion slot (0..=rows.len()) for a pointer at height `y`: the number of
/// rows whose vertical center lies above the pointer.
fn slot_for_pointer(rows: &[egui::Rect], y: f32) -> usize {
    rows.iter().take_while(|r| r.center().y < y).count()
}

/// Height of the insertion marker painted for `slot`, halfway in the gap
/// between the two rows around it.
fn insertion_y(rows: &[egui::Rect], slot: usize) -> Option<f32> {
    let gap = |a: &egui::Rect, b: &egui::Rect| (a.bottom() + b.top()) / 2.0;
    match (
        slot.checked_sub(1).and_then(|i| rows.get(i)),
        rows.get(slot),
    ) {
        (Some(above), Some(below)) => Some(gap(above, below)),
        (None, Some(below)) => Some(below.top() - 3.0),
        (Some(above), None) => Some(above.bottom() + 3.0),
        (None, None) => None,
    }
}

/// Accent line showing where the dragged field will land.
fn paint_insertion_line(ui: &Ui, rows: &[egui::Rect], slot: usize) {
    let Some(y) = insertion_y(rows, slot) else {
        return;
    };
    let (left, right) = (rows[0].left(), rows[0].right());
    let painter = ui.painter();
    painter.line_segment(
        [egui::pos2(left + 4.0, y), egui::pos2(right - 4.0, y)],
        egui::Stroke::new(3.0_f32, theme::PRIMARY),
    );
    painter.circle_filled(egui::pos2(left + 4.0, y), 4.5, theme::PRIMARY);
    painter.circle_filled(egui::pos2(right - 4.0, y), 4.5, theme::PRIMARY);
}

/// Tints the card of the field being dragged.
fn highlight_dragged_row(ui: &Ui, rect: egui::Rect) {
    let r = egui::CornerRadius::same(theme::RADIUS_CARD);
    ui.painter()
        .rect_filled(rect, r, theme::PRIMARY.gamma_multiply(0.10));
    ui.painter().rect_stroke(
        rect,
        r,
        egui::Stroke::new(1.5_f32, theme::PRIMARY),
        egui::StrokeKind::Inside,
    );
}

/// Small label that follows the pointer while a field is dragged.
fn drag_ghost(ctx: &egui::Context, field: Option<&EntryField>) {
    let (Some(f), Some(pos)) = (field, ctx.pointer_latest_pos()) else {
        return;
    };
    let name = if f.label.is_empty() {
        "(unnamed)"
    } else {
        &f.label
    };
    egui::Area::new(egui::Id::new("drag_ghost"))
        .order(egui::Order::Tooltip)
        .fixed_pos(pos + egui::vec2(14.0, 10.0))
        .interactable(false)
        .show(ctx, |ui| {
            egui::Frame::new()
                .fill(theme::SURFACE)
                .stroke(egui::Stroke::new(1.0_f32, theme::PRIMARY))
                .corner_radius(egui::CornerRadius::same(theme::RADIUS_CTRL))
                .inner_margin(egui::Margin::symmetric(10, 5))
                .show(ui, |ui| {
                    ui.label(RichText::new(name).color(theme::TEXT));
                });
        });
}

/// Scrolls the form when the pointer is near its top or bottom edge during a drag.
fn autoscroll_while_dragging(ui: &mut Ui) {
    let Some(p) = ui.ctx().pointer_latest_pos() else {
        return;
    };
    let view = ui.clip_rect();
    let dy = if p.y < view.top() + AUTOSCROLL_EDGE {
        AUTOSCROLL_SPEED
    } else if p.y > view.bottom() - AUTOSCROLL_EDGE {
        -AUTOSCROLL_SPEED
    } else {
        0.0
    };
    if dy != 0.0 {
        ui.scroll_with_delta(egui::vec2(0.0, dy));
        ui.ctx().request_repaint();
    }
}

/// One editable field: drag handle, label, type, flags, remove button and value.
fn edit_field(
    ui: &mut Ui,
    env: &mut Env,
    form: &mut EntryForm,
    key: &str,
    index: usize,
) -> RowAction {
    let mut action = RowAction::None;
    let Some(f) = form.entry.fields.get(key).cloned() else {
        return action;
    };
    let mut kind = f.field_type.clone();
    card(ui, |ui| {
        ui.horizontal(|ui| {
            drag_handle(ui, index);
            let field = form.entry.fields.get_mut(key).unwrap();
            ui.add(
                crate::ui::widgets::input(&mut field.label)
                    .hint_text("Label")
                    .desired_width(170.0),
            );
            egui::ComboBox::from_id_salt(("ft", key))
                .selected_text(FieldType::label(&kind))
                .width(120.0)
                .show_ui(ui, |ui| {
                    for (l, k) in FieldType::ALL {
                        ui.selectable_value(&mut kind, k.to_string(), l);
                    }
                });
            if f.field_type != FieldType::SECTION {
                ui.checkbox(&mut field.sensitive, "Sensitive");
                ui.checkbox(&mut field.required, "Required");
            }
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if icon_button(ui, "🗑", "Remove field").clicked() {
                    action = RowAction::Remove;
                }
            });
        });
        if let Err(e) = validate_label(&form.entry.fields[key].label) {
            ui.colored_label(theme::ERROR, e);
        }
        field_value(ui, env, form, key, &f);
    });
    if kind != f.field_type {
        form.entry.set_field_type(key, &kind);
    }
    action
}

/// Value editor of a field, by type (sections have no value).
fn field_value(ui: &mut Ui, env: &mut Env, form: &mut EntryForm, key: &str, f: &EntryField) {
    if f.field_type == FieldType::SECTION {
        return;
    }
    if f.field_type == FieldType::FILE {
        ui.horizontal(|ui| {
            let has = !f.value.is_empty();
            if ui
                .button(if has {
                    "Replace file…"
                } else {
                    "Select file…"
                })
                .clicked()
            {
                form.attach_field = Some(key.to_string());
                form.attach_slot.pick_open(env.repaint.clone());
            }
            if has {
                muted(ui, "File selected");
                if ui.button("Clear").clicked() {
                    form.entry.fields[key].value.clear();
                    form.entry.fields[key].extra.remove(FILE_NAME_KEY);
                }
            }
        });
        return;
    }
    if is_secret(f) {
        let mut show = form.show.contains(key);
        ui.horizontal(|ui| {
            let w = ui.available_width() - 92.0;
            ui.add(
                crate::ui::widgets::input(&mut form.entry.fields[key].value)
                    .password(!show)
                    .desired_width(w),
            );
            if icon_button(ui, if show { "🙈" } else { "👁" }, "Show/hide").clicked() {
                show = !show;
            }
            if icon_button(ui, "🎲", "Generate password").clicked() {
                form.gen = Some(GeneratorState::new(key));
            }
        });
        if show {
            form.show.insert(key.to_string());
        } else {
            form.show.remove(key);
        }
        return;
    }
    let hint = match f.field_type.as_str() {
        FieldType::DATE => "YYYY-MM-DD",
        FieldType::URL => "https://…",
        _ => "",
    };
    let val = &mut form.entry.fields[key].value;
    if f.field_type == FieldType::TEXTAREA {
        crate::ui::widgets::text_area(ui, val, hint);
        return;
    }
    text_input(ui, val, hint);
    if f.field_type == FieldType::NUMBER {
        val.retain(|c| c.is_ascii_digit() || matches!(c, '.' | '-' | '+' | ','));
    }
}

/// Confirmation before a field and its value are deleted.
fn remove_field_window(ctx: &egui::Context, form: &mut EntryForm) {
    let Some(key) = form.confirm_remove.clone() else {
        return;
    };
    let label = form
        .entry
        .fields
        .get(&key)
        .map(|f| f.label.clone())
        .unwrap_or_default();
    let (mut yes, mut no) = (false, false);
    modal(ctx, "Remove field", |ui| {
        ui.label(format!("Remove \"{label}\"? Its value is deleted."));
        ui.horizontal(|ui| {
            yes = danger_button(ui, "Remove").clicked();
            no = ui.button("Cancel").clicked();
        });
    });
    if yes {
        form.entry.remove_field(&key);
        form.show.remove(&key);
    }
    if yes || no {
        form.confirm_remove = None;
    }
}

fn save_entry(env: &mut Env, form: &mut EntryForm) -> Option<Nav> {
    form.error = None;
    if form.entry.title.trim().is_empty() {
        form.error = Some("Title is required".into());
        return None;
    }
    if let Some(e) = form
        .entry
        .fields
        .values()
        .find_map(|f| validate_label(&f.label).err())
    {
        form.error = Some(e);
        return None;
    }
    let missing = form.entry.missing_required();
    if !missing.is_empty() {
        form.error = Some(format!("Required fields are empty: {}", missing.join(", ")));
        return None;
    }
    form.entry.title = form.entry.title.trim().to_string();
    // A tag typed but not confirmed with Enter is not lost on Save.
    let pending_tag = std::mem::take(&mut form.tag_query);
    form.entry.add_tag(&pending_tag);
    for f in form.entry.fields.values_mut() {
        f.label = f.label.trim().to_string();
    }
    form.entry.touch();
    let id = env.session.vault().add_entry(form.entry.clone());
    form.mark_saved();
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

/// Shows the password generator for `form.gen` and writes the accepted password into its field.
fn password_generator_window(ctx: &egui::Context, form: &mut EntryForm) {
    let Some(g) = &mut form.gen else { return };
    match generator_window(ctx, g) {
        GeneratorOutcome::Open => {}
        GeneratorOutcome::Cancel => form.gen = None,
        GeneratorOutcome::Use => {
            let (field, pw) = (g.field.clone(), g.preview.clone());
            if let Some(f) = form.entry.fields.get_mut(&field) {
                f.value = pw;
            }
            form.show.insert(field);
            form.gen = None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn new_entry_copies_the_template_and_chooser_keeps_identity() {
        let defaults = FormTemplate::defaults();
        let mut form = EntryForm::new_entry(Some(&defaults[0]), "ws1");
        assert!(form.is_new);
        assert_eq!(form.template_id.as_deref(), Some("website"));
        assert_eq!(form.entry.fields.len(), 4);
        assert_eq!(form.entry.icon, defaults[0].icon);

        form.entry.title = "Mail".into();
        let id = form.entry.id.clone();
        form.apply_template(&defaults[1]);
        assert_eq!(form.entry.id, id);
        assert_eq!(form.entry.title, "Mail");
        assert_eq!(form.entry.workspace_ids, ["ws1"]);
        assert!(form.entry.tags.is_empty());
        assert_eq!(form.template_id.as_deref(), Some("email"));
        assert!(form.entry.fields.contains_key("imap_port"));
    }

    #[test]
    fn template_switch_keeps_the_tags() {
        let defaults = FormTemplate::defaults();
        let mut form = EntryForm::new_entry(Some(&defaults[0]), "");
        form.entry.add_tag("Work");
        form.apply_template(&defaults[1]);
        assert_eq!(form.entry.tags, ["work"]);
    }

    #[test]
    fn edit_form_is_dirty_only_after_a_change() {
        let mut e = VaultEntry::new("bank");
        let pw = e.add_field("Password", FieldType::PASSWORD).unwrap();
        let mut form = EntryForm::edit(e);
        assert!(!form.is_dirty());
        form.entry.fields[&pw].value = "new-secret".into();
        assert!(form.is_dirty());
        form.mark_saved();
        assert!(!form.is_dirty());
    }

    #[test]
    fn new_entry_form_is_dirty_after_typing_but_not_after_a_template_switch() {
        let defaults = FormTemplate::defaults();
        let mut form = EntryForm::new_entry(Some(&defaults[0]), "");
        assert!(!form.is_dirty());
        form.apply_template(&defaults[1]);
        assert!(!form.is_dirty());
        form.entry.title = "Mail".into();
        assert!(form.is_dirty());
    }

    #[test]
    fn new_entry_without_template_has_no_fields() {
        let form = EntryForm::new_entry(None, "");
        assert!(form.entry.fields.is_empty() && form.entry.workspace_ids.is_empty());
    }

    #[test]
    fn visible_fields_hide_empty_values_and_orphan_sections() {
        let mut e = VaultEntry::new("t");
        e.add_field("Head", FieldType::SECTION).unwrap();
        let a = e.add_field("A", FieldType::TEXT).unwrap();
        e.add_field("Empty head", FieldType::SECTION).unwrap();
        e.add_field("B", FieldType::TEXT).unwrap();
        e.fields[&a].value = "x".into();
        let keys: Vec<_> = visible_fields(&e).into_iter().map(|(k, _)| k).collect();
        assert_eq!(keys, ["head", "a"]);
    }
}

#[cfg(test)]
mod drag_tests {
    use super::{
        drop_slot_visible, insertion_y, pointer_over_list, slot_for_pointer, slot_to_index,
    };
    use crate::egui::{pos2, Rect};

    /// Three 40pt rows at y 0, 50 and 100 (10pt gaps).
    fn rows() -> Vec<Rect> {
        [0.0, 50.0, 100.0]
            .iter()
            .map(|&y| Rect::from_min_max(pos2(0.0, y), pos2(200.0, y + 40.0)))
            .collect()
    }

    #[test]
    fn slot_follows_row_centers() {
        let r = rows();
        assert_eq!(slot_for_pointer(&r, -10.0), 0);
        assert_eq!(slot_for_pointer(&r, 19.0), 0);
        assert_eq!(slot_for_pointer(&r, 21.0), 1);
        assert_eq!(slot_for_pointer(&r, 69.0), 1);
        assert_eq!(slot_for_pointer(&r, 71.0), 2);
        assert_eq!(slot_for_pointer(&r, 121.0), 3);
        assert_eq!(slot_for_pointer(&r, 500.0), 3);
    }

    #[test]
    fn insertion_line_sits_in_the_gaps() {
        let r = rows();
        assert_eq!(insertion_y(&r, 0), Some(-3.0));
        assert_eq!(insertion_y(&r, 1), Some(45.0));
        assert_eq!(insertion_y(&r, 2), Some(95.0));
        assert_eq!(insertion_y(&r, 3), Some(143.0));
        assert_eq!(insertion_y(&[], 0), None);
    }

    #[test]
    fn drops_only_near_the_list_and_inside_the_view() {
        let r = rows();
        let view = Rect::from_min_max(pos2(0.0, -100.0), pos2(300.0, 400.0));
        assert!(pointer_over_list(view, &r, pos2(10.0, 70.0)));
        assert!(pointer_over_list(view, &r, pos2(10.0, -20.0)));
        assert!(!pointer_over_list(view, &r, pos2(10.0, -30.0)));
        assert!(!pointer_over_list(view, &r, pos2(10.0, 170.0)));
        assert!(!pointer_over_list(view, &r, pos2(350.0, 70.0)));
        assert!(!pointer_over_list(view, &[], pos2(10.0, 0.0)));
    }

    #[test]
    fn slots_next_to_the_dragged_field_are_hidden() {
        assert!(!drop_slot_visible(2, 2));
        assert!(!drop_slot_visible(2, 3));
        assert!(drop_slot_visible(2, 0));
        assert!(drop_slot_visible(2, 4));
    }

    #[test]
    fn drop_slot_maps_to_final_index() {
        assert_eq!(slot_to_index(0, 3), 2); // down: the gap shifts by one
        assert_eq!(slot_to_index(3, 0), 0); // up
        assert_eq!(slot_to_index(1, 4), 3);
    }
}

/// Drives the real edit form headlessly with synthetic pointer events.
#[cfg(test)]
mod drag_e2e_tests {
    use super::{edit_entry, EntryForm};
    use crate::clipboard::{ClipboardBackend, ClipboardManager};
    use crate::egui::{self, pos2, Event, PointerButton, Pos2, RawInput, Rect};
    use crate::paths::AppPaths;
    use crate::session::Session;
    use crate::ui::{Env, Toasts};
    use paranoid_core::model::{FieldType, VaultEntry};
    use paranoid_core::settings::{MemorySecrets, Settings};
    use paranoid_core::store::Vault;
    use std::sync::Arc;

    const LABELS: [&str; 5] = ["A", "B", "C", "D", "E"];

    /// Clipboard that keeps nothing.
    struct NoClipboard;

    impl ClipboardBackend for NoClipboard {
        fn get_text(&mut self) -> Option<String> {
            None
        }
        fn set_text(&mut self, _text: &str) {}
    }

    /// Edit form plus everything [`Env`] borrows.
    struct Harness {
        ctx: egui::Context,
        form: EntryForm,
        session: Session,
        settings: Settings,
        paths: AppPaths,
        clipboard: ClipboardManager,
        toasts: Toasts,
        repaint: Arc<dyn Fn() + Send + Sync>,
        workspace: String,
        confirm: Option<crate::view::Confirm>,
        screen: Rect,
        /// Slot whose insertion line was painted by the frame before release.
        last_shown: Option<usize>,
        _tmp: tempfile::TempDir,
    }

    impl Harness {
        fn new(screen_height: f32) -> Self {
            let tmp = tempfile::tempdir().unwrap();
            let vault = Vault::create_with_iterations(tmp.path(), "pw", "dev", 1000).unwrap();
            let mut entry = VaultEntry::new("T");
            for l in LABELS {
                entry.add_field(l, FieldType::TEXT).unwrap();
            }
            let ctx = egui::Context::default();
            crate::theme::apply(&ctx);
            Self {
                ctx,
                form: EntryForm::edit(entry),
                session: Session::new(vault, Arc::new(MemorySecrets::default())),
                settings: Settings::default(),
                paths: AppPaths {
                    vault_dir: tmp.path().into(),
                    settings_path: tmp.path().join("s.json"),
                },
                clipboard: ClipboardManager::new(Box::new(NoClipboard)),
                toasts: Toasts::default(),
                repaint: Arc::new(|| {}),
                workspace: String::new(),
                confirm: None,
                screen: Rect::from_min_size(Pos2::ZERO, egui::vec2(900.0, screen_height)),
                last_shown: None,
                _tmp: tmp,
            }
        }

        /// Runs one frame with `events`.
        fn frame(&mut self, events: Vec<Event>) {
            let input = RawInput {
                screen_rect: Some(self.screen),
                events,
                ..Default::default()
            };
            let ctx = self.ctx.clone();
            let _ = ctx.run(input, |ctx| {
                egui::CentralPanel::default().show(ctx, |ui| {
                    let mut env = Env {
                        session: &mut self.session,
                        settings: &mut self.settings,
                        paths: &self.paths,
                        clipboard: &self.clipboard,
                        toasts: &mut self.toasts,
                        repaint: &self.repaint,
                        workspace: &mut self.workspace,
                        confirm: &mut self.confirm,
                    };
                    edit_entry(ui, &mut env, &mut self.form);
                });
            });
        }

        /// Center of the grip of the field at `index`, as last painted.
        fn handle(&self, index: usize) -> Pos2 {
            self.ctx
                .data(|d| d.get_temp::<Rect>(egui::Id::new(("drag_handle", index))))
                .expect("handle painted")
                .center()
        }

        fn labels(&self) -> Vec<String> {
            self.form
                .entry
                .fields
                .values()
                .map(|f| f.label.clone())
                .collect()
        }

        /// Presses on the grip of `index`, moves to `target` in small steps
        /// (one frame each), lingers there and releases.
        fn drag(&mut self, index: usize, target: impl Fn(&Self) -> Pos2) {
            self.drag_steps(index, 40, target);
        }

        /// [`Self::drag`] with `steps` frames of movement.
        fn drag_steps(&mut self, index: usize, steps: usize, target: impl Fn(&Self) -> Pos2) {
            self.frame(vec![]);
            let start = self.handle(index);
            self.frame(vec![Event::PointerMoved(start)]);
            self.frame(vec![button(start, true)]);
            let mut p = start;
            for _ in 0..steps {
                let t = target(self);
                p += (t - p) * 0.25;
                self.frame(vec![Event::PointerMoved(p)]);
            }
            let t = target(self);
            self.frame(vec![Event::PointerMoved(t)]);
            self.frame(vec![Event::PointerMoved(t)]);
            self.last_shown = self.form.drop_slot;
            self.frame(vec![button(t, false)]);
            self.frame(vec![]);
            self.frame(vec![]);
        }
    }

    fn button(pos: Pos2, pressed: bool) -> Event {
        Event::PointerButton {
            pos,
            button: PointerButton::Primary,
            pressed,
            modifiers: Default::default(),
        }
    }

    /// Point halfway between the grips of fields `a` and `b` (the gap).
    fn between(h: &Harness, a: usize, b: usize) -> Pos2 {
        let (pa, pb) = (h.handle(a), h.handle(b));
        pos2(pa.x + 200.0, (pa.y + pb.y) / 2.0 + 10.0)
    }

    #[test]
    fn drag_last_field_between_first_two() {
        let mut h = Harness::new(2000.0);
        h.drag(4, |h| between(h, 0, 1));
        assert_eq!(h.labels(), ["A", "E", "B", "C", "D"]);
    }

    #[test]
    fn drag_first_field_between_last_two() {
        let mut h = Harness::new(2000.0);
        h.drag(0, |h| between(h, 3, 4));
        assert_eq!(h.labels(), ["B", "C", "D", "A", "E"]);
    }

    #[test]
    fn drag_to_the_very_top_and_bottom() {
        let mut h = Harness::new(2000.0);
        h.drag(2, |h| h.handle(0) + egui::vec2(200.0, -12.0));
        assert_eq!(h.labels(), ["C", "A", "B", "D", "E"]);
        h.drag(0, |h| h.handle(4) + egui::vec2(200.0, 60.0));
        assert_eq!(h.labels(), ["A", "B", "D", "E", "C"]);
    }

    #[test]
    fn every_move_lands_where_dropped() {
        for from in 0..LABELS.len() {
            for slot in 0..=LABELS.len() {
                let mut h = Harness::new(2000.0);
                let n = LABELS.len();
                h.drag(from, |h| match slot {
                    0 => h.handle(0) + egui::vec2(200.0, -12.0),
                    s if s == n => h.handle(n - 1) + egui::vec2(200.0, 60.0),
                    s => between(h, s - 1, s),
                });
                let mut want: Vec<&str> = LABELS.to_vec();
                let moved = want.remove(from);
                want.insert(super::slot_to_index(from, slot), moved);
                assert_eq!(h.labels(), want, "from {from} to slot {slot}");
            }
        }
    }

    #[test]
    fn release_on_own_card_or_far_away_changes_nothing() {
        let mut h = Harness::new(2000.0);
        h.drag(2, |h| h.handle(2) + egui::vec2(200.0, 5.0));
        assert_eq!(h.labels(), LABELS);
        h.drag(2, |h| h.handle(4) + egui::vec2(200.0, 400.0));
        assert_eq!(h.labels(), LABELS);
    }

    #[test]
    fn drop_after_autoscroll_in_short_window() {
        let mut h = Harness::new(300.0);
        // Hover the bottom edge until the gap between D and E scrolls into
        // a calm area, then drop there.
        h.drag_steps(0, 150, |h| {
            let t = between(h, 3, 4);
            if t.y > h.screen.bottom() - 70.0 {
                pos2(t.x, h.screen.bottom() - 10.0)
            } else {
                t
            }
        });
        assert_eq!(h.labels(), ["B", "C", "D", "A", "E"]);
    }

    #[test]
    fn release_while_scrolling_drops_on_the_line_that_was_shown() {
        let mut h = Harness::new(300.0);
        h.drag(0, |h| pos2(h.handle(0).x + 200.0, h.screen.bottom() - 10.0));
        let shown = h.last_shown.expect("a line was shown before release");
        let mut want: Vec<&str> = LABELS.to_vec();
        let moved = want.remove(0);
        want.insert(super::slot_to_index(0, shown), moved);
        assert_eq!(h.labels(), want);
    }
}

#[cfg(test)]
mod timestamp_tests {
    use super::format_timestamp;

    #[test]
    fn formats_date_and_time_or_dash() {
        assert_eq!(format_timestamp(0), "-");
        let t = format_timestamp(1_800_000_000_000);
        assert_eq!(t.len(), 16, "{t}");
        assert_eq!(&t[4..5], "-");
        assert_eq!(&t[13..14], ":");
    }
}
