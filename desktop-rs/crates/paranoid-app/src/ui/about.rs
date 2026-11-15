//! About page: logo with a breathing glow over the animated backdrop, version,
//! the security facts of the vault and the project links.

use super::{backdrop, widgets::*, Env, Nav};
use crate::theme;
use eframe::egui::{self, Align2, Color32, FontId, RichText, Sense, TextureHandle, Ui};

/// Project home page.
const REPO_URL: &str = "https://github.com/fsoft72/paranoid_password_manager";
/// Logo shown on the page (the same PNG as the window icon).
const LOGO_PNG: &[u8] = include_bytes!("../../assets/icon-256.png");
/// Logo edge in points.
const LOGO_SIZE: f32 = 112.0;
/// Corner radius of the logo tile.
const LOGO_RADIUS: u8 = 26;
/// Width of the content column.
const COLUMN_WIDTH: f32 = 560.0;
/// Security facts: (title, detail).
const FACTS: [(&str, &str); 3] = [
    (
        "Zero knowledge",
        "Your master password never leaves this device.",
    ),
    (
        "AES-256-GCM x3",
        "Triple authenticated encryption of every file.",
    ),
    (
        "PBKDF2 + HKDF",
        "210 000 iterations, one derived key per purpose.",
    ),
];

/// Logo texture, decoded once and kept in the egui data store.
pub fn logo(ctx: &egui::Context) -> Option<TextureHandle> {
    let id = egui::Id::new("about_logo");
    if let Some(t) = ctx.data(|d| d.get_temp::<TextureHandle>(id)) {
        return Some(t);
    }
    let icon = eframe::icon_data::from_png_bytes(LOGO_PNG).ok()?;
    let image = egui::ColorImage::from_rgba_unmultiplied(
        [icon.width as usize, icon.height as usize],
        &icon.rgba,
    );
    let tex = ctx.load_texture("about_logo", image, egui::TextureOptions::LINEAR);
    ctx.data_mut(|d| d.insert_temp(id, tex.clone()));
    Some(tex)
}

/// Text that the "Copy version info" button puts in the clipboard.
fn version_info() -> String {
    format!(
        "Paranoid Password Manager {} (desktop, Rust + egui) - {} {} - vault format 4",
        env!("CARGO_PKG_VERSION"),
        std::env::consts::OS,
        std::env::consts::ARCH
    )
}

/// Paints the animated backdrop over the whole `rect` (call before the content).
pub fn paint_backdrop(ctx: &egui::Context, ui: &Ui, rect: egui::Rect) {
    backdrop::paint(ctx, &ui.painter_at(rect), rect);
}

/// Logo with three breathing rings.
fn logo_with_glow(ui: &mut Ui) {
    let size = LOGO_SIZE + 96.0;
    let (rect, _) = ui.allocate_exact_size(egui::vec2(size, size), Sense::hover());
    let t = ui.input(|i| i.time) as f32;
    for (i, r) in [LOGO_SIZE * 0.78, LOGO_SIZE * 0.98, LOGO_SIZE * 1.2]
        .into_iter()
        .enumerate()
    {
        let phase = (t * 0.9 - i as f32 * 0.6).sin() * 0.5 + 0.5;
        ui.painter().circle_stroke(
            rect.center(),
            r + phase * 6.0,
            egui::Stroke::new(1.0_f32, theme::PRIMARY.gamma_multiply(0.10 + 0.22 * phase)),
        );
    }
    ui.painter().circle_filled(
        rect.center(),
        LOGO_SIZE * 0.72,
        theme::PRIMARY.gamma_multiply(0.10),
    );
    let logo_rect = egui::Rect::from_center_size(rect.center(), egui::vec2(LOGO_SIZE, LOGO_SIZE));
    if let Some(tex) = logo(ui.ctx()) {
        egui::Image::from_texture(&tex)
            .fit_to_exact_size(logo_rect.size())
            .corner_radius(egui::CornerRadius::same(LOGO_RADIUS))
            .paint_at(ui, logo_rect);
    }
}

