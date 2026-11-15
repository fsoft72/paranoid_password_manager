//! Create-vault and unlock screens. PBKDF2 runs on a worker thread.

use super::widgets::*;
use crate::theme;
use eframe::egui::{self, Align2, RichText, Ui};
use paranoid_core::security::*;
use paranoid_core::store::Vault;
use paranoid_core::Error;
use std::path::PathBuf;
use std::sync::mpsc::{channel, Receiver, TryRecvError};
use std::sync::Arc;
use std::time::Instant;
use zeroize::{Zeroize, Zeroizing};

/// Footer line of the login screen.
const COPYRIGHT: &str = "(C) Copyright OS3 srl - Fabio Rotondo. This software is Open Source";

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Create,
    Unlock,
}

#[derive(Default)]
pub struct AuthState {
    pub pw: String,
    pub pw2: String,
    pub show: bool,
    pub error: Option<String>,
    focused_once: bool,
    job: Option<Receiver<paranoid_core::Result<Vault>>>,
}

impl AuthState {
    pub fn busy(&self) -> bool {
        self.job.is_some()
    }
    pub fn reset(&mut self) {
        self.pw.zeroize();
        self.pw2.zeroize();
        self.error = None;
        self.job = None;
        self.focused_once = false;
    }
}

pub struct AuthEnv<'a> {
    pub vault_dir: PathBuf,
    pub device_id: String,
    pub throttle: &'a mut LoginThrottle,
    pub started: Instant,
    pub repaint: Arc<dyn Fn() + Send + Sync>,
}

fn now_ms(started: Instant) -> u64 {
    started.elapsed().as_millis() as u64
}

/// Draws the screen; returns the unlocked/created vault when ready.
pub fn auth_screen(
    ctx: &egui::Context,
    mode: Mode,
    st: &mut AuthState,
    env: &mut AuthEnv,
) -> Option<Vault> {
    let mut result = None;

    // poll the worker
    if let Some(rx) = &st.job {
        match rx.try_recv() {
            Ok(Ok(v)) => {
                env.throttle.record_success();
                st.reset();
                result = Some(v);
            }
            Ok(Err(e)) => {
                st.job = None;
                match e {
                    Error::AuthFailed => {
                        env.throttle.record_failure(now_ms(env.started));
                        st.error = Some("Wrong master password".into());
                    }
                    other => st.error = Some(other.to_string()),
                }
                st.pw.zeroize();
                // the field was disabled while busy and lost focus: give it back
                st.focused_once = false;
            }
            Err(TryRecvError::Empty) => {
                ctx.request_repaint_after(std::time::Duration::from_millis(60))
            }
            Err(TryRecvError::Disconnected) => {
                st.job = None;
                st.error = Some("Key derivation failed unexpectedly".into());
                st.focused_once = false;
            }
        }
    }
    if result.is_some() {
        return result;
    }

    egui::CentralPanel::default()
        .frame(egui::Frame::new().fill(theme::DEEP_DARK))
        .show(ctx, |ui| {
            let rect = ui.max_rect();
            super::backdrop::paint(ctx, ui.painter(), rect);
            ui.painter().text(
                rect.center_bottom() - egui::vec2(0.0, 14.0),
                Align2::CENTER_BOTTOM,
                COPYRIGHT,
                egui::FontId::proportional(12.0),
                egui::Color32::WHITE,
            );
            let w = 420.0_f32.min(rect.width() - 32.0);
            let area = egui::Rect::from_center_size(rect.center(), egui::vec2(w, 0.0));
            egui::Area::new(egui::Id::new("auth"))
                .anchor(Align2::CENTER_CENTER, [0.0, -20.0])
                .show(ctx, |ui| {
                    ui.set_width(area.width());
                    egui::Frame::new()
                        .fill(theme::FIELD_ROW_BG)
                        .stroke(egui::Stroke::new(1.0_f32, theme::FIELD_ROW_BORDER))
                        .corner_radius(egui::CornerRadius::same(theme::RADIUS_WINDOW))
                        .shadow(egui::Shadow {
                            offset: [0, 18],
                            blur: 48,
                            spread: 0,
                            color: egui::Color32::from_black_alpha(170),
                        })
                        .inner_margin(egui::Margin::same(32))
                        .show(ui, |ui| form(ui, mode, st, env));
                });
        });
    result
}

