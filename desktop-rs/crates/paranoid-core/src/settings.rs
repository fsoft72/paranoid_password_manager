//! Non-secret preferences (JSON file) and the secret store abstraction.

use crate::crypto::{dec3, enc3, KeyMaterial};
use crate::store::atomic_write;
use crate::Result;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(default)]
pub struct Settings {
    /// Keep a plaintext `vault.json` next to `vault.enc`.
    pub save_json: bool,
    /// Auto-lock after N minutes without input; 0 disables.
    pub inactivity_timeout_min: u32,
    pub sync_enabled: bool,
    pub sync_backend: String,
    pub sync_remote_path: String,
    pub device_id: String,
    /// Selected workspace ('' = All). Local to the device, never synced.
    pub current_workspace_id: String,
    /// Clipboard auto-clear delay in seconds; 0 disables.
    pub clipboard_clear_secs: u32,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            save_json: false,
            inactivity_timeout_min: 0,
            sync_enabled: false,
            sync_backend: "google_drive".into(),
            sync_remote_path: "ParanoidPasswordManager".into(),
            device_id: String::new(),
            current_workspace_id: String::new(),
            clipboard_clear_secs: 30,
        }
    }
}

impl Settings {
    pub fn load(path: &Path) -> Result<Settings> {
        let mut s: Settings = match std::fs::read_to_string(path) {
            Ok(t) => serde_json::from_str(&t)?,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Settings::default(),
            Err(e) => return Err(e.into()),
        };
        if s.device_id.is_empty() {
            s.device_id = crate::model::new_id();
        }
        Ok(s)
    }

    pub fn save(&self, path: &Path) -> Result<()> {
        atomic_write(path, serde_json::to_string_pretty(self)?.as_bytes())
    }
}

pub const SECRET_SYNC_PASSWORD: &str = "syncPassword";
/// "true" while the remote still holds data under a previous sync password:
/// the next sync replaces it with local data, then the flag is deleted.
pub const SECRET_SYNC_REPLACE_REMOTE: &str = "syncReplaceRemote";
pub const SECRET_GOOGLE_CLIENT_ID: &str = "googleClientId";
pub const SECRET_GOOGLE_CLIENT_SECRET: &str = "googleClientSecret";
pub const SECRET_GOOGLE_CREDENTIALS: &str = "google_drive_credentials";

pub trait SecretStore: Send + Sync {
    fn get(&self, key: &str) -> Result<Option<String>>;
    fn set(&self, key: &str, value: &str) -> Result<()>;
    fn delete(&self, key: &str) -> Result<()>;

    /// Re-encrypts stored secrets under `new_key` after a master password
    /// change. Stores that do not depend on the vault key do nothing.
    fn rekey(&self, _new_key: &KeyMaterial) -> Result<()> {
        Ok(())
    }
}

/// In-memory store (tests, or when nothing else is available).
#[derive(Default, Clone)]
pub struct MemorySecrets(Arc<Mutex<BTreeMap<String, String>>>);

impl SecretStore for MemorySecrets {
    fn get(&self, k: &str) -> Result<Option<String>> {
        Ok(self.0.lock().unwrap().get(k).cloned())
    }
    fn set(&self, k: &str, v: &str) -> Result<()> {
        self.0.lock().unwrap().insert(k.into(), v.into());
        Ok(())
    }
    fn delete(&self, k: &str) -> Result<()> {
        self.0.lock().unwrap().remove(k);
        Ok(())
    }
}

/// Fallback when no OS keyring exists: `secrets.enc`, triple AES-GCM under the
/// vault key (so it is readable only while the vault is unlocked).
pub struct FileSecrets {
    path: PathBuf,
    key: Mutex<KeyMaterial>,
}

impl FileSecrets {
    pub fn new(vault_dir: &Path, key: KeyMaterial) -> Self {
        Self {
            path: vault_dir.join("secrets.enc"),
            key: Mutex::new(key),
        }
    }
    fn read(&self) -> Result<BTreeMap<String, String>> {
        let key = self.key.lock().unwrap().clone();
        match std::fs::read_to_string(&self.path) {
            Ok(t) => Ok(serde_json::from_str(&dec3(&t, &key)?)?),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(BTreeMap::new()),
            Err(e) => Err(e.into()),
        }
    }
    fn write(&self, m: &BTreeMap<String, String>) -> Result<()> {
        let key = self.key.lock().unwrap().clone();
        atomic_write(&self.path, enc3(&serde_json::to_string(m)?, &key).as_bytes())
    }
}

impl SecretStore for FileSecrets {
    fn get(&self, k: &str) -> Result<Option<String>> {
        Ok(self.read()?.get(k).cloned())
    }
    fn set(&self, k: &str, v: &str) -> Result<()> {
        let mut m = self.read()?;
        m.insert(k.into(), v.into());
        self.write(&m)
    }
    fn delete(&self, k: &str) -> Result<()> {
        let mut m = self.read()?;
        m.remove(k);
        self.write(&m)
    }
    /// Reads `secrets.enc` with the current key, rewrites it under `new_key`
    /// and keeps using `new_key` from then on. The key is switched only after
    /// the write succeeded.
    fn rekey(&self, new_key: &KeyMaterial) -> Result<()> {
        let m = self.read()?;
        if self.path.exists() {
            atomic_write(
                &self.path,
                enc3(&serde_json::to_string(&m)?, new_key).as_bytes(),
            )?;
        }
        *self.key.lock().unwrap() = new_key.clone();
        Ok(())
    }
}

/// Tries the primary store (OS keyring) and falls back to the secondary one
/// whenever the primary is unavailable or errors.
pub struct FallbackSecrets {
    pub primary: Box<dyn SecretStore>,
    pub fallback: Box<dyn SecretStore>,
}

impl SecretStore for FallbackSecrets {
    fn get(&self, k: &str) -> Result<Option<String>> {
        match self.primary.get(k) {
            Ok(Some(v)) => Ok(Some(v)),
            Ok(None) | Err(_) => self.fallback.get(k),
        }
    }
    fn set(&self, k: &str, v: &str) -> Result<()> {
        match self.primary.set(k, v) {
            Ok(()) => {
                let _ = self.fallback.delete(k);
                Ok(())
            }
            Err(_) => self.fallback.set(k, v),
        }
    }
    fn delete(&self, k: &str) -> Result<()> {
        let a = self.primary.delete(k);
        let b = self.fallback.delete(k);
        a.and(b)
    }
    fn rekey(&self, new_key: &KeyMaterial) -> Result<()> {
        self.primary.rekey(new_key)?;
        self.fallback.rekey(new_key)
    }
}