/// One security fact tile.
fn fact_tile(ui: &mut Ui, width: f32, title: &str, detail: &str) {
    egui::Frame::new()
        .fill(theme::SURFACE.gamma_multiply(0.85))
        .stroke(egui::Stroke::new(1.0_f32, theme::FIELD_ROW_BORDER))
        .corner_radius(egui::CornerRadius::same(theme::RADIUS_CARD))
        .inner_margin(egui::Margin::symmetric(14, 12))
        .show(ui, |ui| {
            ui.set_width(width - 28.0);
            ui.set_min_height(74.0);
            ui.vertical(|ui| {
                ui.spacing_mut().item_spacing.y = 4.0;
                ui.label(semibold(title, 13.0).color(theme::SECONDARY));
                ui.label(RichText::new(detail).size(12.0).color(theme::MUTED));
            });
        });
}

/// Draws the page; the caller paints the backdrop first.
pub fn about(ui: &mut Ui, env: &mut Env) -> Option<Nav> {
    let full = ui.max_rect();
    let width = COLUMN_WIDTH.min(full.width());
    let col = egui::Rect::from_min_size(
        egui::pos2(full.center().x - width / 2.0, full.top()),
        egui::vec2(width, full.height()),
    );
    ui.scope_builder(
        egui::UiBuilder::new()
            .max_rect(col)
            .layout(egui::Layout::top_down(egui::Align::Center)),
        |ui| {
            ui.add_space(24.0);
            logo_with_glow(ui);
            ui.label(semibold("Paranoid Password Manager", 26.0));
            ui.add_space(2.0);
            ui.label(
                RichText::new("Your secrets. Your device. Nobody else.")
                    .size(14.0)
                    .color(theme::MUTED),
            );
            ui.add_space(10.0);
            version_chip(ui);
            ui.add_space(22.0);

            let gap = 10.0;
            let tile_w = (width - gap * 2.0) / 3.0;
            ui.horizontal(|ui| {
                ui.spacing_mut().item_spacing.x = gap;
                for (title, detail) in FACTS {
                    fact_tile(ui, tile_w, title, detail);
                }
            });
            ui.add_space(22.0);

            ui.horizontal(|ui| {
                let buttons_w = 138.0 + 140.0 + ui.spacing().item_spacing.x;
                ui.add_space(((width - buttons_w) / 2.0).max(0.0));
                if primary_button(ui, "Open on GitHub").clicked() {
                    let _ = open::that(REPO_URL);
                }
                if ui
                    .button("Copy version info")
                    .on_hover_text("Copy version and platform for a bug report")
                    .clicked()
                {
                    ui.ctx().copy_text(version_info());
                    env.toasts.ok("Version info copied");
                }
            });
            ui.add_space(18.0);
            ui.label(
                RichText::new(
                    "Compatible with the Flutter app: same vault format 4, same Google Drive remote.",
                )
                .size(12.0)
                .color(theme::MUTED),
            );
            ui.add_space(4.0);
            ui.label(
                RichText::new("MIT License - (C) Copyright OS3 srl - Fabio Rotondo")
                    .size(12.0)
                    .color(Color32::WHITE),
            );
        },
    );
    None
}

/// Rounded-square pill with the version number.
fn version_chip(ui: &mut Ui) {
    let text = format!("v{}", env!("CARGO_PKG_VERSION"));
    let galley = ui.painter().layout_no_wrap(
        text.clone(),
        FontId::new(12.5, theme::semibold()),
        theme::SECONDARY,
    );
    let size = galley.size() + egui::vec2(20.0, 8.0);
    let (rect, _) = ui.allocate_exact_size(size, Sense::hover());
    let r = egui::CornerRadius::same(theme::RADIUS_CTRL);
    ui.painter().rect_filled(rect, r, theme::INPUT_FILL_BLUE);
    ui.painter().rect_stroke(
        rect,
        r,
        egui::Stroke::new(1.0_f32, theme::PRIMARY.gamma_multiply(0.5)),
        egui::StrokeKind::Inside,
    );
    ui.painter().text(
        rect.center(),
        Align2::CENTER_CENTER,
        text,
        FontId::new(12.5, theme::semibold()),
        theme::SECONDARY,
    );
}
