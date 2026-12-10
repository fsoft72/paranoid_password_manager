use super::{Env, Toast, ToastKind, Toasts};
use crate::glyphs::{self, Ico};
use crate::{icons, theme};
use eframe::egui::{self, Align2, Color32, FontId, Response, RichText, Sense, Ui};
use paranoid_core::model::{normalize_tag, VaultEntry};

/// Vertical inner margin of every text input.
const INPUT_V_MARGIN: f32 = 9.0;
/// Maximum number of suggestions shown under the workspace tag input.
const MAX_TAG_SUGGESTIONS: usize = 8;
/// Visible rows of a text area before it scrolls.
const TEXT_AREA_ROWS: usize = 4;

/// Rounded-square badge with the entry icon (glyph or monogram) in the chosen colour.
pub fn icon_badge(ui: &mut Ui, icon: Option<&str>, color: Option<&str>, size: f32) {
    let (rect, _) = ui.allocate_exact_size(egui::vec2(size, size), Sense::hover());
    let c = color
        .and_then(theme::parse_hex_color)
        .unwrap_or(theme::PRIMARY);
    let radius = egui::CornerRadius::same((size * 0.22).round() as u8);
    ui.painter()
        .rect_filled(rect, radius, c.gamma_multiply(0.16));
    ui.painter().rect_stroke(
        rect,
        radius,
        egui::Stroke::new(1.0_f32, c.gamma_multiply(0.45)),
        egui::StrokeKind::Inside,
    );
    let g = icons::glyph(icon);
    let fs = if g.chars().count() > 1 && g.is_ascii() {
        size * 0.38
    } else {
        size * 0.5
    };
    ui.painter().text(
        rect.center(),
        Align2::CENTER_CENTER,
        g,
        FontId::proportional(fs),
        c,
    );
}

pub fn heading(ui: &mut Ui, text: &str) {
    ui.label(RichText::new(text).size(22.0).family(theme::semibold()));
}

/// Semi-bold text of `size` points.
pub fn semibold(text: impl Into<String>, size: f32) -> RichText {
    RichText::new(text).size(size).family(theme::semibold())
}

pub fn muted(ui: &mut Ui, text: &str) {
    ui.label(RichText::new(text).color(theme::MUTED).size(12.0));
}

pub fn field_label(ui: &mut Ui, text: &str) {
    ui.label(
        RichText::new(text.to_uppercase())
            .color(theme::LABEL)
            .size(11.0)
            .family(theme::semibold()),
    );
}

/// Solid accent button: the one main action of a screen. Hover / press colours
/// come from the widget visuals, so the label is drawn once (crisp text).
pub fn primary_button(ui: &mut Ui, text: &str) -> Response {
    ui.scope(|ui| {
        let w = &mut ui.visuals_mut().widgets;
        for (s, fill) in [
            (&mut w.inactive, theme::PRIMARY),
            (&mut w.hovered, theme::PRIMARY_HOVER),
            (&mut w.active, theme::PRIMARY_ACTIVE),
        ] {
            s.weak_bg_fill = fill;
            s.bg_fill = fill;
            s.bg_stroke = egui::Stroke::NONE;
            s.fg_stroke = egui::Stroke::new(1.0_f32, theme::ON_ACCENT);
        }
        ui.add(egui::Button::new(
            RichText::new(text).family(theme::semibold()),
        ))
        .on_hover_cursor(egui::CursorIcon::PointingHand)
    })
    .inner
}

/// Outlined destructive button (red hairline, tinted on hover).
pub fn danger_button(ui: &mut Ui, text: &str) -> Response {
    ui.scope(|ui| {
        let w = &mut ui.visuals_mut().widgets;
        for (s, a) in [
            (&mut w.inactive, 0.0),
            (&mut w.hovered, 0.18),
            (&mut w.active, 0.30),
        ] {
            let fill = theme::ERROR.gamma_multiply(a);
            s.weak_bg_fill = fill;
            s.bg_fill = fill;
            s.bg_stroke = egui::Stroke::new(1.0_f32, theme::ERROR.gamma_multiply(0.6 + a));
            s.fg_stroke = egui::Stroke::new(1.0_f32, theme::ERROR);
        }
        ui.add(egui::Button::new(text))
            .on_hover_cursor(egui::CursorIcon::PointingHand)
    })
    .inner
}

