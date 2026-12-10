//! Password generator dialog: live preview, length slider with presets and
//! character-set toggles.

use super::widgets::*;
use crate::theme;
use eframe::egui::{self, text::LayoutJob, FontId, RichText, Sense, TextFormat, Ui};
use paranoid_core::security::{
    generate_password, is_generator_symbol, password_strength, symbol_count,
    DEFAULT_GENERATED_LENGTH,
};

/// Shortest password the generator offers.
pub const MIN_LENGTH: usize = 8;
/// Longest password the generator offers.
pub const MAX_LENGTH: usize = 64;
/// One-click length presets shown under the slider.
const LENGTH_PRESETS: [usize; 5] = [12, 16, 20, 24, 32];
/// Width of the dialog content.
const DIALOG_WIDTH: f32 = 460.0;
/// Font size of the password preview.
const PREVIEW_FONT_SIZE: f32 = 19.0;
/// Height of the custom length slider hit box.
const SLIDER_HEIGHT: f32 = 24.0;
/// Thickness of the slider rail.
const SLIDER_RAIL: f32 = 6.0;
/// Radius of the slider knob.
const SLIDER_KNOB: f32 = 9.0;

/// Generator dialog state: target field, options and the current candidate.
pub struct GeneratorState {
    pub field: String,
    pub len: usize,
    pub upper: bool,
    pub digits: bool,
    pub symbols: bool,
    pub preview: String,
}

impl GeneratorState {
    /// New state for `field` with the default options and a fresh password.
    pub fn new(field: &str) -> Self {
        let mut g = Self {
            field: field.to_string(),
            len: DEFAULT_GENERATED_LENGTH,
            upper: true,
            digits: true,
            symbols: true,
            preview: String::new(),
        };
        g.regenerate();
        g
    }

    /// Replaces the preview with a new password for the current options.
    pub fn regenerate(&mut self) {
        self.preview = generate_password(self.len, self.upper, self.digits, self.symbols);
    }
}

/// What the user chose in the dialog this frame.
pub enum GeneratorOutcome {
    Open,
    Use,
    Cancel,
}

/// Draws the generator dialog and reports whether the user accepted or closed it.
pub fn generator_window(ctx: &egui::Context, g: &mut GeneratorState) -> GeneratorOutcome {
    let mut outcome = GeneratorOutcome::Open;
    modal(ctx, "Password generator", |ui| {
        ui.set_width(DIALOG_WIDTH);
        ui.spacing_mut().item_spacing.y = 8.0;

        let changed_preview = preview_card(ui, g);
        ui.add_space(6.0);
        let changed_len = length_section(ui, &mut g.len);
        ui.add_space(6.0);
        let changed_sets = charset_section(ui, g);
        if changed_preview || changed_len || changed_sets {
            g.regenerate();
        }

        ui.add_space(4.0);
        ui.separator();
        ui.horizontal(|ui| {
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if primary_button(ui, "Use password").clicked() {
                    outcome = GeneratorOutcome::Use;
                }
                if ui.button("Cancel").clicked() {
                    outcome = GeneratorOutcome::Cancel;
                }
            });
        });
    });
    if ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
        return GeneratorOutcome::Cancel;
    }
    outcome
}

/// Large coloured preview with the strength meter and a "Regenerate" button.
/// Returns true when the user asked for a new password.
fn preview_card(ui: &mut Ui, g: &GeneratorState) -> bool {
    let mut regenerate = false;
    egui::Frame::new()
        .fill(theme::INPUT_FILL)
        .stroke(egui::Stroke::new(1.0_f32, theme::FIELD_ROW_BORDER))
        .corner_radius(egui::CornerRadius::same(theme::RADIUS_CARD))
        .inner_margin(egui::Margin::symmetric(16, 14))
        .show(ui, |ui| {
            ui.set_min_width(ui.available_width());
            let mut job = coloured_password(&g.preview);
            job.wrap.max_width = ui.available_width();
            ui.label(job);
            ui.add_space(6.0);
            ui.horizontal(|ui| {
                strength_meter(ui, password_strength(&g.preview));
                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                    regenerate = ui
                        .button("Regenerate")
                        .on_hover_text("Generate another password with the same options")
                        .clicked();
                });
            });
        });
    regenerate
}

/// Lays out `pw` in monospace, tinting digits and symbols so they are easy to tell apart.
fn coloured_password(pw: &str) -> LayoutJob {
    let mut job = LayoutJob::default();
    for c in pw.chars() {
        let color = if c.is_ascii_digit() {
            theme::SECONDARY
        } else if is_generator_symbol(c) {
            theme::TERTIARY
        } else {
            theme::TEXT
        };
        let format = TextFormat {
            font_id: FontId::monospace(PREVIEW_FONT_SIZE),
            color,
            ..Default::default()
        };
        job.append(&c.to_string(), 0.0, format);
    }
    job
}

