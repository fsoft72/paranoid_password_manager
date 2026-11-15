//! Animated backdrop of the login screen: a diagonal dark-grey to dark-blue
//! gradient with slowly drifting dust particles of different sizes.

use crate::theme;
use eframe::egui::{self, epaint::Vertex, Color32, Mesh, Painter, Rect, Shape};

/// Number of dust particles.
const PARTICLE_COUNT: u32 = 90;
/// Gradient start (top-left): dark grey.
const GRADIENT_FROM: Color32 = Color32::from_rgb(0x14, 0x15, 0x1A);
/// Gradient end (bottom-right): dark blue.
const GRADIENT_TO: Color32 = Color32::from_rgb(0x0B, 0x16, 0x32);
/// Repaint period while the backdrop is visible (about 30 fps).
const FRAME_MS: u64 = 33;

/// Cheap deterministic hash of `n` to a value in `[0, 1)`.
fn unit(n: u32) -> f32 {
    let mut x = n.wrapping_mul(0x9E37_79B1) ^ 0x85EB_CA6B;
    x ^= x >> 15;
    x = x.wrapping_mul(0x2C1B_3C6D);
    x ^= x >> 12;
    x = x.wrapping_mul(0x297A_2D39);
    x ^= x >> 15;
    (x & 0xFFFF) as f32 / 65536.0
}

/// Fills `rect` with a diagonal gradient (top-left to bottom-right).
fn gradient(painter: &Painter, rect: Rect) {
    let mut mesh = Mesh::default();
    let v = |pos, color| Vertex {
        pos,
        uv: egui::epaint::WHITE_UV,
        color,
    };
    let mid = GRADIENT_FROM.lerp_to_gamma(GRADIENT_TO, 0.5);
    mesh.vertices.push(v(rect.left_top(), GRADIENT_FROM));
    mesh.vertices.push(v(rect.right_top(), mid));
    mesh.vertices.push(v(rect.right_bottom(), GRADIENT_TO));
    mesh.vertices.push(v(rect.left_bottom(), mid));
    mesh.indices.extend_from_slice(&[0, 1, 2, 0, 2, 3]);
    painter.add(Shape::mesh(mesh));
}

/// Paints the gradient and the particles over `rect`, and schedules the next frame.
pub fn paint(ctx: &egui::Context, painter: &Painter, rect: Rect) {
    gradient(painter, rect);
    let t = ctx.input(|i| i.time) as f32;
    let (w, h) = (rect.width(), rect.height());
    for i in 0..PARTICLE_COUNT {
        let size = 0.7 + unit(i * 7 + 1).powi(3) * 2.6;
        // Bigger particles are closer: they drift faster.
        let speed = 0.4 + size * 0.5;
        let x0 = unit(i * 7 + 2) * w;
        let y0 = unit(i * 7 + 3) * h;
        let angle = unit(i * 7 + 4) * std::f32::consts::TAU;
        let sway = (t * 0.3 + unit(i * 7 + 5) * 6.0).sin() * 14.0;
        let x = (x0 + sway + t * speed * 2.0 + angle.cos() * t * 0.5).rem_euclid(w);
        let y = (y0 - t * speed * 3.0 + angle.sin() * t * 0.5).rem_euclid(h);
        let twinkle = 0.5 + 0.5 * (t * (0.5 + unit(i * 7 + 6)) + i as f32).sin();
        let alpha = (0.10 + 0.35 * twinkle) * (0.5 + size / 6.0);
        let color = if i % 5 == 0 {
            theme::SECONDARY
        } else {
            Color32::from_rgb(0xC8, 0xD2, 0xE8)
        };
        painter.circle_filled(
            rect.min + egui::vec2(x, y),
            size,
            color.gamma_multiply(alpha.min(0.7)),
        );
    }
    ctx.request_repaint_after(std::time::Duration::from_millis(FRAME_MS));
}
