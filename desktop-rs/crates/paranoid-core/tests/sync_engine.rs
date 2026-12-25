mod common;
use common::*;
use paranoid_core::crypto::*;
use paranoid_core::migrate::{DATA_FORMAT, FORMAT_TOO_NEW_MESSAGE};
use paranoid_core::model::*;
use paranoid_core::store::Vault;
use paranoid_core::sync::*;

fn vault(pw: &str, dev: &str) -> (tempfile::TempDir, Vault) {
    let tmp = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(tmp.path(), pw, dev, 1000).unwrap();
    (tmp, v)
}

fn key(hash: &str) -> KeyMaterial {
    derive_sync_key(hash).unwrap()
}

#[test]
fn two_devices_converge_with_a_shared_sync_password() {
    let hash = hash_sync_password("shared");
    let k = key(&hash);
    let remote = MemoryBackend::new();
    let (_ta, mut a) = vault("pw-a", "A");
    let (_tb, mut b) = vault("pw-b", "B"); // different master password, same sync password

    assert_eq!(
        check_for_updates(&mut remote.clone(), &a.manifest).unwrap(),
        SyncCheckResult::FirstSync
    );
    a.add_entry(VaultEntry::new("from A"));
    a.add_otp(OtpEntry::new("otp-a", "JBSWY3DPEHPK3PXP"));
    let ws = a.create_workspace("Work").unwrap();
    a.save().unwrap();
    let out = perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    assert!(out.first_sync);

    assert_eq!(
        check_for_updates(&mut remote.clone(), &b.manifest).unwrap(),
        SyncCheckResult::RemoteNewer
    );
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    assert_eq!(b.entries.len(), 1);
    assert_eq!(b.otp[0].service_name, "otp-a");
    assert_eq!(b.workspaces[0].id, ws);
    assert_eq!(
        check_for_updates(&mut remote.clone(), &b.manifest).unwrap(),
        SyncCheckResult::UpToDate
    );

    // B edits, A picks it up
    let id = b.entries[0].id.clone();
    let mut e = b.entry(&id).unwrap().clone();
    e.title = "edited on B".into();
    std::thread::sleep(std::time::Duration::from_millis(5));
    b.add_entry(e);
    b.save().unwrap();
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    assert_eq!(
        check_for_updates(&mut remote.clone(), &a.manifest).unwrap(),
        SyncCheckResult::RemoteNewer
    );
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    assert_eq!(a.entry(&id).unwrap().title, "edited on B");
}

#[test]
fn deletions_propagate_and_recreation_survives() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let (_ta, mut a) = vault("a", "A");
    let (_tb, mut b) = vault("b", "B");
    let id = a.add_entry(VaultEntry::new("doomed"));
    let keep = a.add_entry(VaultEntry::new("keep"));
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    assert_eq!(b.entries.len(), 2);

    a.delete_entry(&id);
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    assert!(b.entry(&id).is_none());
    assert!(b.entry(&keep).is_some());

    // Re-created later with the same id → survives the tombstone.
    std::thread::sleep(std::time::Duration::from_millis(5));
    let mut again = VaultEntry::new("back");
    again.id = id.clone();
    b.add_entry(again);
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    assert_eq!(a.entry(&id).unwrap().title, "back");
}

#[test]
fn workspace_deletion_is_replayed_on_other_devices() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let (_ta, mut a) = vault("a", "A");
    let (_tb, mut b) = vault("b", "B");
    let ws = a.create_workspace("Temp").unwrap();
    let mut e = VaultEntry::new("x");
    e.workspace_ids = vec![ws.clone()];
    a.add_entry(e);
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    assert_eq!(b.entries[0].workspace_ids, vec![ws.clone()]);

    a.delete_workspace(&ws);
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    let out = perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    assert!(out.deleted_workspaces.contains(&ws));
    assert!(b.workspaces.is_empty());
    assert!(b.entries[0].workspace_ids.is_empty());
}

#[test]
fn wrong_sync_password_fails_without_touching_local_data() {
    let remote = MemoryBackend::new();
    let (_ta, mut a) = vault("a", "A");
    a.add_entry(VaultEntry::new("secret"));
    perform_sync(
        &mut remote.clone(),
        &mut a,
        &key(&hash_sync_password("right")),
    )
    .unwrap();

    let (_tb, mut b) = vault("b", "B");
    b.add_entry(VaultEntry::new("mine"));
    let err = perform_sync(
        &mut remote.clone(),
        &mut b,
        &key(&hash_sync_password("wrong")),
    )
    .unwrap_err();
    assert!(err.to_string().contains("wrong sync password"));
    assert_eq!(b.entries.len(), 1);
    assert_eq!(b.entries[0].title, "mine");
}

