//! Settings: security, sync and misc tabs.

use super::entry::format_timestamp;
use super::widgets::*;
use super::Toasts;
use super::{Env, Nav};
use crate::session::{build_drive_backend, google_client, sync_error_text, Session};
use crate::theme;
use crate::view::View;
use eframe::egui::{self, RichText, Ui};
use paranoid_core::settings::*;
use paranoid_core::sync::SyncStatus;
use paranoid_gdrive::{DiagnosticReport, StepStatus};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Tab {
    Security,
    Sync,
    Misc,
}

type TestResult = Arc<Mutex<Option<DiagnosticReport>>>;

type SignInResult = Arc<Mutex<Option<Result<(), String>>>>;

pub struct SignIn {
    cancel: Arc<AtomicBool>,
    result: SignInResult,
}

pub struct SettingsForm {
    pub tab: Tab,
    pub client_id: String,
    pub client_secret: String,
    pub show_client_secret: bool,
    pub sync_pw: String,
    pub show_sync_pw: bool,
    pub has_sync_pw: bool,
    pub signed_in: bool,
    pub signin: Option<SignIn>,
    /// Pending background connection test.
    pub testing: Option<TestResult>,
    /// Last finished connection test.
    pub report: Option<DiagnosticReport>,
}

impl SettingsForm {
    pub fn load(env: &Env) -> Self {
        let s = &env.session.secrets;
        let get = |k: &str| s.get(k).ok().flatten().unwrap_or_default();
        let signed_in = s.get(SECRET_GOOGLE_CREDENTIALS).ok().flatten().is_some();
        Self {
            tab: Tab::Security,
            client_id: get(SECRET_GOOGLE_CLIENT_ID),
            client_secret: get(SECRET_GOOGLE_CLIENT_SECRET),
            show_client_secret: false,
            sync_pw: String::new(),
            show_sync_pw: false,
            has_sync_pw: !get(SECRET_SYNC_PASSWORD).is_empty(),
            signed_in,
            signin: None,
            testing: None,
            report: None,
        }
    }
}

const TIMEOUTS: [(u32, &str); 15] = [
    (0, "Never"),
    (1, "1 minute"),
    (2, "2 minutes"),
    (5, "5 minutes"),
    (10, "10 minutes"),
    (15, "15 minutes"),
    (30, "30 minutes"),
    (60, "1 hour"),
    (120, "2 hours"),
    (180, "3 hours"),
    (240, "4 hours"),
    (300, "5 hours"),
    (360, "6 hours"),
    (420, "7 hours"),
    (480, "8 hours"),
];
const CLIPBOARD: [(u32, &str); 5] = [
    (0, "Never"),
    (10, "10 seconds"),
    (30, "30 seconds"),
    (60, "1 minute"),
    (120, "2 minutes"),
];

pub fn settings(ui: &mut Ui, env: &mut Env, f: &mut SettingsForm) -> Option<Nav> {
    let mut nav = None;
    poll_sign_in(env, f);
    poll_test(f);
    ui.horizontal(|ui| {
        heading(ui, "Settings");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button("Close").clicked() {
                nav = Some(Nav::To(View::Welcome));
            }
        });
    });
    ui.horizontal(|ui| {
        ui.selectable_value(&mut f.tab, Tab::Security, "Security");
        ui.selectable_value(&mut f.tab, Tab::Sync, "Sync");
        ui.selectable_value(&mut f.tab, Tab::Misc, "Misc");
    });
    ui.separator();
    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| match f.tab {
            Tab::Security => security_tab(ui, env),
            Tab::Sync => sync_tab(ui, env, f),
            Tab::Misc => misc_tab(ui, env),
        });
    nav
}

fn combo(ui: &mut Ui, id: &str, value: &mut u32, options: &[(u32, &str)]) -> bool {
    let label = options
        .iter()
        .find(|o| o.0 == *value)
        .map(|o| o.1.to_string())
        .unwrap_or_else(|| format!("{value}"));
    let mut changed = false;
    egui::ComboBox::from_id_salt(id)
        .selected_text(label)
        .show_ui(ui, |ui| {
            for (v, l) in options {
                changed |= ui.selectable_value(value, *v, *l).changed();
            }
        });
    changed
}

