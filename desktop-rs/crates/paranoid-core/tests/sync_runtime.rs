use paranoid_core::crypto::*;
use paranoid_core::model::*;
use paranoid_core::store::Vault;
use paranoid_core::sync::*;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

fn fast() -> Timing {
    Timing {
        debounce: 50,
        poll: 300,
        max_retry: 1_000,
        offline_retry: 200,
        resync_delay: 20,
    }
}

fn wait_for(what: &str, mut f: impl FnMut() -> bool) {
    let end = Instant::now() + Duration::from_secs(15);
    while Instant::now() < end {
        if f() {
            return;
        }
        std::thread::sleep(Duration::from_millis(25));
    }
    panic!("timed out waiting for: {what}");
}

#[test]
fn background_workers_converge_and_report_status() {
    let remote = MemoryBackend::new();
    let key = derive_sync_key(&hash_sync_password("s")).unwrap();
    let (ta, tb) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let a = Arc::new(Mutex::new(
        Vault::create_with_iterations(ta.path(), "a", "A", 1000).unwrap(),
    ));
    let b = Arc::new(Mutex::new(
        Vault::create_with_iterations(tb.path(), "b", "B", 1000).unwrap(),
    ));
    let repaints = Arc::new(Mutex::new(0u32));
    let r = repaints.clone();
    let cb: Arc<dyn Fn() + Send + Sync> = Arc::new(move || *r.lock().unwrap() += 1);

    let ra = SyncRuntime::start(
        a.clone(),
        Box::new(remote.clone()),
        key.clone(),
        fast(),
        cb.clone(),
    );
    let rb = SyncRuntime::start(b.clone(), Box::new(remote.clone()), key.clone(), fast(), cb);

    // A creates data and notifies; B picks it up through polling.
    {
        let mut v = a.lock().unwrap();
        v.add_entry(VaultEntry::new("hello from A"));
        v.save().unwrap();
    }
    ra.send(SyncCommand::LocalChange);
    wait_for("B receives entry", || {
        b.lock()
            .unwrap()
            .entries
            .iter()
            .any(|e| e.title == "hello from A")
    });
    assert!(rb.state().revision >= 1);
    assert!(*repaints.lock().unwrap() > 0);

    // B deletes it; A converges.
    {
        let mut v = b.lock().unwrap();
        let id = v.entries[0].id.clone();
        v.delete_entry(&id);
        v.save().unwrap();
    }
    rb.send(SyncCommand::LocalChange);
    wait_for("A sees deletion", || a.lock().unwrap().entries.is_empty());

    ra.stop();
    rb.stop();
}

#[test]
fn offline_then_recovers_and_force_sync_works() {
    let remote = MemoryBackend::new();
    *remote.fail.lock().unwrap() = true;
    let key = derive_sync_key(&hash_sync_password("s")).unwrap();
    let t = tempfile::tempdir().unwrap();
    let v = Arc::new(Mutex::new(
        Vault::create_with_iterations(t.path(), "a", "A", 1000).unwrap(),
    ));
    let rt = SyncRuntime::start(
        v.clone(),
        Box::new(remote.clone()),
        key,
        fast(),
        Arc::new(|| {}),
    );

    wait_for("offline status", || {
        rt.state().status == SyncStatus::Offline
    });
    assert_eq!(rt.state().message, "No network connection");

    *remote.fail.lock().unwrap() = false;
    rt.send(SyncCommand::ForceSync);
    wait_for("recovered", || rt.state().revision >= 1);
    assert!(remote.remote.lock().unwrap().is_some()); // first sync pushed local data
    wait_for("auto-clear to idle", || {
        rt.state().status == SyncStatus::Idle
    });
    rt.stop();
}

#[test]
fn wrong_sync_password_shows_error_without_losing_local_data() {
    let remote = MemoryBackend::new();
    let good = derive_sync_key(&hash_sync_password("good")).unwrap();
    let bad = derive_sync_key(&hash_sync_password("bad")).unwrap();
    let (ta, tb) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let mut a = Vault::create_with_iterations(ta.path(), "a", "A", 1000).unwrap();
    a.add_entry(VaultEntry::new("A data"));
    perform_sync(&mut remote.clone(), &mut a, &good).unwrap();

    let b = Arc::new(Mutex::new(
        Vault::create_with_iterations(tb.path(), "b", "B", 1000).unwrap(),
    ));
    b.lock().unwrap().add_entry(VaultEntry::new("B data"));
    let rt = SyncRuntime::start(b.clone(), Box::new(remote), bad, fast(), Arc::new(|| {}));
    wait_for("error status", || rt.state().status == SyncStatus::Error);
    assert!(rt.state().message.contains("wrong sync password"));
    assert_eq!(b.lock().unwrap().entries.len(), 1);
    rt.stop();
}

