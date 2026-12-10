//! egui screens. Every view is a function `(ui, env, state) -> Option<Nav>`.

pub mod about;
pub mod auth;
pub mod backdrop;
pub mod backup;
pub mod entry;
pub mod generator;
pub mod import;
pub mod manage;
pub mod otp;
pub mod password;
pub mod settings;
pub mod widgets;

use crate::clipboard::ClipboardManager;
use crate::paths::AppPaths;
use crate::session::Session;
use paranoid_core::settings::Settings;
use std::sync::Arc;
use std::time::{Duration, Instant};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum ToastKind {
    Info,
    Ok,
    Error,
}

pub struct Toast {
    pub text: String,
    pub kind: ToastKind,
    pub until: Instant,
}

#[derive(Default)]
pub struct Toasts(pub Vec<Toast>);

impl Toasts {
    pub fn push(&mut self, kind: ToastKind, text: impl Into<String>) {
        let secs = if kind == ToastKind::Error { 6 } else { 3 };
        self.0.push(Toast {
            text: text.into(),
            kind,
            until: Instant::now() + Duration::from_secs(secs),
        });
    }
    pub fn ok(&mut self, text: impl Into<String>) {
        self.push(ToastKind::Ok, text)
    }
    pub fn info(&mut self, text: impl Into<String>) {
        self.push(ToastKind::Info, text)
    }
    pub fn err(&mut self, text: impl Into<String>) {
        self.push(ToastKind::Error, text)
    }
}

/// Everything a view may touch while the vault is unlocked.
pub struct Env<'a> {
    pub session: &'a mut Session,
    pub settings: &'a mut Settings,
    pub paths: &'a AppPaths,
    pub clipboard: &'a ClipboardManager,
    pub toasts: &'a mut Toasts,
    pub repaint: &'a Arc<dyn Fn() + Send + Sync>,
    /// Currently selected workspace id ("" = All).
    pub workspace: &'a mut String,
    pub confirm: &'a mut Option<crate::view::Confirm>,
}

impl Env<'_> {
    pub fn copy(&self, text: &str, sensitive: bool) {
        let d = (sensitive && self.settings.clipboard_clear_secs > 0)
            .then(|| Duration::from_secs(self.settings.clipboard_clear_secs as u64));
        self.clipboard.copy(text, d);
    }

    pub fn save_settings(&mut self) {
        if let Err(e) = self.settings.save(&self.paths.settings_path) {
            self.toasts.err(format!("Cannot save settings: {e}"));
        }
    }
}

/// Navigation requests returned by views.
pub enum Nav {
    To(crate::view::View),
    /// Show in the list only the entries with this tag.
    FilterTag(String),
    Lock,
    /// Quit the application (bypasses hide-to-tray).
    Quit,
}