#[test]
fn network_errors_surface() {
    let remote = MemoryBackend::new();
    *remote.fail.lock().unwrap() = true;
    let (_t, mut a) = vault("a", "A");
    assert!(check_for_updates(&mut remote.clone(), &a.manifest).is_err());
    assert!(perform_sync(&mut remote.clone(), &mut a, &key(&hash_sync_password("s"))).is_err());
}

#[test]
fn sync_key_requires_a_sync_password_and_never_uses_the_vault_key() {
    let (_t, a) = vault("a", "A");
    assert!(matches!(
        sync_key_for(None),
        Err(paranoid_core::Error::SyncPasswordRequired)
    ));
    assert!(matches!(
        sync_key_for(Some("")),
        Err(paranoid_core::Error::SyncPasswordRequired)
    ));
    let k = sync_key_for(Some(&hash_sync_password("x"))).unwrap();
    assert_ne!(k.as_bytes(), a.key().as_bytes());
}

/// A remote written by the Flutter app (fixture) can be pulled by the Rust client.
#[test]
fn pulls_remote_produced_by_flutter() {
    let e = expected();
    let k = key(e["syncHash"].as_str().unwrap());
    let remote = MemoryBackend::new();
    *remote.remote.lock().unwrap() = Some(SyncPayload {
        encrypted_vault: fixture("sync_vault.enc"),
        templates_json: fixture("templates.json"),
        tombstones_json: fixture("tombstones.json"),
        manifest: serde_json::from_str(&fixture("sync_manifest.json")).unwrap(),
        encrypted_otp: None,
        encrypted_workspaces: None,
    });
    let (_t, mut v) = vault("fresh", "rs");
    perform_sync(&mut remote.clone(), &mut v, &k).unwrap();
    assert!(v.entries.iter().any(|x| x.title == "Zürich Bank ☕"));
    assert!(v.template("website").is_some());
    // and what we pushed back is readable with the same sync key
    let pushed = remote.remote.lock().unwrap().clone().unwrap();
    assert!(dec3(&pushed.encrypted_vault, &k)
        .unwrap()
        .contains("Zürich Bank"));
    let templates: serde_json::Value = serde_json::from_str(&pushed.templates_json).unwrap();
    assert_eq!(templates["format"], DATA_FORMAT);
    assert!(templates["templates"].is_array());
    // the Flutter remote is format 1: it was migrated and re-uploaded in format 2
    assert_eq!(pushed.manifest.format, DATA_FORMAT);
    let e = v.entry("11111111-1111-4111-8111-111111111111").unwrap();
    assert_eq!(e.fields["password"].field_type, FieldType::PASSWORD);
}

#[test]
fn merge_ties_prefer_local_and_tombstones_are_deduped() {
    let mk = |t: &str, ts| {
        let mut e = VaultEntry::new(t);
        e.id = "same".into();
        e.updated = ts;
        e
    };
    let m = merge_by_timestamp(
        &[mk("local", 5)],
        &[mk("remote", 5)],
        |e| &e.id,
        |e| e.updated,
        TombstoneType::Entry,
        &[],
    );
    assert_eq!(m[0].title, "local");
    let m = merge_by_timestamp(
        &[mk("local", 4)],
        &[mk("remote", 5)],
        |e| &e.id,
        |e| e.updated,
        TombstoneType::Entry,
        &[],
    );
    assert_eq!(m[0].title, "remote");
    let t = |ts| Tombstone {
        id: "same".into(),
        kind: "entry".into(),
        deleted_at: ts,
    };
    let dead = merge_by_timestamp(
        &[mk("l", 5)],
        &[],
        |e| &e.id,
        |e| e.updated,
        TombstoneType::Entry,
        &[t(6)],
    );
    assert!(dead.is_empty());
    let alive = merge_by_timestamp(
        &[mk("l", 7)],
        &[],
        |e| &e.id,
        |e| e.updated,
        TombstoneType::Entry,
        &[t(6)],
    );
    assert_eq!(alive.len(), 1);
    let merged = merge_tombstones(&[t(1)], &[t(9), t(3)]);
    assert_eq!(merged.len(), 1);
    assert_eq!(merged[0].deleted_at, 9);
}

