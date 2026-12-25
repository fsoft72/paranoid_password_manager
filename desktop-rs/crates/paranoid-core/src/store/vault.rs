use super::fs::{atomic_write, read_opt, write_tmp};
use crate::crypto::*;
use crate::migrate::{decode_payload, DATA_FORMAT};
use crate::model::*;
use crate::{Error, Result};
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

pub const SAVE_FORMAT: i64 = 4;
const DEFAULT_LEGACY_ITERATIONS: u32 = 600_000;
/// Present from the start of an upload until the remote is verified.
const UPLOAD_MARKER: &str = "sync_upload.pending";
const APP_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Contents of `vault.meta`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VaultMeta {
    #[serde(default)]
    pub version: String,
    #[serde(default)]
    pub dt: i64,
    #[serde(default)]
    pub enc: String,
    #[serde(default)]
    pub format: Option<i64>,
    #[serde(default)]
    pub salt: Option<String>,
    #[serde(default)]
    pub iterations: Option<u32>,
    #[serde(default)]
    pub kdf: Option<String>,
}

/// An unlocked vault: derived key + all decrypted collections.
pub struct Vault {
    dir: PathBuf,
    key: KeyMaterial,
    salt: Vec<u8>,
    pub entries: Vec<VaultEntry>,
    pub templates: Vec<FormTemplate>,
    pub tombstones: Vec<Tombstone>,
    pub otp: Vec<OtpEntry>,
    pub workspaces: Vec<Workspace>,
    pub manifest: SyncManifest,
    pub device_id: String,
    /// Keep a plaintext `vault.json` copy next to `vault.enc` (off by default).
    pub save_plain_json: bool,
    iterations_override: Option<u32>,
    legacy_cleanup: bool,
}

impl std::fmt::Debug for Vault {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Vault")
            .field("dir", &self.dir)
            .field("entries", &self.entries.len())
            .finish()
    }
}

impl Vault {
    // ---- lifecycle ---------------------------------------------------------

    pub fn exists(dir: &Path) -> bool {
        dir.join("vault.meta").is_file()
    }

    /// Creates a brand-new vault in `dir` (the `Paranoid` folder).
    pub fn create(dir: &Path, password: &str, device_id: &str) -> Result<Vault> {
        Self::create_with_iterations(dir, password, device_id, PBKDF2_ITERATIONS)
    }

    pub fn create_with_iterations(
        dir: &Path,
        password: &str,
        device_id: &str,
        iterations: u32,
    ) -> Result<Vault> {
        if Self::exists(dir) {
            return Err(Error::VaultExists);
        }
        let salt = random_bytes::<SALT_LENGTH>().to_vec();
        let mut v = Vault {
            dir: dir.to_path_buf(),
            key: derive_v2(password, &salt, iterations),
            salt,
            entries: vec![],
            templates: FormTemplate::defaults(),
            tombstones: vec![],
            otp: vec![],
            workspaces: vec![],
            manifest: SyncManifest::default(),
            device_id: device_id.to_string(),
            save_plain_json: false,
            iterations_override: Some(iterations),
            legacy_cleanup: false,
        };
        v.save()?;
        Ok(v)
    }

    pub fn read_meta(dir: &Path) -> Result<VaultMeta> {
        let s = read_opt(&dir.join("vault.meta"))?.ok_or(Error::VaultNotFound)?;
        Ok(serde_json::from_str(&s)?)
    }