#[test]
fn replacing_remote_overwrites_data_under_an_old_sync_password() {
    let remote = MemoryBackend::new();
    let old = derive_sync_key(&hash_sync_password("old")).unwrap();
    let new = derive_sync_key(&hash_sync_password("new")).unwrap();
    let (ta, tb) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let mut a = Vault::create_with_iterations(ta.path(), "a", "A", 1000).unwrap();
    a.add_entry(VaultEntry::new("old remote data"));
    perform_sync(&mut remote.clone(), &mut a, &old).unwrap();

    let b = Arc::new(Mutex::new(
        Vault::create_with_iterations(tb.path(), "b", "B", 1000).unwrap(),
    ));
    b.lock().unwrap().add_entry(VaultEntry::new("B local data"));
    let replaced = Arc::new(Mutex::new(0u32));
    let r = replaced.clone();
    let rt = SyncRuntime::start_replacing_remote(
        b.clone(),
        Box::new(remote.clone()),
        new.clone(),
        fast(),
        Arc::new(|| {}),
        Arc::new(move || *r.lock().unwrap() += 1),
    );
    wait_for("remote replaced", || *replaced.lock().unwrap() == 1);
    wait_for("synced", || rt.state().revision >= 1);

    let payload = remote.remote.lock().unwrap().clone().unwrap();
    let json = dec3(&payload.encrypted_vault, &new).unwrap();
    assert!(json.contains("B local data"));
    assert!(!json.contains("old remote data"));
    assert!(dec3(&payload.encrypted_vault, &old).is_err());
    // The flag callback fires once only; later syncs merge normally.
    assert_eq!(*replaced.lock().unwrap(), 1);
    rt.stop();
}

#[test]
fn replacing_remote_refuses_to_overwrite_it_with_an_empty_vault() {
    let remote = MemoryBackend::new();
    let old = derive_sync_key(&hash_sync_password("old")).unwrap();
    let new = derive_sync_key(&hash_sync_password("new")).unwrap();
    let (ta, tb) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let mut a = Vault::create_with_iterations(ta.path(), "a", "A", 1000).unwrap();
    a.add_entry(VaultEntry::new("old remote data"));
    perform_sync(&mut remote.clone(), &mut a, &old).unwrap();

    let b = Arc::new(Mutex::new(
        Vault::create_with_iterations(tb.path(), "b", "B", 1000).unwrap(),
    ));
    let replaced = Arc::new(Mutex::new(0u32));
    let r = replaced.clone();
    let rt = SyncRuntime::start_replacing_remote(
        b.clone(),
        Box::new(remote.clone()),
        new.clone(),
        fast(),
        Arc::new(|| {}),
        Arc::new(move || *r.lock().unwrap() += 1),
    );
    wait_for("error reported", || rt.state().status == SyncStatus::Error);
    rt.stop();

    let payload = remote.remote.lock().unwrap().clone().unwrap();
    assert!(dec3(&payload.encrypted_vault, &old)
        .unwrap()
        .contains("old remote data"));
    assert_eq!(*replaced.lock().unwrap(), 0, "the flag must stay set");
}

#[test]
fn replacing_remote_merges_when_it_is_already_under_the_new_password() {
    // Another device already uploaded data with the same sync password:
    // replacing it with this (empty) vault would wipe every entry.
    let remote = MemoryBackend::new();
    let key = derive_sync_key(&hash_sync_password("same")).unwrap();
    let (ta, tb) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let mut a = Vault::create_with_iterations(ta.path(), "a", "A", 1000).unwrap();
    a.add_entry(VaultEntry::new("remote data"));
    perform_sync(&mut remote.clone(), &mut a, &key).unwrap();

    let b = Arc::new(Mutex::new(
        Vault::create_with_iterations(tb.path(), "b", "B", 1000).unwrap(),
    ));
    let replaced = Arc::new(Mutex::new(0u32));
    let r = replaced.clone();
    let rt = SyncRuntime::start_replacing_remote(
        b.clone(),
        Box::new(remote.clone()),
        key.clone(),
        fast(),
        Arc::new(|| {}),
        Arc::new(move || *r.lock().unwrap() += 1),
    );
    wait_for("flag cleared", || *replaced.lock().unwrap() == 1);
    wait_for("synced", || rt.state().revision >= 1);
    rt.stop();

    assert_eq!(
        b.lock().unwrap().entries.len(),
        1,
        "remote data must be merged locally"
    );
    let payload = remote.remote.lock().unwrap().clone().unwrap();
    assert!(dec3(&payload.encrypted_vault, &key)
        .unwrap()
        .contains("remote data"));
}

/// Counts the full downloads and uploads that reach the remote.
#[derive(Clone)]
struct Counting {
    inner: MemoryBackend,
    fetches: Arc<Mutex<u32>>,
    uploads: Arc<Mutex<u32>>,
}

impl SyncBackend for Counting {
    fn name(&self) -> &str {
        "Counting"
    }
    fn is_authenticated(&self) -> bool {
        true
    }
    fn fetch_remote_manifest(&mut self) -> paranoid_core::Result<Option<SyncManifest>> {
        self.inner.fetch_remote_manifest()
    }
    fn fetch_remote_data(&mut self) -> paranoid_core::Result<Option<SyncPayload>> {
        *self.fetches.lock().unwrap() += 1;
        self.inner.fetch_remote_data()
    }
    fn upload_data(&mut self, payload: &SyncPayload) -> paranoid_core::Result<()> {
        *self.uploads.lock().unwrap() += 1;
        self.inner.upload_data(payload)
    }
    fn test_connection(&mut self) -> paranoid_core::Result<bool> {
        Ok(true)
    }
    fn disconnect(&mut self) -> paranoid_core::Result<()> {
        Ok(())
    }
}