fn form(ui: &mut Ui, mode: Mode, st: &mut AuthState, env: &mut AuthEnv) {
    ui.vertical_centered(|ui| {
        let (rect, _) = ui.allocate_exact_size(egui::vec2(56.0, 56.0), egui::Sense::hover());
        ui.painter().rect_filled(
            rect,
            egui::CornerRadius::same(theme::RADIUS_CARD),
            theme::PRIMARY,
        );
        crate::glyphs::paint(
            ui.painter(),
            rect,
            crate::glyphs::Ico::Lock,
            theme::ON_ACCENT,
        );
        ui.add_space(6.0);
        ui.label(semibold("Paranoid Password Manager", 24.0));
        ui.label(
            RichText::new(if mode == Mode::Create {
                "Create your vault"
            } else {
                "Unlock your vault"
            })
            .color(theme::MUTED),
        );
    });
    ui.add_space(14.0);

    let busy = st.busy();
    let now = now_ms(env.started);
    let locked_ms = env.throttle.remaining_ms(now);
    let mut submit = false;

    ui.add_enabled_ui(!busy, |ui| {
        field_label(ui, "Master password");
        let r1 = ui.add(crate::ui::widgets::input(&mut st.pw).password(!st.show).desired_width(f32::INFINITY).hint_text("Master password"));
        if !st.focused_once {
            r1.request_focus();
            st.focused_once = true;
        }
        let enter1 = r1.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
        if mode == Mode::Create {
            ui.add_space(4.0);
            let r2 = ui.add(crate::ui::widgets::input(&mut st.pw2).password(!st.show).hint_text("Repeat password").desired_width(f32::INFINITY));
            if enter1 {
                r2.request_focus();
            }
            if r2.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter)) {
                submit = true;
            }
        } else if enter1 {
            submit = true;
        }
        ui.checkbox(&mut st.show, "Show password");
        if mode == Mode::Create {
            let score = password_strength(&st.pw);
            strength_meter(ui, score);
            muted(ui, &format!("At least {MIN_PASSWORD_LENGTH} characters with upper and lower case letters, a digit and a symbol."));
            ui.colored_label(theme::TERTIARY, "There is no way to recover a forgotten master password.");
            if cfg!(debug_assertions) {
                muted(ui, "debug build: weak passwords allowed");
            }
        }
    });

    if let Some(e) = &st.error {
        ui.add_space(4.0);
        ui.colored_label(theme::ERROR, e);
    }
    if locked_ms > 0 {
        ui.colored_label(
            theme::TERTIARY,
            format!(
                "Too many attempts. Try again in {}s",
                locked_ms.div_ceil(1000)
            ),
        );
        ui.ctx()
            .request_repaint_after(std::time::Duration::from_millis(250));
    }

    ui.add_space(10.0);
    if busy {
        ui.horizontal(|ui| {
            ui.spinner();
            ui.label("Deriving the encryption key…");
        });
        return;
    }
    let label = if mode == Mode::Create {
        "Create vault"
    } else {
        "Unlock"
    };
    let ready = !st.pw.is_empty() && locked_ms == 0;
    // add_sized centres the label inside the full-width button.
    let size = egui::vec2(ui.available_width(), 40.0);
    let clicked = ui
        .add_enabled_ui(ready, |ui| {
            ui.add_sized(
                size,
                egui::Button::new(
                    RichText::new(label)
                        .family(theme::semibold())
                        .color(theme::ON_ACCENT),
                )
                .fill(theme::PRIMARY)
                .stroke(egui::Stroke::NONE),
            )
        })
        .inner
        .clicked();
    if (clicked || submit) && ready {
        start(mode, st, env);
    }
}

fn start(mode: Mode, st: &mut AuthState, env: &mut AuthEnv) {
    st.error = None;
    if mode == Mode::Create {
        if st.pw != st.pw2 {
            st.error = Some("The two passwords do not match".into());
            return;
        }
        if !cfg!(debug_assertions) && !is_acceptable_master_password(&st.pw) {
            st.error = Some(format!("Password must be at least {MIN_PASSWORD_LENGTH} characters and contain uppercase, lowercase, a digit and a symbol."));
            return;
        }
    }
    let pw = Zeroizing::new(st.pw.clone());
    let (dir, dev, repaint) = (
        env.vault_dir.clone(),
        env.device_id.clone(),
        env.repaint.clone(),
    );
    let (tx, rx) = channel();
    std::thread::spawn(move || {
        let r = match mode {
            Mode::Create => Vault::create(&dir, &pw, &dev),
            Mode::Unlock => Vault::unlock(&dir, &pw, &dev),
        };
        let _ = tx.send(r);
        repaint();
    });
    st.job = Some(rx);
    st.pw.zeroize();
    st.pw2.zeroize();
}

/// Five-segment strength meter with the verdict as text.
fn strength_meter(ui: &mut Ui, score: u8) {
    let color = match score {
        0..=1 => theme::ERROR,
        2 => theme::TERTIARY,
        3 => theme::SECONDARY,
        _ => theme::OK,
    };
    ui.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = 3.0;
        for i in 0..5u8 {
            let (r, _) = ui.allocate_exact_size(egui::vec2(34.0, 4.0), egui::Sense::hover());
            let on = i < score;
            ui.painter().rect_filled(
                r,
                egui::CornerRadius::same(1),
                if on { color } else { theme::FIELD_ROW_BORDER },
            );
        }
        ui.add_space(6.0);
        ui.label(RichText::new(strength_label(score)).color(color).size(12.0));
    });
}