/// Square, frameless icon button. `glyph` is a legacy emoji string that maps
/// to a vector icon (see `Ico::from_legacy`) or plain text.
pub fn icon_button(ui: &mut Ui, glyph: &str, tip: &str) -> Response {
    match Ico::from_legacy(glyph) {
        Some(ico) => ico_button(ui, ico, tip),
        None => ui
            .add(
                egui::Button::new(RichText::new(glyph).size(15.0))
                    .frame(false)
                    .min_size(egui::vec2(28.0, 28.0)),
            )
            .on_hover_text(tip),
    }
}

/// Square icon button with a vector icon, hover background and tooltip.
pub fn ico_button(ui: &mut Ui, ico: Ico, tip: &str) -> Response {
    let (rect, resp) = ui.allocate_exact_size(egui::vec2(28.0, 28.0), Sense::click());
    let resp = resp
        .on_hover_text(tip)
        .on_hover_cursor(egui::CursorIcon::PointingHand);
    if resp.hovered() {
        ui.painter().rect_filled(
            rect,
            egui::CornerRadius::same(theme::RADIUS_CTRL),
            theme::INPUT_FILL_BLUE,
        );
    }
    let color = if resp.hovered() {
        Color32::WHITE
    } else {
        theme::LABEL
    };
    glyphs::paint(ui.painter(), rect, ico, color);
    resp
}

pub fn card<R>(ui: &mut Ui, add: impl FnOnce(&mut Ui) -> R) -> R {
    card_resp(ui, add).inner
}

pub fn card_resp<R>(ui: &mut Ui, add: impl FnOnce(&mut Ui) -> R) -> egui::InnerResponse<R> {
    egui::Frame::new()
        .fill(theme::FIELD_ROW_BG)
        .stroke(egui::Stroke::new(1.0_f32, theme::FIELD_ROW_BORDER))
        .corner_radius(egui::CornerRadius::same(theme::RADIUS_CARD))
        .inner_margin(egui::Margin::symmetric(16, 12))
        .show(ui, |ui| {
            ui.set_min_width(ui.available_width());
            add(ui)
        })
}

/// Single-line `TextEdit` with the app-wide taller input size.
pub fn input(text: &mut String) -> egui::TextEdit<'_> {
    egui::TextEdit::singleline(text).margin(egui::vec2(8.0, INPUT_V_MARGIN))
}

/// Single-line text input (optionally masked) with a show/hide toggle.
pub fn secret_input(ui: &mut Ui, text: &mut String, show: &mut bool, hint: &str) -> Response {
    ui.horizontal(|ui| {
        let w = ui.available_width() - 52.0;
        let r = ui.add(
            input(text)
                .password(!*show)
                .hint_text(hint)
                .desired_width(w),
        );
        if icon_button(
            ui,
            if *show { "🙈" } else { "👁" },
            if *show { "Hide" } else { "Show" },
        )
        .clicked()
        {
            *show = !*show;
        }
        r
    })
    .inner
}

pub fn text_input(ui: &mut Ui, text: &mut String, hint: &str) -> Response {
    ui.add(input(text).hint_text(hint).desired_width(f32::INFINITY))
}

/// Multi-line text input (text area) filling the available width.
pub fn text_area(ui: &mut Ui, text: &mut String, hint: &str) -> Response {
    ui.add(
        egui::TextEdit::multiline(text)
            .margin(egui::vec2(8.0, INPUT_V_MARGIN))
            .hint_text(hint)
            .desired_rows(TEXT_AREA_ROWS)
            .desired_width(f32::INFINITY),
    )
}

/// Workspaces not yet in `selected` whose name contains `query`
/// (case-insensitive), as `(id, name)`. An empty query suggests nothing.
pub fn tag_suggestions<'a>(
    all: &'a [(String, String)],
    selected: &[String],
    query: &str,
) -> Vec<&'a (String, String)> {
    let q = query.trim().to_lowercase();
    if q.is_empty() {
        return vec![];
    }
    all.iter()
        .filter(|(id, name)| !selected.contains(id) && name.to_lowercase().contains(&q))
        .take(MAX_TAG_SUGGESTIONS)
        .collect()
}

