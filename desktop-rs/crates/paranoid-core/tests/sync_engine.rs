mod common;
use common::*;
use paranoid_core::crypto::*;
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
    a.add_entry(VaultEntry::new("from A", "website"));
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
    let id = a.add_entry(VaultEntry::new("doomed", "website"));
    let keep = a.add_entry(VaultEntry::new("keep", "website"));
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
    let mut again = VaultEntry::new("back", "website");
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
    let mut e = VaultEntry::new("x", "website");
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
    a.add_entry(VaultEntry::new("secret", "website"));
    perform_sync(
        &mut remote.clone(),
        &mut a,
        &key(&hash_sync_password("right")),
    )
    .unwrap();

    let (_tb, mut b) = vault("b", "B");
    b.add_entry(VaultEntry::new("mine", "website"));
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
    assert!(pushed.templates_json.starts_with("{\"templates\""));
}

#[test]
fn merge_ties_prefer_local_and_tombstones_are_deduped() {
    let mk = |t: &str, ts| {
        let mut e = VaultEntry::new(t, "x");
        e.id = "same".into();
        e.last_modified = ts;
        e
    };
    let m = merge_by_timestamp(
        &[mk("local", 5)],
        &[mk("remote", 5)],
        |e| &e.id,
        |e| e.last_modified,
        TombstoneType::Entry,
        &[],
    );
    assert_eq!(m[0].title, "local");
    let m = merge_by_timestamp(
        &[mk("local", 4)],
        &[mk("remote", 5)],
        |e| &e.id,
        |e| e.last_modified,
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
        |e| e.last_modified,
        TombstoneType::Entry,
        &[t(6)],
    );
    assert!(dead.is_empty());
    let alive = merge_by_timestamp(
        &[mk("l", 7)],
        &[],
        |e| &e.id,
        |e| e.last_modified,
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
    };
    let local = m(5, 50, "A");
    // no remote yet → push
    assert_eq!(plan_sync(&local, None, None), SyncPlan::PushOnly);
    // same version → nothing to do
    assert_eq!(
        plan_sync(&local, Some(&local.clone()), None),
        SyncPlan::UpToDate
    );
    // remote unchanged since the last sync → push without downloading
    let base = m(4, 40, "A");
    assert_eq!(
        plan_sync(&local, Some(&base), Some(&base)),
        SyncPlan::PushOnly
    );
    // remote written by someone else (or unknown base after a restart) → merge
    let other = m(4, 45, "B");
    assert_eq!(
        plan_sync(&local, Some(&other), Some(&base)),
        SyncPlan::Merge
    );
    assert_eq!(plan_sync(&local, Some(&base), None), SyncPlan::Merge);
}

#[test]
fn pure_pull_adopts_the_remote_manifest_without_uploading() {
    let k = key(&hash_sync_password("s"));
    let remote = MemoryBackend::new();
    let (_ta, mut a) = vault("a", "A");
    let (_tb, mut b) = vault("b", "B");
    a.add_entry(VaultEntry::new("from A", "website"));
    a.add_otp(OtpEntry::new("otp-a", "JBSWY3DPEHPK3PXP"));
    a.create_workspace("Work").unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    // First contact: B uploads its own built-in templates, A picks them up.
    perform_sync(&mut remote.clone(), &mut b, &k).unwrap();
    perform_sync(&mut remote.clone(), &mut a, &k).unwrap();
    std::thread::sleep(std::time::Duration::from_millis(5));
    a.add_entry(VaultEntry::new("from A", "website"));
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
    b.add_entry(VaultEntry::new("from B", "website"));
    let (_, payload) = merge_remote(&mut b, Some(pushed), &k).unwrap();
    assert!(payload.is_some());
}
