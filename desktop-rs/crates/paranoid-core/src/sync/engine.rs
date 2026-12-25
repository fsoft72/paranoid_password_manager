use super::{merge_by_timestamp, merge_entries, merge_tombstones, SyncBackend, SyncPayload};
use crate::crypto::*;
use crate::migrate::{decode_payload, DATA_FORMAT};
use crate::model::*;
use crate::store::Vault;
use crate::{Error, Result};
use std::collections::{BTreeSet, HashMap};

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

/// Refuses a remote written in a data format newer than [`DATA_FORMAT`].
fn check_format(remote: &SyncManifest) -> Result<()> {
    if remote.format > DATA_FORMAT {
        return Err(Error::FormatTooNew);
    }
    Ok(())
}

/// Compares the local manifest with the remote one. A remote in a newer data
/// format is refused with [`Error::FormatTooNew`].
pub fn check_for_updates(
    backend: &mut dyn SyncBackend,
    local: &SyncManifest,
) -> Result<SyncCheckResult> {
    let Some(remote) = backend.fetch_remote_manifest()? else {
        return Ok(SyncCheckResult::FirstSync);
    };
    check_format(&remote)?;
    Ok(if local.is_older_than(&remote) {
        SyncCheckResult::RemoteNewer
    } else if remote.is_older_than(local) {
        SyncCheckResult::LocalNewer
    } else {
        SyncCheckResult::UpToDate
    })
}

/// What a sync cycle has to do, decided from the manifests alone.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncPlan {
    /// Local and remote are the same version: nothing to transfer.
    UpToDate,
    /// The remote is still the one this device last synced with (or there is
    /// no remote yet): upload local data without downloading anything.
    PushOnly,
    /// The remote changed: download, merge and upload only if needed.
    Merge,
}

/// Picks the cheapest safe plan.
///
/// `base` is the remote manifest this device last synced with (in memory, so
/// `None` after a restart): when the remote still equals it, nobody else wrote
/// in the meantime and the local data can be pushed without a merge.
/// A remote in a newer data format is refused with [`Error::FormatTooNew`].
pub fn plan_sync(
    local: &SyncManifest,
    remote: Option<&SyncManifest>,
    base: Option<&SyncManifest>,
) -> Result<SyncPlan> {
    let Some(remote) = remote else {
        return Ok(SyncPlan::PushOnly);
    };
    check_format(remote)?;
    // Full equality (device id included): two devices can save the same
    // version in the same millisecond.
    if local == remote {
        return Ok(SyncPlan::UpToDate);
    }
    if base == Some(remote) {
        return Ok(SyncPlan::PushOnly);
    }
    Ok(SyncPlan::Merge)
}

/// `(id, lastModified)` of every item, to compare two lists cheaply.
fn keys<T>(
    items: &[T],
    id_of: impl Fn(&T) -> &str,
    ts_of: impl Fn(&T) -> i64,
) -> BTreeSet<(String, i64)> {
    items
        .iter()
        .map(|i| (id_of(i).to_string(), ts_of(i)))
        .collect()
}

/// True when every merged entry is exactly the remote copy with the same id.
///
/// Comparing only `(id, __updated)` is not enough: on equal timestamps the
/// local copy can win the tie-break, and then it must be uploaded so the other
/// devices converge.
fn same_entries(merged: &[VaultEntry], remote: &[VaultEntry]) -> bool {
    let by_id: HashMap<&str, &VaultEntry> = remote.iter().map(|r| (r.id.as_str(), r)).collect();
    merged.iter().all(|m| by_id.get(m.id.as_str()) == Some(&m))
}

/// `(type, id, deletedAt)` of every tombstone.
fn tomb_keys(tombs: &[Tombstone]) -> BTreeSet<(String, String, i64)> {
    tombs
        .iter()
        .map(|t| (t.kind.clone(), t.id.clone(), t.deleted_at))
        .collect()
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
    if let Some(p) = payload {
        vault.begin_upload()?;
        backend.upload_data(&p)?;
        vault.finish_upload()?;
    }
    Ok(outcome)
}