#[test]
fn scheduler_debounce_poll_backoff() {
    let mut s = Scheduler::new();
    assert_eq!(s.poll(0), None);
    s.notify_local_change(0); // ignored while stopped
    s.start(1_000);
    assert_eq!(s.poll(1_000), Some(SchedAction::CheckAndSync));
    assert_eq!(s.poll(1_000), None); // running
    s.finish_ok(1_500);
    assert_eq!(s.poll(2_000), None);

    s.notify_local_change(10_000);
    s.notify_local_change(12_000); // debounce restarts
    assert_eq!(s.poll(16_999), None);
    assert_eq!(s.poll(17_000), Some(SchedAction::AutoPush));
    // change arrives while running → resync 1 s after finishing
    s.notify_local_change(17_100);
    assert_eq!(s.poll(23_000), None);
    s.finish_ok(23_500);
    assert_eq!(s.poll(24_400), None);
    assert_eq!(s.poll(24_500), Some(SchedAction::CheckAndSync));
    s.finish_ok(25_000);

    // three consecutive failures → back off 3 × 60 s
    let mut s = Scheduler::new();
    s.start(0);
    for _ in 0..3 {
        assert!(s.poll(1_000).is_some());
        s.finish_err(1_000, false);
        s.on_app_resumed(1_000); // make a check due again without resetting the failure counter
    }
    assert!(s.poll(1_000).is_some());
    s.finish_err(1_000, false);
    assert_eq!(s.failures(), 4);
    assert_eq!(s.next_due(), Some(1_000 + 240_000));
    // offline → retry in 30 s
    let mut o = Scheduler::new();
    o.start(0);
    o.poll(0);
    o.finish_err(5_000, true);
    assert_eq!(o.next_due(), Some(35_000));
    o.stop();
    assert_eq!(o.poll(99_999_999), None);
    assert_eq!(o.next_due(), None);
}

#[test]
fn plan_sync_picks_the_cheapest_safe_plan() {
    let m = |version, last_modified, dev: &str| SyncManifest {
        version,
        last_modified,
        device_id: dev.into(),
        ..SyncManifest::default()
    };
    let local = m(5, 50, "A");
    // no remote yet → push
    assert_eq!(plan_sync(&local, None, None).unwrap(), SyncPlan::PushOnly);
    // same version → nothing to do
    assert_eq!(
        plan_sync(&local, Some(&local.clone()), None).unwrap(),
        SyncPlan::UpToDate
    );
    // remote unchanged since the last sync → push without downloading
    let base = m(4, 40, "A");
    assert_eq!(
        plan_sync(&local, Some(&base), Some(&base)).unwrap(),
        SyncPlan::PushOnly
    );
    // remote written by someone else (or unknown base after a restart) → merge
    let other = m(4, 45, "B");
    assert_eq!(
        plan_sync(&local, Some(&other), Some(&base)).unwrap(),
        SyncPlan::Merge
    );
    assert_eq!(
        plan_sync(&local, Some(&base), None).unwrap(),
        SyncPlan::Merge
    );
}

#[test]
fn pure_pull_adopts_the_remote_manifest_without_uploading() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let (_ta, mut a) = vault("a", "A");
    let (_tb, mut b) = vault("b", "B");
    a.add_entry(VaultEntry::new("from A"));
    a.add_otp(OtpEntry::new("otp-a", "JBSWY3DPEHPK3PXP"));
    a.create_workspace("Work").unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    // First contact: B uploads its own built-in templates, A picks them up.
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    std::thread::sleep(std::time::Duration::from_millis(5));
    a.add_entry(VaultEntry::new("from A"));
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    let pushed = remote.remote.lock().unwrap().clone().unwrap();

    // B changed nothing: it pulls, and the remote stays as A wrote it.
    let (_, payload) = merge_remote(&mut b, Some(pushed.clone()), &k).unwrap();
    assert!(payload.is_none());
    assert_eq!(b.manifest, pushed.manifest);
    assert_eq!(b.entries.len(), 2);
    assert_eq!(
        check_for_updates(&mut remote.clone(), &b.manifest).unwrap(),
        SyncCheckResult::UpToDate
    );
    // the adopted manifest survives a reload from disk
    let on_disk: SyncManifest = serde_json::from_str(
        &std::fs::read_to_string(_tb.path().join("sync_manifest.json")).unwrap(),
    )
    .unwrap();
    assert_eq!(on_disk, pushed.manifest);

    // B with an extra local entry must upload the merge.
    b.add_entry(VaultEntry::new("from B"));
    let (_, payload) = merge_remote(&mut b, Some(pushed), &k).unwrap();
    assert!(payload.is_some());
}

