//! Non-secret preferences (JSON file) and the secret store abstraction.

use crate::crypto::{dec3, enc3, KeyMaterial};
use crate::store::atomic_write;
use crate::Result;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

/// Order of the password list.
#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum EntrySort {
    /// By title, A to Z.
    #[default]
    Alphabetical,
    /// Newest created first.
    Created,
    /// Most recently updated first.
    Updated,
}

impl EntrySort {
    pub const ALL: [EntrySort; 3] = [
        EntrySort::Alphabetical,
        EntrySort::Created,
        EntrySort::Updated,
    ];

    /// Label shown in the sort menu.
    pub fn label(self) -> &'static str {
        match self {
            EntrySort::Alphabetical => "Alphabetical",
            EntrySort::Created => "Newest first",
            EntrySort::Updated => "Recently updated",
        }
    }
}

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
    /// Order of the password list. Local to the device, never synced.
    pub entry_sort: EntrySort,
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
            entry_sort: EntrySort::default(),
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
    /// Raw file contents; `None` when the file does not exist.
    fn read_raw(&self) -> Result<Option<String>> {
        match std::fs::read_to_string(&self.path) {
            Ok(t) => Ok(Some(t)),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e.into()),
        }
    }

    /// Decrypts `raw` with the current key. A decryption failure is reported
    /// as a format error, not [`crate::Error::AuthFailed`]: the vault password
    /// was already verified, so the file is stale or corrupted.
    fn decrypt(&self, raw: &str) -> Result<BTreeMap<String, String>> {
        let key = self.key.lock().unwrap().clone();
        let json = dec3(raw, &key).map_err(|_| {
            crate::Error::Format(format!(
                "{} cannot be decrypted with the vault key (written under a previous master password?)",
                self.path.display()
            ))
        })?;
        Ok(serde_json::from_str(&json)?)
    }

    fn read(&self) -> Result<BTreeMap<String, String>> {
        match self.read_raw()? {
            Some(t) => self.decrypt(&t),
            None => Ok(BTreeMap::new()),
        }
    }
    fn write(&self, m: &BTreeMap<String, String>) -> Result<()> {
        let key = self.key.lock().unwrap().clone();
        atomic_write(
            &self.path,
            enc3(&serde_json::to_string(m)?, &key).as_bytes(),
        )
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
    ///
    /// A file that cannot be decrypted with the current key (left over from an
    /// earlier password change) holds nothing recoverable here: it is moved to
    /// `secrets.enc.stale` so it does not block the change, and the secrets
    /// must be entered again.
    fn rekey(&self, new_key: &KeyMaterial) -> Result<()> {
        let Some(raw) = self.read_raw()? else {
            *self.key.lock().unwrap() = new_key.clone();
            return Ok(());
        };
        match self.decrypt(&raw) {
            Ok(m) => atomic_write(
                &self.path,
                enc3(&serde_json::to_string(&m)?, new_key).as_bytes(),
            )?,
            Err(crate::Error::Format(_)) => {
                std::fs::rename(&self.path, self.path.with_extension("enc.stale"))?
            }
            Err(e) => return Err(e),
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

#[cfg(test)]
mod entry_sort_tests {
    use super::*;

    #[test]
    fn defaults_to_alphabetical_and_old_files_still_load() {
        assert_eq!(Settings::default().entry_sort, EntrySort::Alphabetical);
        let s: Settings = serde_json::from_str(r#"{"save_json":true}"#).unwrap();
        assert_eq!(s.entry_sort, EntrySort::Alphabetical);
    }

    #[test]
    fn sort_choice_round_trips() {
        let s = Settings {
            entry_sort: EntrySort::Updated,
            ..Settings::default()
        };
        let back: Settings = serde_json::from_str(&serde_json::to_string(&s).unwrap()).unwrap();
        assert_eq!(back.entry_sort, EntrySort::Updated);
    }
}
