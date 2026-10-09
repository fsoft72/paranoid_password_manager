//! Native file dialogs on a worker thread; the UI polls the result slot.

use std::path::PathBuf;
use std::sync::{Arc, Mutex};

#[derive(Clone, Default)]
pub struct PathSlot(Arc<Mutex<Option<PathBuf>>>);

impl PathSlot {
    pub fn pick_open(&self, repaint: Arc<dyn Fn() + Send + Sync>) {
        let slot = self.0.clone();
        std::thread::spawn(move || {
            if let Some(p) = rfd::FileDialog::new().pick_file() {
                *slot.lock().unwrap() = Some(p);
            }
            repaint();
        });
    }

    pub fn pick_save(&self, file_name: &str, repaint: Arc<dyn Fn() + Send + Sync>) {
        let slot = self.0.clone();
        let name = file_name.to_string();
        std::thread::spawn(move || {
            if let Some(p) = rfd::FileDialog::new().set_file_name(&name).save_file() {
                *slot.lock().unwrap() = Some(p);
            }
            repaint();
        });
    }

    /// Takes the chosen path, if the user picked one since the last call.
    pub fn take(&self) -> Option<PathBuf> {
        self.0.lock().unwrap().take()
    }
}
