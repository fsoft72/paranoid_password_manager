//! Dark-blue theme from TEMPLATE.md / `lib/config/app_colors.dart`.

use eframe::egui::{self, Color32, CornerRadius, Stroke};

pub const DEEP_DARK: Color32 = Color32::from_rgb(0x16, 0x16, 0x20);
pub const NAVY_DARK: Color32 = Color32::from_rgb(0x0D, 0x10, 0x30);
pub const INPUT_FILL: Color32 = Color32::from_rgb(0x25, 0x25, 0x30);
pub const INPUT_FILL_BLUE: Color32 = Color32::from_rgb(0x1A, 0x1A, 0x3E);
pub const FIELD_ROW_BG: Color32 = Color32::from_rgb(0x1C, 0x1C, 0x30);
pub const FIELD_ROW_BORDER: Color32 = Color32::from_rgb(0x2A, 0x2A, 0x45);
pub const PRIMARY: Color32 = Color32::from_rgb(62, 106, 230);
pub const SECONDARY: Color32 = Color32::from_rgb(109, 133, 211);
pub const TERTIARY: Color32 = Color32::from_rgb(219, 205, 8);
pub const SURFACE: Color32 = Color32::from_rgb(0x1C, 0x1B, 0x1F);
pub const ERROR: Color32 = Color32::from_rgb(0xCF, 0x66, 0x79);
pub const OK: Color32 = Color32::from_rgb(0x4C, 0xAF, 0x50);
pub const LABEL: Color32 = Color32::from_rgb(0xA9, 0xC1, 0xFF);
pub const MUTED: Color32 = Color32::from_rgb(0x9A, 0xA0, 0xB8);

pub fn apply(ctx: &egui::Context) {
    let mut v = egui::Visuals::dark();
    v.panel_fill = DEEP_DARK;
    v.window_fill = SURFACE;
    v.extreme_bg_color = INPUT_FILL;
    v.faint_bg_color = FIELD_ROW_BG;
    v.hyperlink_color = SECONDARY;
    v.selection.bg_fill = PRIMARY.gamma_multiply(0.6);
    v.window_corner_radius = CornerRadius::same(14);
    v.window_stroke = Stroke::new(1.0_f32, FIELD_ROW_BORDER);
    let r = CornerRadius::same(10);
    for w in [
        &mut v.widgets.noninteractive,
        &mut v.widgets.inactive,
        &mut v.widgets.hovered,
        &mut v.widgets.active,
        &mut v.widgets.open,
    ] {
        w.corner_radius = r;
    }
    v.widgets.inactive.bg_stroke = Stroke::new(1.0_f32, Color32::from_gray(95));
    v.widgets.hovered.bg_stroke = Stroke::new(1.0_f32, SECONDARY);
    v.widgets.inactive.bg_fill = INPUT_FILL;
    v.widgets.inactive.weak_bg_fill = INPUT_FILL;
    v.widgets.hovered.weak_bg_fill = INPUT_FILL_BLUE;
    v.widgets.hovered.bg_fill = INPUT_FILL_BLUE;
    v.widgets.active.weak_bg_fill = PRIMARY.gamma_multiply(0.7);
    ctx.set_visuals(v);
    ctx.style_mut(|s| {
        s.spacing.item_spacing = egui::vec2(8.0, 8.0);
        s.spacing.button_padding = egui::vec2(12.0, 6.0);
        s.spacing.interact_size.y = 30.0;
    });
}

/// "RRGGBB" / "#RRGGBB" / "AARRGGBB" (the Flutter app stores colours as hex strings).
pub fn parse_hex_color(s: &str) -> Option<Color32> {
    let h = s.trim().trim_start_matches('#');
    let v = u32::from_str_radix(h, 16).ok()?;
    match h.len() {
        6 => Some(Color32::from_rgb((v >> 16) as u8, (v >> 8) as u8, v as u8)),
        8 => Some(Color32::from_rgb((v >> 16) as u8, (v >> 8) as u8, v as u8)), // alpha forced opaque, like colorFromHex
        _ => None,
    }
}

pub fn to_hex(c: Color32) -> String {
    format!("{:02X}{:02X}{:02X}", c.r(), c.g(), c.b())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn hex_parse_roundtrip() {
        assert_eq!(
            parse_hex_color("#3E6AE6"),
            Some(Color32::from_rgb(0x3E, 0x6A, 0xE6))
        );
        assert_eq!(
            parse_hex_color("FF3E6AE6"),
            Some(Color32::from_rgb(0x3E, 0x6A, 0xE6))
        );
        assert_eq!(parse_hex_color("zz"), None);
        assert_eq!(parse_hex_color("123"), None);
        assert_eq!(to_hex(Color32::from_rgb(1, 2, 255)), "0102FF");
    }
}
