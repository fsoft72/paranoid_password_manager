//! Change-master-password view.

use super::widgets::*;
use super::{Env, Nav};
use crate::theme;
use crate::view::View;
use eframe::egui::{self, Ui};
use paranoid_core::security::*;
use paranoid_core::Error;
use zeroize::Zeroize;

#[derive(Default)]
pub struct PasswordForm {
    pub old: String,
    pub new: String,
    pub new2: String,
    pub show: bool,
    pub error: Option<String>,
}

impl Drop for PasswordForm {
    fn drop(&mut self) {
        self.old.zeroize();
        self.new.zeroize();
        self.new2.zeroize();
    }
}

/// Checks the new password; `Err` carries the message to show.
fn validate_new(new: &str, new2: &str) -> Result<(), String> {
    if new != new2 {
        return Err("The two passwords do not match".into());
    }
    if !cfg!(debug_assertions) && !is_acceptable_master_password(new) {
        return Err(format!("Password must be at least {MIN_PASSWORD_LENGTH} characters and contain uppercase, lowercase, a digit and a symbol."));
    }
    Ok(())
}

pub fn change_password(ui: &mut Ui, env: &mut Env, f: &mut PasswordForm) -> Option<Nav> {
    let mut nav = None;
    ui.horizontal(|ui| {
        heading(ui, "Change master password");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button("Close").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
        });
    });
    card(ui, |ui| {
        secret_input(ui, &mut f.old, &mut f.show, "Current master password");
        ui.add_space(4.0);
        ui.add(
            crate::ui::widgets::input(&mut f.new)
                .password(!f.show)
                .hint_text("New master password")
                .desired_width(f32::INFINITY),
        );
        ui.add(
            crate::ui::widgets::input(&mut f.new2)
                .password(!f.show)
                .hint_text("Repeat new password")
                .desired_width(f32::INFINITY),
        );
        let score = password_strength(&f.new);
        ui.add(
            egui::ProgressBar::new(score as f32 / 5.0)
                .fill(match score {
                    0..=1 => theme::ERROR,
                    2 => egui::Color32::from_rgb(0xFF, 0x98, 0x00),
                    3 => theme::TERTIARY,
                    _ => theme::OK,
                })
                .text(strength_label(score)),
        );
        muted(ui, &format!("At least {MIN_PASSWORD_LENGTH} characters with upper and lower case letters, a digit and a symbol."));
        ui.colored_label(
            theme::TERTIARY,
            "There is no way to recover a forgotten master password.",
        );
        if let Some(e) = &f.error {
            ui.colored_label(theme::ERROR, e);
        }
        ui.add_space(6.0);
        let ready = !f.old.is_empty() && !f.new.is_empty();
        if ui
            .add_enabled(ready, egui::Button::new("Change password"))
            .clicked()
        {
            nav = submit(env, f);
        }
    });
    nav
}

fn submit(env: &mut Env, f: &mut PasswordForm) -> Option<Nav> {
    f.error = None;
    if let Err(e) = validate_new(&f.new, &f.new2) {
        f.error = Some(e);
        return None;
    }
    match env.session.change_master_password(&f.old, &f.new) {
        Ok(()) => {
            env.toasts.ok("Master password changed");
            Some(Nav::To(View::Welcome))
        }
        Err(Error::AuthFailed) => {
            f.error = Some("Wrong current password".into());
            None
        }
        Err(e) => {
            f.error = Some(format!("Cannot change password: {e}"));
            None
        }
    }
}