/// Phase 2 (no network): merges `remote` into `vault`, saves it and builds the
/// payload to upload. With no remote data the local data is simply pushed.
///
/// The payload is `None` when the merge result equals the remote data: the
/// vault then adopts the remote manifest and nothing has to be uploaded. After an
/// interrupted upload there is always a payload: the remote data may be ours
/// under an old manifest, and other devices would never notice it.
pub fn merge_remote(
    vault: &mut Vault,
    remote: Option<SyncPayload>,
    sync_key: &KeyMaterial,
) -> Result<(SyncOutcome, Option<SyncPayload>)> {
    let Some(remote) = remote else {
        return Ok((
            SyncOutcome {
                first_sync: true,
                ..Default::default()
            },
            Some(build_payload(vault, sync_key)?),
        ));
    };

    // Nothing is touched before the remote is known to be readable: a newer
    // format is refused, an older one migrated (and then always re-uploaded).
    check_format(&remote.manifest)?;
    let decrypt_err = |_| Error::Sync("cannot decrypt remote data: wrong sync password?".into());
    let remote_vault = dec3(&remote.encrypted_vault, sync_key).map_err(decrypt_err)?;
    let decoded = decode_payload(&remote_vault, &remote.templates_json)?;
    let (remote_entries, remote_templates) = (decoded.entries, decoded.templates);
    let remote_tombs: Vec<Tombstone> =
        parse(&remote.tombstones_json, "tombstones").unwrap_or_default();

    let tombs = merge_tombstones(&vault.tombstones, &remote_tombs);

    let entries = merge_entries(&vault.entries, &remote_entries, &tombs);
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
    fn remote_list<T: serde::de::DeserializeOwned>(
        enc: &Option<String>,
        key: &str,
        sync_key: &KeyMaterial,
    ) -> Option<Vec<T>> {
        match enc.as_deref().filter(|s| !s.is_empty()) {
            None => Some(vec![]),
            Some(e) => parse::<T>(&dec3(e, sync_key).ok()?, key).ok(),
        }
    }
    let remote_otp: Option<Vec<OtpEntry>> =
        remote_list(&remote.encrypted_otp, "otpEntries", sync_key);
    let remote_workspaces: Option<Vec<Workspace>> =
        remote_list(&remote.encrypted_workspaces, "workspaces", sync_key);
    let otp = remote_otp.as_ref().map(|r| {
        merge_by_timestamp(
            &vault.otp,
            r,
            |e| &e.id,
            |e| e.last_modified,
            TombstoneType::Otp,
            &tombs,
        )
    });
    let workspaces = remote_workspaces.as_ref().map(|r| {
        merge_by_timestamp(
            &vault.workspaces,
            r,
            |w| &w.id,
            |w| w.last_modified,
            TombstoneType::Workspace,
            &tombs,
        )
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

    let outcome = SyncOutcome {
        first_sync: false,
        deleted_workspaces: deleted,
    };

    // Pure pull: the remote already holds everything we have, so there is
    // nothing to upload. Adopting its manifest makes the next check "up to date".
    // A migrated remote is never "the same": it must be re-uploaded in format 2.
    let same_as_remote = !vault.upload_interrupted()
        && !decoded.migrated
        && keys(&vault.entries, |e| &e.id, |e| e.updated)
            == keys(&remote_entries, |e| &e.id, |e| e.updated)
        && same_entries(&vault.entries, &remote_entries)
        && keys(&vault.templates, |t| &t.id, |t| t.last_modified)
            == keys(&remote_templates, |t| &t.id, |t| t.last_modified)
        && tomb_keys(&vault.tombstones) == tomb_keys(&remote_tombs)
        && remote_otp.is_some_and(|r| {
            keys(&vault.otp, |e| &e.id, |e| e.last_modified)
                == keys(&r, |e| &e.id, |e| e.last_modified)
        })
        && remote_workspaces.is_some_and(|r| {
            keys(&vault.workspaces, |w| &w.id, |w| w.last_modified)
                == keys(&r, |w| &w.id, |w| w.last_modified)
        });
    if same_as_remote {
        vault.save_with_manifest(remote.manifest)?;
        return Ok((outcome, None));
    }

    vault.save()?;
    let payload = build_payload(vault, sync_key)?;
    Ok((outcome, Some(payload)))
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