/// Workspaces of an item as tags: the selected ones (each with a small "x" to
/// remove it) and an input that suggests the others by name. `all` holds
/// `(id, name)` of every workspace, `selected` the item's workspace ids and
/// `query` the text typed in the input. Enter adds the first suggestion.
pub fn workspace_tags(
    ui: &mut Ui,
    selected: &mut Vec<String>,
    all: &[(String, String)],
    query: &mut String,
) {
    let mut remove = None;
    ui.horizontal_wrapped(|ui| {
        for id in selected.iter() {
            let Some((_, name)) = all.iter().find(|(i, _)| i == id) else {
                continue;
            };
            egui::Frame::new()
                .fill(theme::INPUT_FILL_BLUE)
                .corner_radius(egui::CornerRadius::same(theme::RADIUS_CTRL))
                .stroke(egui::Stroke::new(
                    1.0_f32,
                    theme::PRIMARY.gamma_multiply(0.35),
                ))
                .inner_margin(egui::Margin::symmetric(8, 2))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.label(RichText::new(name).color(theme::SECONDARY).size(12.0));
                        let x = egui::Button::new(RichText::new("\u{d7}").size(12.0)).frame(false);
                        if ui.add(x).on_hover_text("Remove").clicked() {
                            remove = Some(id.clone());
                        }
                    });
                });
        }
    });
    if let Some(id) = remove {
        selected.retain(|x| x != &id);
    }

    let resp = text_input(ui, query, "Add workspace...");
    if query.trim().is_empty() {
        return;
    }
    let matches = tag_suggestions(all, selected, query);
    let enter = resp.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
    let mut pick = enter
        .then(|| matches.first().map(|(id, _)| id.clone()))
        .flatten();
    if matches.is_empty() {
        muted(ui, "No matching workspace");
    }
    ui.horizontal_wrapped(|ui| {
        for (id, name) in &matches {
            if ui.button(name.as_str()).clicked() {
                pick = Some(id.clone());
            }
        }
    });
    if let Some(id) = pick {
        selected.push(id);
        query.clear();
        resp.request_focus();
    }
}

/// Tags from `all` not yet in `selected` that contain `query`. An empty query
/// suggests nothing.
pub fn free_tag_suggestions<'a>(
    all: &'a [String],
    selected: &[String],
    query: &str,
) -> Vec<&'a String> {
    let q = normalize_tag(query);
    if q.is_empty() {
        return vec![];
    }
    all.iter()
        .filter(|t| !selected.contains(t) && t.contains(&q))
        .take(MAX_TAG_SUGGESTIONS)
        .collect()
}

/// Small rounded chip that shows `text` with a "x" button. Returns true when
/// the "x" is clicked.
pub fn removable_chip(ui: &mut Ui, text: &str, tip: &str) -> bool {
    let mut clicked = false;
    egui::Frame::new()
        .fill(theme::INPUT_FILL_BLUE)
        .corner_radius(egui::CornerRadius::same(theme::RADIUS_CTRL))
        .stroke(egui::Stroke::new(
            1.0_f32,
            theme::PRIMARY.gamma_multiply(0.35),
        ))
        .inner_margin(egui::Margin::symmetric(8, 2))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                ui.label(RichText::new(text).color(theme::SECONDARY).size(12.0));
                let x = egui::Button::new(RichText::new("\u{d7}").size(12.0)).frame(false);
                clicked = ui.add(x).on_hover_text(tip).clicked();
            });
        });
    clicked
}

/// Tag editor of an entry: the current tags (each with a small "x"), an input
/// that is forced to lower case and suggests the tags in `all`. Enter adds the
/// typed text, even when it is a new tag.
pub fn tag_editor(ui: &mut Ui, entry: &mut VaultEntry, all: &[String], query: &mut String) {
    let mut remove = None;
    ui.horizontal_wrapped(|ui| {
        for tag in &entry.tags {
            if removable_chip(ui, tag, "Remove") {
                remove = Some(tag.clone());
            }
        }
    });
    if let Some(tag) = remove {
        entry.tags.retain(|t| t != &tag);
    }

    let resp = text_input(ui, query, "Add tag...");
    *query = query.to_lowercase();
    let enter = resp.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
    let mut pick = (enter && !query.trim().is_empty()).then(|| query.clone());
    ui.horizontal_wrapped(|ui| {
        for tag in free_tag_suggestions(all, &entry.tags, query) {
            if ui.button(tag.as_str()).clicked() {
                pick = Some(tag.clone());
            }
        }
    });
    if let Some(tag) = pick {
        entry.add_tag(&tag);
        query.clear();
        resp.request_focus();
    }
}

/// Copy button that copies via the clipboard manager and shows a toast.
pub fn copy_button(ui: &mut Ui, env: &mut Env, value: &str, sensitive: bool, what: &str) {
    if icon_button(ui, "🗐", "Copy").clicked() {
        env.copy(value, sensitive);
        let extra = if sensitive && env.settings.clipboard_clear_secs > 0 {
            format!(" (cleared in {}s)", env.settings.clipboard_clear_secs)
        } else {
            String::new()
        };
        let mut w = what.to_string();
        if let Some(c) = w.get_mut(0..1) {
            c.make_ascii_uppercase();
        }
        env.toasts.info(format!("{w} copied{extra}"));
    }
}