    /// Opens an existing vault. Fails with [`Error::AuthFailed`] on a wrong password.
    /// Vaults using an older KDF scheme / iteration count are migrated transparently.
    pub fn unlock(dir: &Path, password: &str, device_id: &str) -> Result<Vault> {
        let meta = Self::read_meta(dir)?;
        let format = meta.format.unwrap_or(1);
        if format != SAVE_FORMAT || meta.salt.is_none() || meta.enc.is_empty() {
            return Err(Error::UnsupportedFormat(format));
        }
        let salt = B64
            .decode(meta.salt.as_deref().unwrap())
            .map_err(|e| Error::Format(format!("salt: {e}")))?;
        let iterations = meta.iterations.unwrap_or(DEFAULT_LEGACY_ITERATIONS);
        let use_hkdf = meta.kdf.as_deref() == Some(KDF_PBKDF2_HKDF);
        let key = if use_hkdf {
            derive_v2(password, &salt, iterations)
        } else {
            derive_legacy(password, &salt, iterations)
        };
        if !verify_check_token(&meta.enc, &key) {
            return Err(Error::AuthFailed);
        }

        let mut v = Vault {
            dir: dir.to_path_buf(),
            key,
            salt,
            entries: vec![],
            templates: vec![],
            tombstones: vec![],
            otp: vec![],
            workspaces: vec![],
            manifest: SyncManifest::default(),
            device_id: device_id.to_string(),
            save_plain_json: false,
            iterations_override: Some(iterations),
            legacy_cleanup: false,
        };
        let mut dirty = v.load_all()?;
        if v.templates.is_empty() {
            v.templates = FormTemplate::defaults();
        }
        // Silent KDF migration: new salt, HKDF scheme and current iteration count.
        if !use_hkdf || iterations != PBKDF2_ITERATIONS {
            v.salt = random_bytes::<SALT_LENGTH>().to_vec();
            v.key = derive_v2(password, &v.salt, PBKDF2_ITERATIONS);
            v.iterations_override = Some(PBKDF2_ITERATIONS);
            dirty = true;
        }
        if dirty {
            v.save()?;
        }
        Ok(v)
    }