fn security_tab(ui: &mut Ui, env: &mut Env) {
    card(ui, |ui| {
        field_label(ui, "Auto-lock after inactivity");
        let mut v = env.settings.inactivity_timeout_min;
        if combo(ui, "lock", &mut v, &TIMEOUTS) {
            env.settings.inactivity_timeout_min = v;
            env.save_settings();
        }
        ui.add_space(6.0);
        field_label(ui, "Clear copied secrets from the clipboard after");
        let mut c = env.settings.clipboard_clear_secs;
        if combo(ui, "clip", &mut c, &CLIPBOARD) {
            env.settings.clipboard_clear_secs = c;
            env.save_settings();
        }
    });
    card(ui, |ui| {
        field_label(ui, "Plaintext copy");
        let mut on = env.settings.save_json;
        if ui
            .checkbox(
                &mut on,
                "Also keep an UNENCRYPTED vault.json next to the vault",
            )
            .changed()
        {
            env.settings.save_json = on;
            env.session.vault().save_plain_json = on;
            env.session.mark_dirty();
            env.save_settings();
        }
        ui.colored_label(theme::ERROR, "Anyone with access to your files can read your passwords. Leave this off unless you really need it.");
    });
}

fn sync_tab(ui: &mut Ui, env: &mut Env, f: &mut SettingsForm) {
    let state = env.session.sync_state();
    card(ui, |ui| {
        field_label(ui, "Google Drive");
        match &f.signin {
            Some(si) => {
                ui.horizontal(|ui| {
                    ui.spinner();
                    ui.label("Waiting for you to finish signing in in the browser…");
                    if ui.button("Cancel").clicked() {
                        si.cancel.store(true, Ordering::Relaxed);
                    }
                });
            }
            None if f.signed_in => {
                ui.horizontal(|ui| {
                    ui.colored_label(theme::OK, "• Signed in");
                    if ui.button("Sign out").clicked() {
                        env.session.stop_sync();
                        let _ = env.session.secrets.delete(SECRET_GOOGLE_CREDENTIALS);
                        env.settings.sync_enabled = false;
                        env.save_settings();
                        f.signed_in = false;
                    }
                });
            }
            None => {
                let (id, secret) = google_client(env.session.secrets.as_ref());
                if id.is_empty() || secret.is_empty() {
                    ui.colored_label(
                        theme::TERTIARY,
                        "Enter your Google OAuth client ID and secret below, then sign in.",
                    );
                }
                if !f.has_sync_pw {
                    ui.colored_label(
                        theme::TERTIARY,
                        "Set a sync password (below) before signing in.",
                    );
                }
                ui.add_enabled_ui(f.has_sync_pw, |ui| {
                    if primary_button(ui, "Sign in with Google").clicked() {
                        start_sign_in(env, f);
                    }
                });
            }
        }
        ui.add_space(6.0);
        field_label(ui, "Drive folder name");
        let r = text_input(
            ui,
            &mut env.settings.sync_remote_path,
            "ParanoidPasswordManager",
        );
        if r.lost_focus() {
            env.save_settings();
        }
        ui.add_space(6.0);
        ui.horizontal(|ui| {
            let busy = f.testing.is_some();
            if ui
                .add_enabled(!busy, egui::Button::new("Test Sync"))
                .clicked()
            {
                start_test(env, f);
            }
            if busy {
                ui.spinner();
                ui.label("Testing Google Drive connection…");
            }
        });
        ui.add_space(6.0);
        let mut enabled = env.settings.sync_enabled;
        ui.add_enabled_ui(f.signed_in, |ui| {
            if ui.checkbox(&mut enabled, "Enable automatic sync").changed() {
                env.settings.sync_enabled = enabled;
                env.save_settings();
                restart_sync(env);
            }
        });
    });

    if let Some(rep) = &f.report {
        report_card(ui, rep);
    }

    card(ui, |ui| {
        field_label(ui, "Sync password");
        muted(ui, "Required. Encrypts the data stored on Drive; every device must use the same one. Changing it replaces the backup on Drive.");
        ui.horizontal(|ui| {
            secret_input(
                ui,
                &mut f.sync_pw,
                &mut f.show_sync_pw,
                if f.has_sync_pw {
                    "•••• (set — type to replace)"
                } else {
                    "not set"
                },
            );
        });
        ui.horizontal(|ui| {
            if ui
                .add_enabled(
                    !f.sync_pw.is_empty(),
                    egui::Button::new("Set sync password"),
                )
                .clicked()
            {
                match env.session.set_sync_password(&f.sync_pw) {
                    Ok(()) => {
                        f.sync_pw.clear();
                        f.has_sync_pw = true;
                        env.toasts.ok("Sync password saved");
                        restart_sync(env);
                    }
                    Err(e) => env
                        .toasts
                        .err(format!("Cannot store the sync password: {e}")),
                }
            }
        });
    });

    card(ui, |ui| {
        field_label(ui, "Custom Google OAuth client (optional)");
        muted(ui, "Overrides the client built into this app.");
        text_input(ui, &mut f.client_id, "Client ID");
        secret_input(
            ui,
            &mut f.client_secret,
            &mut f.show_client_secret,
            "Client secret",
        );
        if ui.button("Save client").clicked() {
            let a = env
                .session
                .secrets
                .set(SECRET_GOOGLE_CLIENT_ID, f.client_id.trim());
            let b = env
                .session
                .secrets
                .set(SECRET_GOOGLE_CLIENT_SECRET, f.client_secret.trim());
            match a.and(b) {
                Ok(()) => env.toasts.ok("Client saved"),
                Err(e) => env.toasts.err(e.to_string()),
            }
        }
    });

    card(ui, |ui| {
        field_label(ui, "Status");
        match &state {
            Some(s) => {
                let (txt, c) = status_text(s.status);
                ui.horizontal(|ui| {
                    ui.colored_label(c, txt);
                });
                if let Some(e) = &s.last_error {
                    ui.colored_label(theme::ERROR, sync_error_text(e));
                    ui.add(
                        egui::Label::new(RichText::new(e).small())
                            .selectable(true)
                            .wrap(),
                    );
                }
                let last = match s.last_success_ms {
                    Some(ms) => format_timestamp(ms),
                    None => "not yet since the vault was unlocked".into(),
                };
                muted(ui, &format!("Last successful sync: {last}"));
                if ui.button("Sync now").clicked() {
                    sync_now(env.session, env.toasts);
                }
            }
            None => match env.session.sync_problem() {
                Some(p) => {
                    ui.colored_label(theme::ERROR, p);
                }
                None => muted(ui, "Sync is not running."),
            },
        }
    });
}