/// Remote holding the shared v1 migration fixture, encrypted with `k`.
fn v1_remote(k: &KeyMaterial) -> MemoryBackend {
    let remote = MemoryBackend::new();
    *remote.remote.lock().unwrap() = Some(SyncPayload {
        encrypted_vault: enc3(&migration_fixture("v1_vault.json"), k),
        templates_json: migration_fixture("v1_templates.json"),
        tombstones_json: "{\"tombstones\":[]}".into(),
        // an old client writes no `format`
        manifest: serde_json::from_str(r#"{"version":3,"lastModified":5,"deviceId":"old"}"#)
            .unwrap(),
        encrypted_otp: None,
        encrypted_workspaces: None,
    });
    remote
}

#[test]
fn remote_v1_is_migrated_and_uploaded_as_v2() {
    let k = key(&hash_sync_password("s"));
    let remote = v1_remote(&k);
    let (_t, mut v) = vault("pw", "rs");
    perform_sync(&mut remote.clone(), &mut v, &k).unwrap();
    let want = migration_json("v2_vault.json");
    for e in want["entries"].as_array().unwrap() {
        let id = e["__id"].as_str().unwrap();
        assert_eq!(
            &serde_json::to_value(v.entry(id).unwrap()).unwrap(),
            e,
            "{id}"
        );
    }
    let pushed = remote.remote.lock().unwrap().clone().unwrap();
    assert_eq!(pushed.manifest.format, DATA_FORMAT);
    let vault_json: serde_json::Value =
        serde_json::from_str(&dec3(&pushed.encrypted_vault, &k).unwrap()).unwrap();
    assert_eq!(vault_json["format"], DATA_FORMAT);
    assert_eq!(vault_json["entries"][0]["__id"], "e1");
    let templates: serde_json::Value = serde_json::from_str(&pushed.templates_json).unwrap();
    assert_eq!(templates["format"], DATA_FORMAT);
}

#[test]
fn migrated_remote_is_never_a_pure_pull() {
    let k = key(&hash_sync_password("s"));
    let remote = v1_remote(&k);
    let (_t, mut v) = vault("pw", "rs");
    // Local data already equal (ids and timestamps) to the migrated remote.
    let d = paranoid_core::migrate::decode_payload(
        &migration_fixture("v1_vault.json"),
        &migration_fixture("v1_templates.json"),
    )
    .unwrap();
    v.entries = d.entries;
    v.templates = d.templates;
    let pushed = remote.remote.lock().unwrap().clone();
    let (_, payload) = merge_remote(&mut v, pushed, &k).unwrap();
    assert!(
        payload.is_some(),
        "a format 1 remote must be re-uploaded in format 2"
    );
}

#[test]
fn remote_format_3_refused() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let (_ta, mut a) = vault("a", "A");
    a.add_entry(VaultEntry::new("from A"));
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();

    let (_tb, mut b) = vault("b", "B");
    b.add_entry(VaultEntry::new("mine"));
    let local_before = b.entries.clone();
    let tamper = |f: &dyn Fn(&mut SyncPayload)| {
        let mut p = remote.remote.lock().unwrap().clone().unwrap();
        f(&mut p);
        p
    };

    // (1) the manifest says format 3
    let newer = tamper(&|p| p.manifest.format = 3);
    *remote.remote.lock().unwrap() = Some(newer.clone());
    let err = check_for_updates(&mut remote.clone(), &b.manifest).unwrap_err();
    assert_eq!(err.to_string(), FORMAT_TOO_NEW_MESSAGE);
    let err = plan_sync(&b.manifest, Some(&newer.manifest), None).unwrap_err();
    assert_eq!(err.to_string(), FORMAT_TOO_NEW_MESSAGE);
    let err = perform_sync(&mut remote.clone(), &mut b, &k).unwrap_err();
    assert!(matches!(err, paranoid_core::Error::FormatTooNew), "{err:?}");
    assert_eq!(remote.remote.lock().unwrap().as_ref(), Some(&newer)); // nothing uploaded
    assert_eq!(b.entries, local_before);

    // (2) the manifest is format 2 but the vault payload is format 3
    let payload3 = tamper(&|p| {
        p.manifest.format = 2;
        p.encrypted_vault = enc3(r#"{"format":3,"entries":[]}"#, &k);
    });
    *remote.remote.lock().unwrap() = Some(payload3.clone());
    let err = perform_sync(&mut remote.clone(), &mut b, &k).unwrap_err();
    assert_eq!(err.to_string(), FORMAT_TOO_NEW_MESSAGE);
    assert_eq!(remote.remote.lock().unwrap().as_ref(), Some(&payload3));
    assert_eq!(b.entries, local_before);

    // (3) same with the templates payload
    let templates3 = tamper(&|p| {
        p.manifest.format = 2;
        p.templates_json = r#"{"format":3,"templates":[]}"#.into();
    });
    *remote.remote.lock().unwrap() = Some(templates3.clone());
    assert!(perform_sync(&mut remote.clone(), &mut b, &k).is_err());
    assert_eq!(remote.remote.lock().unwrap().as_ref(), Some(&templates3));
    assert_eq!(b.entries, local_before);
}

#[test]
fn entries_tie_break_on_equal_updated() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let f = migration_json("tiebreak.json");
    let ea: VaultEntry = serde_json::from_value(f["a"].clone()).unwrap();
    let eb: VaultEntry = serde_json::from_value(f["b"].clone()).unwrap();
    let winner = if f["winner"] == "a" { &ea } else { &eb };
    let (_ta, mut a) = vault("a", "A");
    let (_tb, mut b) = vault("b", "B");
    a.entries.push(ea.clone());
    b.entries.push(eb.clone());
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    assert_eq!(a.entry("t1").unwrap(), winner);
    assert_eq!(b.entry("t1").unwrap(), winner);
}