#[test]
fn startup_pull_does_not_upload_and_later_pushes_do_not_download() {
    let remote = MemoryBackend::new();
    let key = derive_sync_key(&hash_sync_password("s")).unwrap();
    let (ta, tb) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let mut a = Vault::create_with_iterations(ta.path(), "a", "A", 1000).unwrap();
    a.add_entry(VaultEntry::new("from A"));
    perform_sync(&mut remote.clone(), &mut a, &key).unwrap();

    let counting = Counting {
        inner: remote.clone(),
        fetches: Arc::new(Mutex::new(0)),
        uploads: Arc::new(Mutex::new(0)),
    };
    let mut vb = Vault::create_with_iterations(tb.path(), "b", "B", 1000).unwrap();
    // The default templates carry a creation timestamp: copy A's so B holds
    // nothing newer than the remote and the startup pull is a pure pull.
    vb.templates = a.templates.clone();
    let b = Arc::new(Mutex::new(vb));
    let rt = SyncRuntime::start(
        b.clone(),
        Box::new(counting.clone()),
        key,
        fast(),
        Arc::new(|| {}),
    );

    // Startup: B pulls A's data, nothing to send back.
    wait_for("B pulled", || rt.state().revision >= 1);
    assert_eq!(*counting.fetches.lock().unwrap(), 1);
    assert_eq!(*counting.uploads.lock().unwrap(), 0);

    // A local change is pushed without downloading the remote again.
    {
        let mut v = b.lock().unwrap();
        v.add_entry(VaultEntry::new("from B"));
        v.save().unwrap();
    }
    rt.send(SyncCommand::LocalChange);
    wait_for("B pushed", || *counting.uploads.lock().unwrap() == 1);
    assert_eq!(*counting.fetches.lock().unwrap(), 1);
    rt.stop();
}

/// Signed-in backend whose requests are all rejected (e.g. revoked sign-in).
struct Rejecting;

impl SyncBackend for Rejecting {
    fn name(&self) -> &str {
        "Rejecting"
    }
    fn is_authenticated(&self) -> bool {
        true
    }
    fn fetch_remote_manifest(&mut self) -> paranoid_core::Result<Option<SyncManifest>> {
        Err(paranoid_core::Error::Sync("invalid_grant".into()))
    }
    fn fetch_remote_data(&mut self) -> paranoid_core::Result<Option<SyncPayload>> {
        Err(paranoid_core::Error::Sync("invalid_grant".into()))
    }
    fn upload_data(&mut self, _: &SyncPayload) -> paranoid_core::Result<()> {
        Err(paranoid_core::Error::Sync("invalid_grant".into()))
    }
    fn test_connection(&mut self) -> paranoid_core::Result<bool> {
        Ok(false)
    }
    fn disconnect(&mut self) -> paranoid_core::Result<()> {
        Ok(())
    }
}

/// A failed sync used to turn into "Up to date" (idle) after 8 seconds.
#[test]
fn a_failed_sync_never_becomes_up_to_date_by_itself() {
    let key = derive_sync_key(&hash_sync_password("s")).unwrap();
    let t = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(t.path(), "a", "A", 1000).unwrap();
    let timing = Timing {
        poll: 60_000,
        ..fast()
    };
    let rt = SyncRuntime::start(
        Arc::new(Mutex::new(v)),
        Box::new(Rejecting),
        key,
        timing,
        Arc::new(|| {}),
    );
    wait_for("error status", || rt.state().status == SyncStatus::Error);
    std::thread::sleep(Duration::from_millis(9_000));
    let s = rt.state();
    assert_eq!(s.status, SyncStatus::Error);
    assert!(s.last_error.unwrap().contains("invalid_grant"));
    assert_eq!(s.last_success_ms, None);
    rt.stop();
}

#[test]
fn every_manual_sync_is_answered_and_success_clears_the_error() {
    let remote = MemoryBackend::new();
    *remote.fail.lock().unwrap() = true;
    let key = derive_sync_key(&hash_sync_password("s")).unwrap();
    let t = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(t.path(), "a", "A", 1000).unwrap();
    let rt = SyncRuntime::start(
        Arc::new(Mutex::new(v)),
        Box::new(remote.clone()),
        key,
        fast(),
        Arc::new(|| {}),
    );
    rt.send(SyncCommand::ForceSync);
    wait_for("failed manual sync", || rt.state().manual_done == 1);
    assert!(rt.state().last_error.unwrap().contains("network down"));

    *remote.fail.lock().unwrap() = false;
    rt.send(SyncCommand::ForceSync);
    wait_for("successful manual sync", || rt.state().manual_done == 2);
    let s = rt.state();
    assert_eq!(s.last_error, None);
    assert!(s.last_success_ms.is_some());
    rt.stop();
}
