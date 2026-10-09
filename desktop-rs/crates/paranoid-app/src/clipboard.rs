//! Clipboard access with auto-clear of sensitive values.

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

pub trait ClipboardBackend: Send {
    fn get_text(&mut self) -> Option<String>;
    fn set_text(&mut self, text: &str);
}

pub struct SystemClipboard(Option<arboard::Clipboard>);

impl SystemClipboard {
    pub fn new() -> Self {
        Self(arboard::Clipboard::new().ok())
    }
}

impl Default for SystemClipboard {
    fn default() -> Self {
        Self::new()
    }
}

impl ClipboardBackend for SystemClipboard {
    fn get_text(&mut self) -> Option<String> {
        self.0.as_mut()?.get_text().ok()
    }
    fn set_text(&mut self, text: &str) {
        if let Some(c) = self.0.as_mut() {
            let _ = c.set_text(text.to_string());
        }
    }
}

/// Copies values and wipes sensitive ones after a delay — but only if the
/// clipboard still holds what we put there (never clobbers something the user copied since).
#[derive(Clone)]
pub struct ClipboardManager {
    backend: Arc<Mutex<Box<dyn ClipboardBackend>>>,
    generation: Arc<AtomicU64>,
}

impl ClipboardManager {
    pub fn new(backend: Box<dyn ClipboardBackend>) -> Self {
        Self {
            backend: Arc::new(Mutex::new(backend)),
            generation: Arc::new(AtomicU64::new(0)),
        }
    }

    pub fn system() -> Self {
        Self::new(Box::new(SystemClipboard::new()))
    }

    /// `clear_after` = `Some(d)` schedules a wipe (use for secrets).
    pub fn copy(&self, text: &str, clear_after: Option<Duration>) {
        self.backend.lock().unwrap().set_text(text);
        let gen = self.generation.fetch_add(1, Ordering::SeqCst) + 1;
        let Some(d) = clear_after else { return };
        let (backend, generation, copied) = (
            self.backend.clone(),
            self.generation.clone(),
            text.to_string(),
        );
        std::thread::spawn(move || {
            std::thread::sleep(d);
            if generation.load(Ordering::SeqCst) != gen {
                return; // a newer copy superseded this one
            }
            let mut b = backend.lock().unwrap();
            if b.get_text().as_deref() == Some(copied.as_str()) {
                b.set_text("");
            }
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Clone, Default)]
    struct Mem(Arc<Mutex<String>>);
    impl ClipboardBackend for Mem {
        fn get_text(&mut self) -> Option<String> {
            Some(self.0.lock().unwrap().clone())
        }
        fn set_text(&mut self, t: &str) {
            *self.0.lock().unwrap() = t.to_string();
        }
    }

    #[test]
    fn secrets_are_wiped_but_foreign_content_and_newer_copies_survive() {
        let mem = Mem::default();
        let cm = ClipboardManager::new(Box::new(mem.clone()));
        cm.copy("secret", Some(Duration::from_millis(80)));
        assert_eq!(*mem.0.lock().unwrap(), "secret");
        std::thread::sleep(Duration::from_millis(250));
        assert_eq!(*mem.0.lock().unwrap(), "");

        // user copied something else meanwhile → not touched
        cm.copy("secret2", Some(Duration::from_millis(80)));
        *mem.0.lock().unwrap() = "user data".into();
        std::thread::sleep(Duration::from_millis(250));
        assert_eq!(*mem.0.lock().unwrap(), "user data");

        // newer copy supersedes the older timer
        cm.copy("a", Some(Duration::from_millis(100)));
        cm.copy("b", Some(Duration::from_millis(400)));
        std::thread::sleep(Duration::from_millis(250));
        assert_eq!(*mem.0.lock().unwrap(), "b");
        std::thread::sleep(Duration::from_millis(400));
        assert_eq!(*mem.0.lock().unwrap(), "");

        // plain (non sensitive) copy is never wiped
        cm.copy("public", None);
        std::thread::sleep(Duration::from_millis(100));
        assert_eq!(*mem.0.lock().unwrap(), "public");
    }
}
