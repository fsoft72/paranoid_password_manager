//! Background sync worker. Network I/O happens without holding the vault lock;
//! the lock is taken only for the (CPU-bound) merge + save phase.

use super::{
    build_payload, merge_remote, plan_sync, SchedAction, Scheduler, SyncBackend, SyncOutcome,
    SyncPayload, SyncPlan, SyncStatus, Timing,
};
use crate::crypto::{dec3, KeyMaterial};
use crate::migrate::DATA_FORMAT;
use crate::model::{now_ms, SyncManifest};
use crate::store::Vault;
use crate::Error;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc::{channel, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

/// Shown when the remote would be replaced with a vault that has no entries.
pub const EMPTY_VAULT_REPLACE_REFUSED: &str = "Drive data was not replaced: this vault is empty. \
Set the sync password used to write it, or add data first";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncCommand {
    /// Local data changed (debounced auto-push).
    LocalChange,
    /// "Sync now" from the UI.
    ForceSync,
    /// Window regained focus.
    Resumed,
    Stop,
}

#[derive(Debug, Clone, Default)]
pub struct SyncState {
    pub status: SyncStatus,
    pub message: String,
    pub last_outcome: Option<SyncOutcome>,
    /// Incremented every time a sync finished successfully (UI can refresh on change).
    pub revision: u64,
    /// Full text of the last failure; stays until a sync succeeds.
    pub last_error: Option<String>,
    /// When local and remote were last confirmed equal (ms since epoch).
    pub last_success_ms: Option<i64>,
    /// Number of `ForceSync` commands whose sync has ended, well or badly.
    pub manual_done: u64,
}

/// True while a sync worker has changes to push, or is checking or transferring data. Process-wide
/// (there is one sync at a time) so that quitting can wait for it without
/// access to the session.
static SYNC_BUSY: AtomicBool = AtomicBool::new(false);

/// Change / force commands sent but not handled by a worker yet.
static QUEUED: AtomicUsize = AtomicUsize::new(0);

/// Whether a sync is in progress or about to start; quitting should wait while true.
pub fn sync_busy() -> bool {
    QUEUED.load(Ordering::SeqCst) > 0 || SYNC_BUSY.load(Ordering::SeqCst)
}

/// Commands that lead to a sync, counted in [`QUEUED`].
fn starts_sync(cmd: SyncCommand) -> bool {
    matches!(cmd, SyncCommand::LocalChange | SyncCommand::ForceSync)
}

pub struct SyncRuntime {
    tx: Sender<SyncCommand>,
    state: Arc<Mutex<SyncState>>,
    join: Option<JoinHandle<()>>,
}

impl SyncRuntime {
    pub fn start(
        vault: Arc<Mutex<Vault>>,
        backend: Box<dyn SyncBackend>,
        sync_key: KeyMaterial,
        timing: Timing,
        on_change: Arc<dyn Fn() + Send + Sync>,
    ) -> Self {
        Self::start_inner(vault, backend, sync_key, timing, on_change, None)
    }

    /// Like [`SyncRuntime::start`], but the first sync replaces the remote with
    /// local data (the sync password changed, so the remote is under an old key).
    /// `on_replaced` runs once the upload succeeded; until then the replacement is retried.
    pub fn start_replacing_remote(
        vault: Arc<Mutex<Vault>>,
        backend: Box<dyn SyncBackend>,
        sync_key: KeyMaterial,
        timing: Timing,
        on_change: Arc<dyn Fn() + Send + Sync>,
        on_replaced: Arc<dyn Fn() + Send + Sync>,
    ) -> Self {
        Self::start_inner(
            vault,
            backend,
            sync_key,
            timing,
            on_change,
            Some(on_replaced),
        )
    }

    fn start_inner(
        vault: Arc<Mutex<Vault>>,
        backend: Box<dyn SyncBackend>,
        sync_key: KeyMaterial,
        timing: Timing,
        on_change: Arc<dyn Fn() + Send + Sync>,
        on_replaced: Option<Arc<dyn Fn() + Send + Sync>>,
    ) -> Self {
        let (tx, rx) = channel();
        let state = Arc::new(Mutex::new(SyncState::default()));
        let st = state.clone();
        let join = std::thread::Builder::new()
            .name("paranoid-sync".into())
            .spawn(move || {
                Worker {
                    vault,
                    backend,
                    key: sync_key,
                    state: st,
                    on_change,
                    on_replaced,
                    sched: Scheduler::with_timing(timing),
                    t0: Instant::now(),
                    clear_at: None,
                    base: None,
                    manual_pending: 0,
                }
                .run(rx)
            })
            .expect("spawn sync worker");
        Self {
            tx,
            state,
            join: Some(join),
        }
    }

    pub fn send(&self, cmd: SyncCommand) {
        let counted = starts_sync(cmd);
        if counted {
            QUEUED.fetch_add(1, Ordering::SeqCst);
        }
        if self.tx.send(cmd).is_err() && counted {
            QUEUED.fetch_sub(1, Ordering::SeqCst); // the worker is gone
        }
    }

    pub fn state(&self) -> SyncState {
        self.state.lock().unwrap().clone()
    }

    /// Stops the worker and waits for it to finish the current operation.
    pub fn stop(mut self) {
        let _ = self.tx.send(SyncCommand::Stop);
        if let Some(j) = self.join.take() {
            let _ = j.join();
        }
    }
}

impl Drop for SyncRuntime {
    fn drop(&mut self) {
        let _ = self.tx.send(SyncCommand::Stop);
    }
}

struct Worker {
    vault: Arc<Mutex<Vault>>,
    backend: Box<dyn SyncBackend>,
    key: KeyMaterial,
    state: Arc<Mutex<SyncState>>,
    on_change: Arc<dyn Fn() + Send + Sync>,
    /// Set while the remote must still be replaced with local data.
    on_replaced: Option<Arc<dyn Fn() + Send + Sync>>,
    sched: Scheduler,
    t0: Instant,
    clear_at: Option<u64>,
    /// Remote manifest this device last synced with (see [`plan_sync`]).
    base: Option<SyncManifest>,
    /// `ForceSync` commands received and not answered yet.
    manual_pending: u64,
}

impl Worker {
    fn now(&self) -> u64 {
        self.t0.elapsed().as_millis() as u64
    }

    fn set(&self, status: SyncStatus, msg: &str) {
        let mut s = self.state.lock().unwrap();
        s.status = status;
        s.message = msg.to_string();
        drop(s);
        SYNC_BUSY.store(
            matches!(
                status,
                SyncStatus::Checking | SyncStatus::Syncing | SyncStatus::PendingPush
            ),
            Ordering::SeqCst,
        );
        (self.on_change)();
    }

    fn run(mut self, rx: std::sync::mpsc::Receiver<SyncCommand>) {
        let now = self.now();
        self.sched.start(now);
        loop {
            let now = self.now();
            let wait = self
                .sched
                .next_due()
                .map(|d| d.saturating_sub(now))
                .unwrap_or(200)
                .clamp(5, 200);
            let received = rx.recv_timeout(Duration::from_millis(wait));
            match received {
                Ok(SyncCommand::Stop) | Err(RecvTimeoutError::Disconnected) => break,
                Ok(SyncCommand::LocalChange) => {
                    let n = self.now();
                    self.sched.notify_local_change(n);
                    self.set(SyncStatus::PendingPush, "");
                }
                Ok(SyncCommand::ForceSync) => {
                    let n = self.now();
                    self.sched.force_sync(n);
                    self.manual_pending += 1;
                }
                Ok(SyncCommand::Resumed) => {
                    let n = self.now();
                    self.sched.on_app_resumed(n);
                }
                Err(RecvTimeoutError::Timeout) => {}
            }
            loop {
                let n = self.now();
                let Some(action) = self.sched.poll(n) else {
                    break;
                };
                self.execute(action);
            }
            // Only now: the status already tells whether there is work left.
            if received.is_ok_and(starts_sync) {
                QUEUED.fetch_sub(1, Ordering::SeqCst);
            }
            if self.clear_at.is_some_and(|t| self.now() >= t) {
                self.clear_at = None;
                let cur = self.state.lock().unwrap().status;
                // Errors are never cleared: only a successful sync may say "up to date".
                if cur == SyncStatus::Synced {
                    self.set(SyncStatus::Idle, "");
                }
            }
        }
        let unread = rx.try_iter().filter(|c| starts_sync(*c)).count();
        QUEUED.fetch_sub(unread, Ordering::SeqCst);
        SYNC_BUSY.store(false, Ordering::SeqCst);
    }

    /// Records the result of a cycle for the UI and answers the manual requests.
    fn record(&mut self, error: Option<String>) {
        let mut s = self.state.lock().unwrap();
        if error.is_none() {
            s.last_success_ms = Some(now_ms());
        }
        s.last_error = error;
        s.manual_done += self.manual_pending;
        self.manual_pending = 0;
    }

    /// Uploads `payload` (network, no lock held). The marker on disk stays when
    /// the upload fails, so the next cycle merges and uploads again.
    fn upload(&mut self, payload: SyncPayload) -> crate::Result<()> {
        self.vault.lock().unwrap().begin_upload()?;
        self.backend.upload_data(&payload)?;
        self.vault.lock().unwrap().finish_upload()?;
        self.base = Some(payload.manifest);
        Ok(())
    }

    fn execute(&mut self, action: SchedAction) {
        let result = self.run_action(action);
        let n = self.now();
        self.record(result.as_ref().err().map(|e| e.to_string()));
        match result {
            Ok(Some(outcome)) => {
                self.sched.finish_ok(n);
                {
                    let mut s = self.state.lock().unwrap();
                    s.last_outcome = Some(outcome);
                    s.revision += 1;
                }
                self.set(SyncStatus::Synced, "");
                self.clear_at = Some(n + 3_000);
            }
            Ok(None) => {
                self.sched.finish_ok(n);
                self.set(SyncStatus::Idle, "");
            }
            Err(Error::Network(_)) => {
                self.sched.finish_err(n, true);
                self.set(SyncStatus::Offline, "No network connection");
            }
            Err(e) => {
                self.sched.finish_err(n, false);
                self.set(SyncStatus::Error, &e.to_string());
            }
        }
    }

    /// `Ok(None)` = nothing to do (already up to date).
    ///
    /// Every cycle starts from the remote manifest only (one small download);
    /// the full remote data is downloaded only when another device wrote it,
    /// and uploaded only when the remote is missing something local.
    fn run_action(&mut self, action: SchedAction) -> crate::Result<Option<SyncOutcome>> {
        if let Some(done) = self.on_replaced.clone() {
            self.set(SyncStatus::Syncing, "");
            // A remote readable with the current key is not stale: replacing it
            // would discard data, so it is merged by the normal cycle below.
            let remote = self.backend.fetch_remote_data()?; // network, no lock held
                                                            // Never replace data written by a newer version of the app.
            if remote
                .as_ref()
                .is_some_and(|r| r.manifest.format > DATA_FORMAT)
            {
                return Err(Error::FormatTooNew);
            }
            let readable = remote
                .as_ref()
                .is_some_and(|r| dec3(&r.encrypted_vault, &self.key).is_ok());
            if !readable {
                // Never wipe existing remote data with a vault that has nothing to give.
                let local_empty = {
                    let v = self.vault.lock().unwrap();
                    v.entries.is_empty() && v.otp.is_empty()
                };
                if remote.is_some() && local_empty {
                    return Err(Error::Sync(EMPTY_VAULT_REPLACE_REFUSED.into()));
                }
                let payload = build_payload(&self.vault.lock().unwrap(), &self.key)?;
                self.upload(payload)?;
                self.on_replaced = None;
                done();
                return Ok(Some(SyncOutcome::default()));
            }
            self.on_replaced = None;
            done();
        }
        if action == SchedAction::CheckAndSync {
            self.set(SyncStatus::Checking, "");
        }
        let remote = self.backend.fetch_remote_manifest()?; // network, no lock held
        let (local, interrupted) = {
            let v = self.vault.lock().unwrap();
            (v.manifest.clone(), v.upload_interrupted())
        };
        let mut plan = plan_sync(&local, remote.as_ref(), self.base.as_ref())?;
        // The remote files may not belong to the remote manifest: look at them.
        if interrupted && remote.is_some() {
            plan = SyncPlan::Merge;
        }
        match plan {
            SyncPlan::UpToDate => {
                self.base = remote;
                Ok(None)
            }
            SyncPlan::PushOnly => {
                self.set(SyncStatus::Syncing, "");
                let payload = build_payload(&self.vault.lock().unwrap(), &self.key)?;
                self.upload(payload)?;
                Ok(Some(SyncOutcome {
                    first_sync: remote.is_none(),
                    ..Default::default()
                }))
            }
            SyncPlan::Merge => {
                self.set(SyncStatus::Syncing, "");
                let remote = self.backend.fetch_remote_data()?; // network, no lock held
                let (outcome, payload) = {
                    let mut v = self.vault.lock().unwrap();
                    merge_remote(&mut v, remote, &self.key)?
                };
                // Without an upload the vault adopted the remote manifest.
                match payload {
                    Some(p) => self.upload(p)?,
                    None => self.base = Some(self.vault.lock().unwrap().manifest.clone()),
                }
                Ok(Some(outcome))
            }
        }
    }
}