/// "Length" header with the value, a slider with -/+ steppers and presets.
/// Returns true when the length changed.
fn length_section(ui: &mut Ui, len: &mut usize) -> bool {
    let before = *len;
    ui.horizontal(|ui| {
        field_label(ui, "Length");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            ui.label(RichText::new("characters").color(theme::MUTED).size(12.0));
            ui.label(semibold(len.to_string(), 18.0).color(theme::TEXT));
        });
    });
    ui.horizontal(|ui| {
        if ui
            .add_enabled(
                *len > MIN_LENGTH,
                egui::Button::new("-").min_size(egui::vec2(28.0, 28.0)),
            )
            .on_hover_text("One character less")
            .clicked()
        {
            *len -= 1;
        }
        let slider_w = ui.available_width() - 28.0 - ui.spacing().item_spacing.x;
        length_slider(ui, len, slider_w);
        if ui
            .add_enabled(
                *len < MAX_LENGTH,
                egui::Button::new("+").min_size(egui::vec2(28.0, 28.0)),
            )
            .on_hover_text("One character more")
            .clicked()
        {
            *len += 1;
        }
    });
    ui.horizontal(|ui| {
        muted(ui, "Presets");
        for p in LENGTH_PRESETS {
            if ui.selectable_label(*len == p, p.to_string()).clicked() {
                *len = p;
            }
        }
    });
    *len != before
}

/// Horizontal slider with a visible rail, an accent fill up to the value and a
/// round knob; also reacts to the arrow keys while hovered.
fn length_slider(ui: &mut Ui, len: &mut usize, width: f32) {
    let (rect, resp) =
        ui.allocate_exact_size(egui::vec2(width, SLIDER_HEIGHT), Sense::click_and_drag());
    let resp = resp.on_hover_cursor(egui::CursorIcon::PointingHand);
    let left = rect.left() + SLIDER_KNOB;
    let span = (rect.width() - 2.0 * SLIDER_KNOB).max(1.0);
    let steps = (MAX_LENGTH - MIN_LENGTH) as f32;
    if let Some(pos) = resp.interact_pointer_pos() {
        let t = ((pos.x - left) / span).clamp(0.0, 1.0);
        *len = MIN_LENGTH + (t * steps).round() as usize;
    }
    if resp.hovered() {
        let (l, r) = ui.input(|i| {
            (
                i.key_pressed(egui::Key::ArrowLeft),
                i.key_pressed(egui::Key::ArrowRight),
            )
        });
        if l && *len > MIN_LENGTH {
            *len -= 1;
        }
        if r && *len < MAX_LENGTH {
            *len += 1;
        }
    }

    let t = (*len - MIN_LENGTH) as f32 / steps;
    let knob_x = left + t * span;
    let cy = rect.center().y;
    let rail = egui::Rect::from_min_max(
        egui::pos2(left, cy - SLIDER_RAIL / 2.0),
        egui::pos2(left + span, cy + SLIDER_RAIL / 2.0),
    );
    let radius = egui::CornerRadius::same((SLIDER_RAIL / 2.0) as u8);
    let p = ui.painter();
    p.rect_filled(rail, radius, theme::FIELD_ROW_BORDER);
    p.rect_filled(
        egui::Rect::from_min_max(rail.min, egui::pos2(knob_x, rail.max.y)),
        radius,
        theme::PRIMARY,
    );
    let knob_fill = if resp.hovered() || resp.dragged() {
        theme::PRIMARY_HOVER
    } else {
        theme::PRIMARY
    };
    p.circle(
        egui::pos2(knob_x, cy),
        SLIDER_KNOB,
        knob_fill,
        egui::Stroke::new(2.0_f32, theme::TEXT),
    );
}

/// Character-set toggles with a short sample of each set.
/// Returns true when any toggle changed.
fn charset_section(ui: &mut Ui, g: &mut GeneratorState) -> bool {
    field_label(ui, "Characters");
    let mut changed = false;
    card(ui, |ui| {
        ui.spacing_mut().item_spacing.y = 6.0;
        ui.horizontal(|ui| {
            ui.add_enabled(false, egui::Checkbox::new(&mut true, "Lowercase"));
            charset_hint(ui, "a-z, always included");
        });
        ui.horizontal(|ui| {
            changed |= ui.checkbox(&mut g.upper, "Uppercase").changed();
            charset_hint(ui, "A-Z");
        });
        ui.horizontal(|ui| {
            changed |= ui.checkbox(&mut g.digits, "Digits").changed();
            charset_hint(ui, "0-9");
        });
        ui.horizontal(|ui| {
            changed |= ui.checkbox(&mut g.symbols, "Symbols").changed();
            let n = symbol_count(g.len);
            let plural = if n == 1 { "" } else { "s" };
            charset_hint(ui, &format!("!@#$%... ({n} symbol{plural}, easy to type)"));
        });
    });
    changed
}

/// Right-aligned muted description next to a character-set toggle.
fn charset_hint(ui: &mut Ui, text: &str) {
    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
        muted(ui, text);
    });
}
