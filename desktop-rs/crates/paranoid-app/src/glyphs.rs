//! Vector line icons drawn with the egui painter (no emoji, no font
//! dependency): crisp at any scale and recoloured by state.

use eframe::egui::{
    self, pos2, vec2, Color32, CornerRadius, Painter, Pos2, Rect, Stroke, StrokeKind,
};

/// Icons available to the UI.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Ico {
    Eye,
    EyeOff,
    Copy,
    External,
    Close,
    Save,
    Key,
    Token,
    Lock,
    Menu,
    Search,
    Sliders,
    Grip,
}

impl Ico {
    /// Maps the legacy emoji strings used at call sites to a vector icon.
    pub fn from_legacy(s: &str) -> Option<Ico> {
        Some(match s {
            "👁" => Ico::Eye,
            "🙈" => Ico::EyeOff,
            "🗐" => Ico::Copy,
            "↗" => Ico::External,
            "✖" | "\u{d7}" => Ico::Close,
            "💾" => Ico::Save,
            "☰" => Ico::Menu,
            _ => return None,
        })
    }
}

/// Draws `ico` centred in `rect` (the icon box is 60% of the smaller side).
pub fn paint(p: &Painter, rect: Rect, ico: Ico, color: Color32) {
    let s = rect.width().min(rect.height()) * 0.6;
    let c = rect.center();
    let st = Stroke::new(1.6_f32, color);
    let u = s / 16.0; // 16-unit design grid
    let pt = |x: f32, y: f32| pos2(c.x + (x - 8.0) * u, c.y + (y - 8.0) * u);
    let line = |a: Pos2, b: Pos2| {
        p.line_segment([a, b], st);
    };
    let poly = |pts: Vec<Pos2>| {
        p.add(egui::Shape::line(pts, st));
    };
    let square = |x0: f32, y0: f32, x1: f32, y1: f32, r: u8| {
        p.rect_stroke(
            Rect::from_two_pos(pt(x0, y0), pt(x1, y1)),
            CornerRadius::same(r),
            st,
            StrokeKind::Middle,
        );
    };
    match ico {
        Ico::Eye | Ico::EyeOff => {
            // upper and lower lid as quadratic curves
            let curve = |sign: f32| {
                (0..=12)
                    .map(|i| {
                        let t = i as f32 / 12.0;
                        let x = 1.0 + 14.0 * t;
                        let y = 8.0 + sign * 5.5 * (1.0 - (2.0 * t - 1.0).powi(2));
                        pt(x, y)
                    })
                    .collect::<Vec<_>>()
            };
            poly(curve(-1.0));
            poly(curve(1.0));
            p.circle_stroke(pt(8.0, 8.0), 2.2 * u, st);
            if ico == Ico::EyeOff {
                p.line_segment([pt(2.5, 13.5), pt(13.5, 2.5)], Stroke::new(1.8_f32, color));
            }
        }
        Ico::Copy => {
            square(5.0, 5.0, 14.0, 14.0, 1);
            poly(vec![pt(3.0, 10.5), pt(3.0, 2.0), pt(10.5, 2.0)]);
        }
        Ico::External => {
            poly(vec![
                pt(7.0, 3.0),
                pt(3.0, 3.0),
                pt(3.0, 13.0),
                pt(13.0, 13.0),
                pt(13.0, 9.0),
            ]);
            line(pt(8.0, 8.0), pt(14.0, 2.0));
            poly(vec![pt(9.5, 2.0), pt(14.0, 2.0), pt(14.0, 6.5)]);
        }
        Ico::Close => {
            line(pt(3.5, 3.5), pt(12.5, 12.5));
            line(pt(12.5, 3.5), pt(3.5, 12.5));
        }
        Ico::Save => {
            line(pt(8.0, 2.0), pt(8.0, 10.5));
            poly(vec![pt(4.5, 7.5), pt(8.0, 11.0), pt(11.5, 7.5)]);
            poly(vec![
                pt(2.5, 11.0),
                pt(2.5, 14.0),
                pt(13.5, 14.0),
                pt(13.5, 11.0),
            ]);
        }
        Ico::Key => {
            p.circle_stroke(pt(5.0, 8.0), 3.4 * u, st);
            line(pt(8.4, 8.0), pt(14.5, 8.0));
            line(pt(12.0, 8.0), pt(12.0, 11.0));
            line(pt(14.5, 8.0), pt(14.5, 10.5));
        }
        Ico::Token => {
            // stopwatch-like dial: shield-free, reads as "time based code"
            p.circle_stroke(pt(8.0, 9.0), 5.6 * u, st);
            line(pt(8.0, 9.0), pt(8.0, 5.8));
            line(pt(8.0, 9.0), pt(10.4, 10.4));
            line(pt(6.2, 1.8), pt(9.8, 1.8));
        }
        Ico::Lock => {
            square(3.0, 7.0, 13.0, 14.0, 1);
            poly(
                (0..=10)
                    .map(|i| {
                        let a = std::f32::consts::PI * (1.0 + i as f32 / 10.0);
                        pt(8.0 + 3.0 * a.cos(), 7.0 + 3.6 * a.sin())
                    })
                    .collect(),
            );
            p.circle_filled(pt(8.0, 10.5), 1.1 * u, color);
        }
        Ico::Menu => {
            for y in [4.0, 8.0, 12.0] {
                line(pt(2.5, y), pt(13.5, y));
            }
        }
        Ico::Search => {
            p.circle_stroke(pt(7.0, 7.0), 4.3 * u, st);
            line(pt(10.2, 10.2), pt(14.0, 14.0));
        }
        Ico::Grip => {
            for x in [5.5, 10.5] {
                for y in [3.5, 8.0, 12.5] {
                    p.circle_filled(pt(x, y), 1.2 * u, color);
                }
            }
        }
        Ico::Sliders => {
            for (y, k) in [(4.0, 10.0), (8.0, 5.0), (12.0, 11.0)] {
                line(pt(2.0, y), pt(14.0, y));
                p.rect_filled(
                    Rect::from_center_size(pt(k, y), vec2(3.2 * u, 3.2 * u)),
                    CornerRadius::same(1),
                    color,
                );
            }
        }
    }
}