/// The loser pushes first, then the winner syncs (its local copy wins the
/// tie, so it must upload), then the loser syncs again: both converge.
#[test]
fn entries_tie_break_converges_when_the_local_copy_wins() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let f = migration_json("tiebreak.json");
    let ea: VaultEntry = serde_json::from_value(f["a"].clone()).unwrap();
    let eb: VaultEntry = serde_json::from_value(f["b"].clone()).unwrap();
    let (win, lose) = if f["winner"] == "a" {
        (ea, eb)
    } else {
        (eb, ea)
    };
    let (_tw, mut winner) = vault("w", "W");
    let (_tl, mut loser) = vault("l", "L");
    winner.entries.push(win.clone());
    loser.entries.push(lose.clone());
    perform_sync(&mut remote.clone(), &mut loser, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut winner, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut loser, &k).unwrap();
    assert_eq!(winner.entry("t1").unwrap(), &win);
    assert_eq!(
        loser.entry("t1").unwrap(),
        &win,
        "loser converges to winner"
    );
}

#[test]
fn manifest_format_defaults_to_one_and_is_written() {
    let old: SyncManifest = serde_json::from_str(r#"{"version":1}"#).unwrap();
    assert_eq!(old.format, 1);
    let mut m = SyncManifest::default();
    m.bump("dev");
    assert_eq!(m.format, DATA_FORMAT);
    assert!(serde_json::to_string(&m).unwrap().contains("\"format\":2"));
}

/// Remote whose upload breaks after the data files, before the manifest: what
/// a dropped connection or a killed app leaves on Drive.
struct CutUpload(MemoryBackend);

impl SyncBackend for CutUpload {
    fn name(&self) -> &str {
        "CutUpload"
    }
    fn is_authenticated(&self) -> bool {
        true
    }
    fn fetch_remote_manifest(&mut self) -> paranoid_core::Result<Option<SyncManifest>> {
        self.0.fetch_remote_manifest()
    }
    fn fetch_remote_data(&mut self) -> paranoid_core::Result<Option<SyncPayload>> {
        self.0.fetch_remote_data()
    }
    fn upload_data(&mut self, p: &SyncPayload) -> paranoid_core::Result<()> {
        let mut remote = self.0.remote.lock().unwrap();
        let manifest = remote.as_ref().unwrap().manifest.clone();
        *remote = Some(SyncPayload {
            manifest,
            ..p.clone()
        });
        Err(paranoid_core::Error::Network("connection reset".into()))
    }
    fn test_connection(&mut self) -> paranoid_core::Result<bool> {
        Ok(true)
    }
    fn disconnect(&mut self) -> paranoid_core::Result<()> {
        Ok(())
    }
}

#[test]
fn interrupted_upload_is_completed_after_a_restart() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let (ta, mut a) = vault("a", "A");
    let (_tb, mut phone) = vault("b", "B");
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut phone, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    assert_eq!(a.manifest, phone.manifest);

    a.add_entry(VaultEntry::new("new key"));
    a.save().unwrap();
    assert!(perform_sync(&mut CutUpload(remote.clone()), &mut a, &k).is_err());
    drop(a);

    // The remote vault already equals the local one, but its manifest is old:
    // the phone would never notice. The next sync must publish a new manifest.
    let mut a = Vault::unlock(ta.path(), "a", "A").unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    assert_eq!(
        check_for_updates(&mut remote.clone(), &phone.manifest).unwrap(),
        SyncCheckResult::RemoteNewer
    );
    perform_sync(&mut remote.clone(), &mut phone, &k).unwrap();
    assert!(phone.entries.iter().any(|e| e.title == "new key"));
}