/// Shows the connection test result, one line per step, with a copy button.
fn report_card(ui: &mut Ui, rep: &DiagnosticReport) {
    card(ui, |ui| {
        field_label(ui, "Connection test");
        for s in &rep.steps {
            let (mark, c) = match s.status {
                StepStatus::Ok => ("✔", theme::OK),
                StepStatus::Warn => ("⚠", theme::TERTIARY),
                StepStatus::Fail => ("✖", theme::ERROR),
                StepStatus::Skipped => ("–", theme::MUTED),
            };
            ui.horizontal_wrapped(|ui| {
                ui.colored_label(c, mark);
                ui.label(RichText::new(&s.name).strong());
                ui.add(egui::Label::new(&s.detail).selectable(true));
            });
            if let Some(h) = &s.hint {
                ui.horizontal_wrapped(|ui| {
                    ui.add_space(18.0);
                    ui.colored_label(theme::TERTIARY, format!("Hint: {h}"));
                });
            }
        }
        ui.add_space(4.0);
        if rep.is_ok() {
            ui.colored_label(theme::OK, "All checks passed");
        } else {
            ui.colored_label(theme::ERROR, "Connection failed");
        }
        if ui.button("Copy report").clicked() {
            ui.ctx().copy_text(rep.to_text());
        }
    });
}

pub fn status_text(s: SyncStatus) -> (&'static str, egui::Color32) {
    match s {
        SyncStatus::Idle => ("• Up to date", theme::MUTED),
        SyncStatus::Checking => ("⟳ Checking…", theme::SECONDARY),
        SyncStatus::Syncing => ("⟳ Syncing…", theme::SECONDARY),
        SyncStatus::Synced => ("✔ Synced", theme::OK),
        SyncStatus::Error => ("⚠ Sync error", theme::ERROR),
        SyncStatus::Offline => ("⚠ Offline", theme::TERTIARY),
        SyncStatus::PendingPush => ("⟳ Changes pending", theme::SECONDARY),
    }
}

