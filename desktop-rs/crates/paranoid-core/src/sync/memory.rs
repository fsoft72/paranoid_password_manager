use super::{SyncBackend, SyncPayload};
use crate::model::SyncManifest;
use crate::Result;
use std::sync::{Arc, Mutex};

/// In-memory remote shared between clones; used by tests and as a reference backend.
#[derive(Clone, Default)]
pub struct MemoryBackend {
    pub remote: Arc<Mutex<Option<SyncPayload>>>,
    pub fail: Arc<Mutex<bool>>,
}

impl MemoryBackend {
    pub fn new() -> Self {
        Self::default()
    }
    fn check(&self) -> Result<()> {
        if *self.fail.lock().unwrap() {
            return Err(crate::Error::Network("network down".into()));
        }
        Ok(())
    }
}

impl SyncBackend for MemoryBackend {
    fn name(&self) -> &str {
        "Memory"
    }
    fn is_authenticated(&self) -> bool {
        true
    }
    fn fetch_remote_manifest(&mut self) -> Result<Option<SyncManifest>> {
        self.check()?;
        Ok(self
            .remote
            .lock()
            .unwrap()
            .as_ref()
            .map(|p| p.manifest.clone()))
    }
    fn fetch_remote_data(&mut self) -> Result<Option<SyncPayload>> {
        self.check()?;
        Ok(self.remote.lock().unwrap().clone())
    }
    fn upload_data(&mut self, payload: &SyncPayload) -> Result<()> {
        self.check()?;
        *self.remote.lock().unwrap() = Some(payload.clone());
        Ok(())
    }
    fn test_connection(&mut self) -> Result<bool> {
        self.check().map(|_| true)
    }
    fn disconnect(&mut self) -> Result<()> {
        Ok(())
    }
}