    /// Re-encrypts the vault under `new_password` (new salt, current KDF).
    /// Fails with [`Error::AuthFailed`] when `old_password` is wrong; the vault
    /// is left untouched in that case, and also when writing the files fails.
    pub fn change_password(&mut self, old_password: &str, new_password: &str) -> Result<()> {
        let iterations = self.iterations_override.unwrap_or(PBKDF2_ITERATIONS);
        let candidate = derive_v2(old_password, &self.salt, iterations);
        if !verify_check_token(&make_check_token(&self.key), &candidate) {
            return Err(Error::AuthFailed);
        }
        let old = (
            self.key.clone(),
            self.salt.clone(),
            self.iterations_override,
        );
        self.salt = random_bytes::<SALT_LENGTH>().to_vec();
        self.key = derive_v2(new_password, &self.salt, PBKDF2_ITERATIONS);
        self.iterations_override = Some(PBKDF2_ITERATIONS);
        if let Err(e) = self.save() {
            (self.key, self.salt, self.iterations_override) = old;
            return Err(e);
        }
        Ok(())
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    pub fn key(&self) -> &KeyMaterial {
        &self.key
    }

    // ---- persistence -------------------------------------------------------

    fn read_enc(&self, name: &str) -> Result<Option<String>> {
        match read_opt(&self.dir.join(name))? {
            Some(s) => Ok(Some(dec3(&s, &self.key)?)),
            None => Ok(None),
        }
    }

    /// Loads all collections. Returns true when a legacy plaintext file or an
    /// older data format was migrated and a re-save is needed. Any decryption /
    /// parse error, or data newer than [`DATA_FORMAT`], aborts the unlock (never
    /// silently replaced by empty data).
    fn load_all(&mut self) -> Result<bool> {
        let mut dirty = false;

        let vault_json = self.read_enc("vault.enc")?.unwrap_or_default();
        let templates_json = match self.read_enc("templates.enc")? {
            Some(j) => j,
            None => {
                let legacy = read_opt(&self.dir.join("templates.json"))?;
                dirty |= legacy.is_some();
                legacy.unwrap_or_default()
            }
        };
        let decoded = decode_payload(&vault_json, &templates_json)?;
        self.entries = decoded.entries;
        self.templates = decoded.templates;
        dirty |= decoded.migrated;
        if let Some(j) = self.read_enc("tombstones.enc")? {
            self.tombstones = parse_list::<Tombstone>(&j, "tombstones")?;
        } else if let Some(j) = read_opt(&self.dir.join("tombstones.json"))? {
            self.tombstones = parse_list::<Tombstone>(&j, "tombstones")?;
            dirty = true;
        }
        if let Some(j) = self.read_enc("otp.enc")? {
            self.otp = parse_list::<OtpEntry>(&j, "otpEntries")?;
        }
        if let Some(j) = self.read_enc("workspaces.enc")? {
            self.workspaces = parse_list::<Workspace>(&j, "workspaces")?;
            self.sort_workspaces();
        }
        if let Some(j) = read_opt(&self.dir.join("sync_manifest.json"))? {
            self.manifest = serde_json::from_str(&j)?;
        }
        if dirty {
            // legacy plaintext files are removed after the encrypted copies are written
            self.legacy_cleanup = true;
        }
        Ok(dirty)
    }

    /// `{"format": 2, "entries": [...]}`, the plaintext of `vault.enc`.
    pub fn entries_json(&self) -> Result<String> {
        Ok(serde_json::to_string(
            &serde_json::json!({"format": DATA_FORMAT, "entries": self.entries}),
        )?)
    }

    /// `{"format": 2, "templates": [...]}`, the plaintext of `templates.enc`.
    pub fn templates_json(&self) -> Result<String> {
        Ok(serde_json::to_string(
            &serde_json::json!({"format": DATA_FORMAT, "templates": self.templates}),
        )?)
    }

    /// Serialises the collections as `(file name, plaintext JSON)`.
    ///
    /// `vault.enc` comes before `templates.enc` (and is renamed first): an
    /// interrupted write can then only leave a new vault next to old
    /// templates, which decodes fine since each payload is migrated by its
    /// own format.
    pub fn plain_files(&self) -> Result<Vec<(&'static str, String)>> {
        Ok(vec![
            ("vault.enc", self.entries_json()?),
            ("templates.enc", self.templates_json()?),
            (
                "tombstones.enc",
                serde_json::to_string(&serde_json::json!({"tombstones": self.tombstones}))?,
            ),
            (
                "otp.enc",
                serde_json::to_string(&serde_json::json!({"otpEntries": self.otp}))?,
            ),
            (
                "workspaces.enc",
                serde_json::to_string(
                    &serde_json::json!({"version": 1, "workspaces": self.workspaces}),
                )?,
            ),
        ])
    }

    /// Writes every file (all `.tmp` first, then renames, `vault.meta` last) and
    /// bumps the sync manifest.
    pub fn save(&mut self) -> Result<()> {
        self.manifest.bump(&self.device_id);
        self.write_files()
    }

    /// Writes every file like [`Vault::save`], but adopts `manifest` instead of
    /// bumping it: used after a pull whose result equals the remote data, so
    /// the local copy is marked as identical to the remote.
    pub fn save_with_manifest(&mut self, manifest: SyncManifest) -> Result<()> {
        self.manifest = manifest;
        self.write_files()
    }

    /// Writes every file (all `.tmp` first, then renames, `vault.meta` last).
    fn write_files(&mut self) -> Result<()> {
        std::fs::create_dir_all(&self.dir)?;

        let mut staged: Vec<(PathBuf, PathBuf)> = Vec::new();
        let mut stage = |name: &str, data: &str| -> Result<()> {
            let target = self.dir.join(name);
            let tmp = write_tmp(&target, data.as_bytes())?;
            staged.push((tmp, target));
            Ok(())
        };

        for (name, plain) in self.plain_files()? {
            stage(name, &enc3(&plain, &self.key))?;
        }
        let meta = VaultMeta {
            version: APP_VERSION.to_string(),
            dt: now_ms(),
            enc: make_check_token(&self.key),
            format: Some(SAVE_FORMAT),
            salt: Some(B64.encode(&self.salt)),
            iterations: Some(self.iterations_override.unwrap_or(PBKDF2_ITERATIONS)),
            kdf: Some(KDF_PBKDF2_HKDF.to_string()),
        };
        stage(
            "sync_manifest.json",
            &serde_json::to_string(&self.manifest)?,
        )?;
        if self.save_plain_json {
            stage("vault.json", &self.entries_json()?)?;
        }
        // vault.meta last: it is what makes the new key authoritative.
        stage("vault.meta", &serde_json::to_string(&meta)?)?;

        for (tmp, target) in staged {
            std::fs::rename(tmp, target)?;
        }
        if !self.save_plain_json {
            let _ = std::fs::remove_file(self.dir.join("vault.json"));
        }
        if self.legacy_cleanup {
            let _ = std::fs::remove_file(self.dir.join("templates.json"));
            let _ = std::fs::remove_file(self.dir.join("tombstones.json"));
            self.legacy_cleanup = false;
        }
        Ok(())
    }

    // ---- upload marker -----------------------------------------------------

    /// Records on disk that the remote is about to be written. The marker
    /// survives a crash, so a half-written remote is recognised after a restart.
    pub fn begin_upload(&self) -> Result<()> {
        atomic_write(&self.dir.join(UPLOAD_MARKER), b"1\n")
    }

    /// Clears the marker: the remote holds the whole upload.
    pub fn finish_upload(&self) -> Result<()> {
        match std::fs::remove_file(self.dir.join(UPLOAD_MARKER)) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e.into()),
            _ => Ok(()),
        }
    }

    /// True when the last upload never completed: the remote may hold new data
    /// under an old manifest, so its manifest cannot be trusted.
    pub fn upload_interrupted(&self) -> bool {
        self.dir.join(UPLOAD_MARKER).exists()
    }

    // ---- entries -----------------------------------------------------------

    pub fn add_entry(&mut self, mut e: VaultEntry) -> String {
        e.touch();
        if e.id.is_empty() {
            e.id = new_id();
        }
        let id = e.id.clone();
        match self.entries.iter_mut().find(|x| x.id == id) {
            Some(slot) => *slot = e,
            None => self.entries.push(e),
        }
        id
    }

    pub fn delete_entry(&mut self, id: &str) -> bool {
        let before = self.entries.len();
        self.entries.retain(|e| e.id != id);
        if self.entries.len() == before {
            return false;
        }
        self.tombstones
            .push(Tombstone::new(id, TombstoneType::Entry));
        true
    }

    pub fn entry(&self, id: &str) -> Option<&VaultEntry> {
        self.entries.iter().find(|e| e.id == id)
    }

    /// Entries matching `query` (empty = all), optionally restricted to a workspace.
    pub fn search_entries(&self, query: &str, workspace: Option<&str>) -> Vec<&VaultEntry> {
        self.entries
            .iter()
            .filter(|e| {
                workspace.is_none_or(|w| w.is_empty() || e.workspace_ids.iter().any(|x| x == w))
            })
            .filter(|e| query.trim().is_empty() || e.matches(query))
            .collect()
    }

    /// Every tag used by an entry, sorted and without duplicates.
    pub fn all_tags(&self) -> Vec<String> {
        let mut tags: Vec<String> = self
            .entries
            .iter()
            .flat_map(|e| e.tags.iter().cloned())
            .collect();
        tags.sort_unstable();
        tags.dedup();
        tags
    }

    // ---- templates ---------------------------------------------------------

    pub fn template(&self, id: &str) -> Option<&FormTemplate> {
        self.templates.iter().find(|t| t.id == id)
    }

    pub fn add_template(&mut self, mut t: FormTemplate) -> String {
        t.last_modified = now_ms();
        if t.id.is_empty() {
            t.id = new_id();
        }
        let id = t.id.clone();
        match self.templates.iter_mut().find(|x| x.id == id) {
            Some(slot) => *slot = t,
            None => self.templates.push(t),
        }
        id
    }

    pub fn duplicate_template(&mut self, id: &str) -> Option<String> {
        let copy = self.template(id)?.duplicate();
        let new = copy.id.clone();
        self.templates.push(copy);
        Some(new)
    }

    pub fn delete_template(&mut self, id: &str) -> bool {
        let before = self.templates.len();
        self.templates.retain(|t| t.id != id);
        if self.templates.len() == before {
            return false;
        }
        self.tombstones
            .push(Tombstone::new(id, TombstoneType::Template));
        true
    }

    // ---- OTP ---------------------------------------------------------------

    pub fn add_otp(&mut self, mut e: OtpEntry) -> String {
        e.last_modified = now_ms();
        let id = e.id.clone();
        match self.otp.iter_mut().find(|x| x.id == id) {
            Some(slot) => *slot = e,
            None => self.otp.push(e),
        }
        id
    }

    pub fn delete_otp(&mut self, id: &str) -> bool {
        let before = self.otp.len();
        self.otp.retain(|e| e.id != id);
        if self.otp.len() == before {
            return false;
        }
        self.tombstones.push(Tombstone::new(id, TombstoneType::Otp));
        true
    }

    pub fn clear_otp(&mut self) {
        let now = now_ms();
        for e in self.otp.drain(..) {
            self.tombstones.push(Tombstone {
                id: e.id,
                kind: TombstoneType::Otp.as_str().into(),
                deleted_at: now,
            });
        }
    }

    /// Adds entries that are not duplicates (same secret and service). Returns the count added.
    pub fn import_otp(&mut self, entries: Vec<OtpEntry>) -> usize {
        let mut n = 0;
        for e in entries {
            if self
                .otp
                .iter()
                .any(|x| x.secret == e.secret && x.service_name == e.service_name)
            {
                continue;
            }
            self.add_otp(e);
            n += 1;
        }
        n
    }

    // ---- workspaces --------------------------------------------------------

    fn sort_workspaces(&mut self) {
        self.workspaces.sort_by_key(|w| w.name.to_lowercase());
    }

    pub fn workspace(&self, id: &str) -> Option<&Workspace> {
        self.workspaces.iter().find(|w| w.id == id)
    }

    fn validate_ws_name(&self, name: &str, exclude: Option<&str>) -> Result<String> {
        let t = name.trim();
        if t.is_empty() {
            return Err(Error::Invalid("Workspace name cannot be empty".into()));
        }
        let lower = t.to_lowercase();
        if self
            .workspaces
            .iter()
            .any(|w| Some(w.id.as_str()) != exclude && w.name.to_lowercase() == lower)
        {
            return Err(Error::Invalid(format!(
                "A workspace named \"{t}\" already exists"
            )));
        }
        Ok(t.to_string())
    }

    pub fn create_workspace(&mut self, name: &str) -> Result<String> {
        let name = self.validate_ws_name(name, None)?;
        let ws = Workspace::new(&name);
        let id = ws.id.clone();
        self.workspaces.push(ws);
        self.sort_workspaces();
        Ok(id)
    }

    pub fn rename_workspace(&mut self, id: &str, new_name: &str) -> Result<()> {
        let name = self.validate_ws_name(new_name, Some(id))?;
        let ws = self
            .workspaces
            .iter_mut()
            .find(|w| w.id == id)
            .ok_or_else(|| Error::NotFound(format!("workspace {id}")))?;
        ws.name = name;
        ws.last_modified = now_ms();
        self.sort_workspaces();
        Ok(())
    }

    /// Removes the workspace, writes a tombstone and strips its id from all entries and OTPs.
    pub fn delete_workspace(&mut self, id: &str) -> bool {
        let before = self.workspaces.len();
        self.workspaces.retain(|w| w.id != id);
        if self.workspaces.len() == before {
            return false;
        }
        self.tombstones
            .push(Tombstone::new(id, TombstoneType::Workspace));
        self.strip_workspace(id);
        true
    }

    pub fn strip_workspace(&mut self, id: &str) {
        for e in &mut self.entries {
            e.workspace_ids.retain(|x| x != id);
        }
        for e in &mut self.otp {
            e.workspace_ids.retain(|x| x != id);
        }
    }

    /// Returns `current` if it still exists, otherwise "" (= All).
    pub fn reconcile_workspace(&self, current: &str) -> String {
        if current.is_empty() || self.workspace(current).is_some() {
            current.to_string()
        } else {
            String::new()
        }
    }

    /// Drops workspace ids that do not exist (used after a backup import).
    pub fn strip_unknown_workspaces(&mut self) {
        let known: std::collections::HashSet<String> =
            self.workspaces.iter().map(|w| w.id.clone()).collect();
        for e in &mut self.entries {
            e.workspace_ids.retain(|x| known.contains(x));
        }
        for e in &mut self.otp {
            e.workspace_ids.retain(|x| known.contains(x));
        }
    }
}

fn parse_list<T: serde::de::DeserializeOwned>(json: &str, key: &str) -> Result<Vec<T>> {
    let v: serde_json::Value = serde_json::from_str(json)?;
    match v.get(key) {
        None | Some(serde_json::Value::Null) => Ok(vec![]),
        Some(list) => Ok(serde_json::from_value(list.clone())?),
    }
}