/// Runs the Drive diagnostics on a worker thread (several network calls).
fn start_test(env: &mut Env, f: &mut SettingsForm) {
    let result: TestResult = Arc::new(Mutex::new(None));
    let (settings, secrets) = (env.settings.clone(), env.session.secrets.clone());
    let has_pw = f.has_sync_pw;
    let (r2, repaint) = (result.clone(), env.repaint.clone());
    std::thread::spawn(move || {
        let mut backend = build_drive_backend(&settings, secrets);
        let mut rep = backend.diagnose();
        if has_pw {
            rep.push("Sync password", StepStatus::Ok, "set", None);
        } else {
            rep.push(
                "Sync password",
                StepStatus::Fail,
                "not set",
                Some("Set a sync password: sync cannot encrypt data without it.".into()),
            );
        }
        *r2.lock().unwrap() = Some(rep);
        repaint();
    });
    f.report = None;
    f.testing = Some(result);
}

/// Moves a finished connection test from the worker into the form.
fn poll_test(f: &mut SettingsForm) {
    let Some(t) = &f.testing else { return };
    let Some(rep) = t.lock().unwrap().take() else {
        return;
    };
    f.testing = None;
    f.report = Some(rep);
}

fn start_sign_in(env: &mut Env, f: &mut SettingsForm) {
    let cancel = Arc::new(AtomicBool::new(false));
    let result: SignInResult = Arc::new(Mutex::new(None));
    let (settings, secrets) = (env.settings.clone(), env.session.secrets.clone());
    let (c2, r2, repaint) = (cancel.clone(), result.clone(), env.repaint.clone());
    std::thread::spawn(move || {
        let mut backend = build_drive_backend(&settings, secrets);
        let r = backend
            .sign_in(
                &|url| {
                    let _ = open::that(url);
                },
                Duration::from_secs(300),
                &c2,
            )
            .map_err(|e| e.to_string());
        *r2.lock().unwrap() = Some(r);
        repaint();
    });
    f.signin = Some(SignIn { cancel, result });
}

fn poll_sign_in(env: &mut Env, f: &mut SettingsForm) {
    let Some(si) = &f.signin else { return };
    let Some(res) = si.result.lock().unwrap().take() else {
        return;
    };
    f.signin = None;
    match res {
        Ok(()) => {
            f.signed_in = true;
            env.settings.sync_enabled = true;
            env.save_settings();
            env.toasts.ok("Signed in to Google Drive");
            restart_sync(env);
        }
        Err(e) => env.toasts.err(format!("Sign-in failed: {e}")),
    }
}

/// "Sync now" from any menu: always ends with a visible result (the toast for
/// a started sync comes from [`crate::session::SyncWatch`]).
pub fn sync_now(session: &mut Session, toasts: &mut Toasts) {
    if let Some(p) = session.sync_problem() {
        toasts.err(p);
        return;
    }
    if let Err(e) = session.sync_now() {
        toasts.err(format!("Save failed: {e}"));
    }
}

/// Stops and (re)starts the background sync according to the current settings.
pub fn restart_sync(env: &mut Env) {
    env.session.stop_sync();
    let repaint = env.repaint.clone();
    let cb: Arc<dyn Fn() + Send + Sync> = Arc::new(move || repaint());
    if let Err(e) = env.session.start_sync(env.settings, cb) {
        env.toasts.err(format!("Cannot start sync: {e}"));
    }
}

fn misc_tab(ui: &mut Ui, env: &mut Env) {
    card(ui, |ui| {
        field_label(ui, "Vault folder");
        ui.add(
            egui::Label::new(RichText::new(env.paths.vault_dir.display().to_string()).monospace())
                .selectable(true),
        );
        if ui.button("Open folder").clicked() {
            let _ = open::that(&env.paths.vault_dir);
        }
        ui.add_space(6.0);
        field_label(ui, "Settings file");
        ui.add(
            egui::Label::new(
                RichText::new(env.paths.settings_path.display().to_string()).monospace(),
            )
            .selectable(true),
        );
        ui.add_space(6.0);
        field_label(ui, "Version");
        ui.label(env!("CARGO_PKG_VERSION"));
    });
}
