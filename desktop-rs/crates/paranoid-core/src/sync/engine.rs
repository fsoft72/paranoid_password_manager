use super::{merge_by_timestamp, merge_tombstones, SyncBackend, SyncPayload};
use crate::crypto::*;
use crate::model::*;
use crate::store::Vault;
use crate::{Error, Result};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncCheckResult {
    UpToDate,
    RemoteNewer,
    LocalNewer,
    FirstSync,
}

/// What a completed sync changed locally (for the UI).
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct SyncOutcome {
    pub first_sync: bool,
    /// Workspace ids that were deleted on another device (tombstone replay).
    pub deleted_workspaces: Vec<String>,
}

/// Key used to encrypt the remote copy, derived from the sync password hash.
///
/// The sync password is mandatory: the vault key is never used for the remote,
/// because it changes on every master password change or KDF migration and
/// differs between devices (each has its own salt).
pub fn sync_key_for(sync_hash: Option<&str>) -> Result<KeyMaterial> {
    match sync_hash.filter(|h| !h.is_empty()) {
        Some(h) => derive_sync_key(h),
        None => Err(Error::SyncPasswordRequired),
    }
}

pub fn check_for_updates(
    backend: &mut dyn SyncBackend,
    local: &SyncManifest,
) -> Result<SyncCheckResult> {
    let Some(remote) = backend.fetch_remote_manifest()? else {
        return Ok(SyncCheckResult::FirstSync);
    };
    Ok(if local.is_older_than(&remote) {
        SyncCheckResult::RemoteNewer
    } else if remote.is_older_than(local) {
        SyncCheckResult::LocalNewer
    } else {
        SyncCheckResult::UpToDate
    })
}

fn parse<T: serde::de::DeserializeOwned>(json: &str, key: &str) -> Result<Vec<T>> {
    let v: serde_json::Value = serde_json::from_str(json)?;
    match v.get(key) {
        None | Some(serde_json::Value::Null) => Ok(vec![]),
        Some(l) => Ok(serde_json::from_value(l.clone())?),
    }
}

/// Download → merge → save locally → upload. Returns what changed.
///
/// Convenience wrapper over the three phases below; the background worker calls
/// the phases separately so the vault lock is not held during network I/O.
pub fn perform_sync(
    backend: &mut dyn SyncBackend,
    vault: &mut Vault,
    sync_key: &KeyMaterial,
) -> Result<SyncOutcome> {
    let remote = backend.fetch_remote_data()?;
    let (outcome, payload) = merge_remote(vault, remote, sync_key)?;
    backend.upload_data(&payload)?;
    Ok(outcome)
}

/// Phase 2 (no network): merges `remote` into `vault`, saves it and builds the
/// payload to upload. With no remote data the local data is simply pushed.
pub fn merge_remote(
    vault: &mut Vault,
    remote: Option<SyncPayload>,
    sync_key: &KeyMaterial,
) -> Result<(SyncOutcome, SyncPayload)> {
    let Some(remote) = remote else {
        return Ok((
            SyncOutcome {
                first_sync: true,
                ..Default::default()
            },
            build_payload(vault, sync_key)?,
        ));
    };

    let decrypt_err = |_| Error::Sync("cannot decrypt remote data: wrong sync password?".into());
    let remote_entries: Vec<VaultEntry> = parse(
        &dec3(&remote.encrypted_vault, sync_key).map_err(decrypt_err)?,
        "entries",
    )?;
    let remote_templates: Vec<FormTemplate> = parse(&remote.templates_json, "templates")?;
    let remote_tombs: Vec<Tombstone> =
        parse(&remote.tombstones_json, "tombstones").unwrap_or_default();

    let tombs = merge_tombstones(&vault.tombstones, &remote_tombs);

    let entries = merge_by_timestamp(
        &vault.entries,
        &remote_entries,
        |e| &e.id,
        |e| e.last_modified,
        TombstoneType::Entry,
        &tombs,
    );
    let templates = merge_by_timestamp(
        &vault.templates,
        &remote_templates,
        |t| &t.id,
        |t| t.last_modified,
        TombstoneType::Template,
        &tombs,
    );

    // OTP / workspaces: an absent remote file means "empty" (tombstones still apply);
    // a file that cannot be decrypted or parsed is skipped (non-fatal, like Flutter).
    let remote_list = |enc: &Option<String>| -> Option<String> {
        match enc.as_deref().filter(|s| !s.is_empty()) {
            None => Some(String::new()),
            Some(e) => dec3(e, sync_key).ok(),
        }
    };
    let otp = remote_list(&remote.encrypted_otp).and_then(|j| {
        let r = if j.is_empty() {
            vec![]
        } else {
            parse::<OtpEntry>(&j, "otpEntries").ok()?
        };
        Some(merge_by_timestamp(
            &vault.otp,
            &r,
            |e| &e.id,
            |e| e.last_modified,
            TombstoneType::Otp,
            &tombs,
        ))
    });
    let workspaces = remote_list(&remote.encrypted_workspaces).and_then(|j| {
        let r = if j.is_empty() {
            vec![]
        } else {
            parse::<Workspace>(&j, "workspaces").ok()?
        };
        Some(merge_by_timestamp(
            &vault.workspaces,
            &r,
            |w| &w.id,
            |w| w.last_modified,
            TombstoneType::Workspace,
            &tombs,
        ))
    });

    vault.entries = entries;
    vault.templates = templates;
    vault.tombstones = tombs;
    if let Some(o) = otp {
        vault.otp = o;
    }
    if let Some(mut w) = workspaces {
        w.sort_by_key(|w| w.name.to_lowercase());
        vault.workspaces = w;
    }

    // Tombstone replay: strip deleted workspace ids from every entry.
    let deleted: Vec<String> = vault
        .tombstones
        .iter()
        .filter(|t| t.is(TombstoneType::Workspace))
        .map(|t| t.id.clone())
        .collect();
    for id in &deleted {
        vault.strip_workspace(id);
    }

    vault.save()?;
    let payload = build_payload(vault, sync_key)?;
    Ok((
        SyncOutcome {
            first_sync: false,
            deleted_workspaces: deleted,
        },
        payload,
    ))
}

/// Builds the upload payload from the current vault state.
pub fn build_payload(vault: &Vault, sync_key: &KeyMaterial) -> Result<SyncPayload> {
    let files = vault.plain_files()?;
    let get = |name: &str| {
        files
            .iter()
            .find(|(n, _)| *n == name)
            .map(|(_, j)| j.clone())
            .unwrap()
    };
    Ok(SyncPayload {
        encrypted_vault: enc3(&get("vault.enc"), sync_key),
        // Kept in plaintext for compatibility with the Flutter client.
        templates_json: get("templates.enc"),
        tombstones_json: get("tombstones.enc"),
        manifest: vault.manifest.clone(),
        encrypted_otp: (!vault.otp.is_empty()).then(|| enc3(&get("otp.enc"), sync_key)),
        encrypted_workspaces: (!vault.workspaces.is_empty())
            .then(|| enc3(&get("workspaces.enc"), sync_key)),
    })
}