/// Five-segment strength meter with the verdict as text.
pub fn strength_meter(ui: &mut Ui, score: u8) {
    let color = match score {
        0..=1 => theme::ERROR,
        2 => theme::TERTIARY,
        3 => theme::SECONDARY,
        _ => theme::OK,
    };
    ui.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = 3.0;
        for i in 0..5u8 {
            let (r, _) = ui.allocate_exact_size(egui::vec2(34.0, 4.0), Sense::hover());
            let on = i < score;
            ui.painter().rect_filled(
                r,
                egui::CornerRadius::same(1),
                if on { color } else { theme::FIELD_ROW_BORDER },
            );
        }
        ui.add_space(6.0);
        ui.label(
            RichText::new(paranoid_core::security::strength_label(score))
                .color(color)
                .size(12.0),
        );
    });
}

/// Modal window; returns false when closed.
pub fn modal(ctx: &egui::Context, title: &str, add: impl FnOnce(&mut Ui)) {
    egui::Window::new(title)
        .collapsible(false)
        .resizable(false)
        .anchor(Align2::CENTER_CENTER, [0.0, 0.0])
        .min_width(360.0)
        .show(ctx, add);
}

pub fn draw_toasts(ctx: &egui::Context, toasts: &mut Toasts) {
    let now = std::time::Instant::now();
    toasts.0.retain(|t| t.until > now);
    if toasts.0.is_empty() {
        return;
    }
    egui::Area::new(egui::Id::new("toasts"))
        .anchor(Align2::RIGHT_BOTTOM, [-16.0, -16.0])
        .order(egui::Order::Foreground)
        .show(ctx, |ui| {
            for Toast { text, kind, .. } in &toasts.0 {
                let c = match kind {
                    ToastKind::Ok => theme::OK,
                    ToastKind::Error => theme::ERROR,
                    ToastKind::Info => theme::PRIMARY,
                };
                egui::Frame::new()
                    .fill(theme::SURFACE)
                    .stroke(egui::Stroke::new(1.0_f32, theme::FIELD_ROW_BORDER))
                    .corner_radius(egui::CornerRadius::same(theme::RADIUS_CARD))
                    .shadow(egui::Shadow {
                        offset: [0, 6],
                        blur: 18,
                        spread: 0,
                        color: Color32::from_black_alpha(140),
                    })
                    .inner_margin(egui::Margin::symmetric(14, 10))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            let (dot, _) =
                                ui.allocate_exact_size(egui::vec2(3.0, 18.0), Sense::hover());
                            ui.painter()
                                .rect_filled(dot, egui::CornerRadius::same(1), c);
                            ui.label(RichText::new(text).color(theme::TEXT));
                        });
                    });
            }
        });
    ctx.request_repaint_after(std::time::Duration::from_millis(500));
}

/// Parses a "path" typed by the user; strips surrounding quotes/whitespace.
pub fn clean_path(s: &str) -> std::path::PathBuf {
    std::path::PathBuf::from(s.trim().trim_matches('"').trim_matches('\''))
}

#[cfg(test)]
mod tests {
    use super::{free_tag_suggestions, tag_suggestions};

    fn all() -> Vec<(String, String)> {
        ["Work", "Home", "Homelab", "Bank"]
            .iter()
            .enumerate()
            .map(|(i, n)| (format!("w{i}"), n.to_string()))
            .collect()
    }

    #[test]
    fn free_tag_suggestions_match_lower_cased_query_and_skip_selected() {
        let all = [
            "bank".to_string(),
            "home".to_string(),
            "homelab".to_string(),
        ];
        let got = free_tag_suggestions(&all, &["home".to_string()], " HOM ");
        assert_eq!(got, [&all[2]]);
        assert!(free_tag_suggestions(&all, &[], "  ").is_empty());
    }

    #[test]
    fn empty_query_suggests_nothing() {
        assert!(tag_suggestions(&all(), &[], "  ").is_empty());
    }

    #[test]
    fn suggestions_are_case_insensitive_and_skip_selected() {
        let all = all();
        let got: Vec<&str> = tag_suggestions(&all, &["w1".to_string()], "HOM")
            .iter()
            .map(|(_, n)| n.as_str())
            .collect();
        assert_eq!(got, ["Homelab"]);
    }
}
