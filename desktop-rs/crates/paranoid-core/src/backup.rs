//! Backups: `.zip` (plain) and `.xzip` (`salt(16) ‖ triple-AES-GCM(zip)`),
//! same layout as `Vault.createZip` / `backupImport` in the Flutter app.

use crate::crypto::*;
use crate::migrate::decode_payload;
use crate::model::*;
use crate::store::Vault;
use crate::{Error, Result};
use std::io::{Cursor, Read, Write};

/// Decoded backup contents.
#[derive(Debug, Default)]
pub struct BackupData {
    pub entries: Vec<VaultEntry>,
    pub templates: Vec<FormTemplate>,
    pub otp: Option<Vec<OtpEntry>>,
    pub workspaces: Option<Vec<Workspace>>,
}

pub fn is_plain_zip(bytes: &[u8]) -> bool {
    bytes.starts_with(b"PK\x03\x04") || bytes.starts_with(b"PK\x05\x06")
}

/// Creates a backup. With a non-empty `password` the result is an `.xzip`.
pub fn create_backup(v: &Vault, password: Option<&str>) -> Result<Vec<u8>> {
    let mut zw = zip::ZipWriter::new(Cursor::new(Vec::new()));
    let opts = zip::write::SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Deflated);
    let mut add = |name: &str, json: String| -> Result<()> {
        zw.start_file(name, opts)
            .map_err(|e| Error::Zip(e.to_string()))?;
        zw.write_all(json.as_bytes())?;
        Ok(())
    };
    add("vault.json", v.entries_json()?)?;
    add("templates.json", v.templates_json()?)?;
    if !v.otp.is_empty() {
        add(
            "otp.json",
            serde_json::to_string(&serde_json::json!({"otpEntries": v.otp}))?,
        )?;
    }
    if !v.workspaces.is_empty() {
        add(
            "workspaces.json",
            serde_json::to_string(&serde_json::json!({"version": 1, "workspaces": v.workspaces}))?,
        )?;
    }
    let zip = zw
        .finish()
        .map_err(|e| Error::Zip(e.to_string()))?
        .into_inner();

    match password.filter(|p| !p.is_empty()) {
        None => Ok(zip),
        Some(p) => {
            let salt = random_bytes::<SALT_LENGTH>();
            let km = derive_legacy(p, &salt, PBKDF2_ITERATIONS);
            let mut out = salt.to_vec();
            out.extend(enc_bytes3(&zip, &km));
            Ok(out)
        }
    }
}

/// Parses a backup (plain or encrypted) without touching the vault.
/// Entries and templates in data format 1 are migrated to the current format.
pub fn read_backup(bytes: &[u8], password: Option<&str>) -> Result<BackupData> {
    let zip_bytes = if is_plain_zip(bytes) {
        bytes.to_vec()
    } else {
        let p = password
            .filter(|p| !p.is_empty())
            .ok_or_else(|| Error::Invalid("Password required for encrypted backup".into()))?;
        if bytes.len() <= SALT_LENGTH {
            return Err(Error::Format("backup too short".into()));
        }
        let km = derive_legacy(p, &bytes[..SALT_LENGTH], PBKDF2_ITERATIONS);
        dec_bytes3(&bytes[SALT_LENGTH..], &km)?
    };
    let mut ar =
        zip::ZipArchive::new(Cursor::new(zip_bytes)).map_err(|e| Error::Zip(e.to_string()))?;
    let mut read = |name: &str| -> Result<Option<String>> {
        match ar.by_name(name) {
            Ok(mut f) => {
                let mut s = String::new();
                f.read_to_string(&mut s)?;
                Ok(Some(s))
            }
            Err(zip::result::ZipError::FileNotFound) => Ok(None),
            Err(e) => Err(Error::Zip(e.to_string())),
        }
    };
    let list = |json: &str, key: &str| -> Result<serde_json::Value> {
        let v: serde_json::Value = serde_json::from_str(json)?;
        Ok(v.get(key).cloned().unwrap_or(serde_json::json!([])))
    };
    let vault =
        read("vault.json")?.ok_or_else(|| Error::Format("backup has no vault.json".into()))?;
    let templates = read("templates.json")?
        .ok_or_else(|| Error::Format("backup has no templates.json".into()))?;
    // Format 1 backups are migrated; newer formats are refused.
    let decoded = decode_payload(&vault, &templates)?;
    let mut d = BackupData {
        entries: decoded.entries,
        templates: decoded.templates,
        ..Default::default()
    };
    if let Some(j) = read("otp.json")? {
        d.otp = Some(serde_json::from_value(list(&j, "otpEntries")?)?);
    }
    if let Some(j) = read("workspaces.json")? {
        d.workspaces = Some(serde_json::from_value(list(&j, "workspaces")?)?);
    }
    Ok(d)
}

/// Applies a backup like the Flutter app: templates are merged by id, entries
/// (and OTP / workspaces when present) replace the current ones. Does not save.
pub fn apply_backup(v: &mut Vault, d: BackupData) {
    for t in d.templates {
        match v.templates.iter_mut().find(|x| x.id == t.id) {
            Some(slot) => *slot = t,
            None => v.templates.push(t),
        }
    }
    v.entries = d.entries;
    if let Some(o) = d.otp {
        v.otp = o;
    }
    if let Some(w) = d.workspaces {
        v.workspaces = w;
        v.workspaces.sort_by_key(|w| w.name.to_lowercase());
    }
    v.strip_unknown_workspaces();
}
