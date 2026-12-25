//! An unlocked vault session: shared vault handle, debounced saving and the sync worker.

use paranoid_core::crypto::KeyMaterial;
use paranoid_core::settings::*;
use paranoid_core::store::Vault;
use paranoid_core::sync::{sync_key_for, SyncBackend, SyncCommand, SyncRuntime, SyncState, Timing};
use paranoid_core::Result;
use paranoid_gdrive::{hint_for, GoogleDriveBackend};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};

pub const SAVE_DEBOUNCE: Duration = Duration::from_millis(500);

/// Client id/secret compiled into the binary (CI secrets); the user can override them in Settings.
pub const BUILTIN_GOOGLE_CLIENT_ID: &str = match option_env!("PARANOID_GOOGLE_CLIENT_ID") {
    Some(v) => v,
    None => "",
};
pub const BUILTIN_GOOGLE_CLIENT_SECRET: &str = match option_env!("PARANOID_GOOGLE_CLIENT_SECRET") {
    Some(v) => v,
    None => "",
};

/// Shown when sync is enabled but no Google credentials can be read.
const NOT_SIGNED_IN: &str = "Sync is NOT running: not signed in to Google Drive (or the system \
keyring is locked). Sign in again in Settings > Sync";
const NO_SYNC_PASSWORD: &str =
    "Sync is NOT running: set the sync password in Settings > Sync to resume";

/// Short text for a sync error: the suggested fix when it is known, otherwise
/// the error itself, shortened (Google answers with long JSON bodies).
pub fn sync_error_text(error: &str) -> String {
    const MAX_CHARS: usize = 200;
    if let Some(hint) = hint_for(error) {
        return hint;
    }
    if error.chars().count() <= MAX_CHARS {
        return error.to_string();
    }
    let short: String = error.chars().take(MAX_CHARS).collect();
    format!("{short}...")
}

/// Something the user must be told about the background sync.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SyncNotice {
    Done,
    Failed(String),
}

/// Turns the sync state, read at every frame, into notices shown once: the
/// result of every manual sync, and the first failure of a series.
#[derive(Debug, Default)]
pub struct SyncWatch {
    manual_done: u64,
    failing: bool,
}

impl SyncWatch {
    pub fn update(&mut self, s: &SyncState) -> Option<SyncNotice> {
        let manual = s.manual_done > self.manual_done;
        // Assigned also when lower: a restarted worker counts from zero.
        self.manual_done = s.manual_done;
        let was_failing = std::mem::replace(&mut self.failing, s.last_error.is_some());
        match &s.last_error {
            Some(e) if manual || !was_failing => Some(SyncNotice::Failed(sync_error_text(e))),
            None if manual => Some(SyncNotice::Done),
            _ => None,
        }
    }
}

pub struct Session {
    vault: Arc<Mutex<Vault>>,
    pub secrets: Arc<dyn SecretStore>,
    sync: Option<SyncRuntime>,
    dirty_since: Option<Instant>,
    /// Why sync is enabled but not running.
    sync_problem: Option<String>,
}

impl Session {
    pub fn new(vault: Vault, secrets: Arc<dyn SecretStore>) -> Self {
        Self {
            vault: Arc::new(Mutex::new(vault)),
            secrets,
            sync: None,
            dirty_since: None,
            sync_problem: None,
        }
    }

    pub fn vault(&self) -> MutexGuard<'_, Vault> {
        self.vault.lock().unwrap()
    }

    /// Schedules a save 500 ms after the last change (coalesces bursts of edits).
    pub fn mark_dirty(&mut self) {
        self.dirty_since = Some(Instant::now());
    }

    /// Call every frame; saves when the debounce elapsed. Returns true if a save happened.
    pub fn flush_if_due(&mut self) -> Result<bool> {
        match self.dirty_since {
            Some(t) if t.elapsed() >= SAVE_DEBOUNCE => self.flush().map(|_| true),
            _ => Ok(false),
        }
    }

    /// Saves immediately and tells the sync worker that local data changed.
    pub fn flush(&mut self) -> Result<()> {
        if self.dirty_since.take().is_none() {
            return Ok(());
        }
        self.vault().save()?;
        if let Some(s) = &self.sync {
            s.send(SyncCommand::LocalChange);
        }
        Ok(())
    }

    /// Re-encrypts the vault under a new master password and tells the sync
    /// worker (the remote is encrypted with the independent sync key).
    ///
    /// The file secret store (`secrets.enc`: sync password, Drive tokens) is
    /// encrypted with the vault key, so it is re-encrypted too; if that fails
    /// the vault goes back to the old password, otherwise the secrets would be
    /// unreadable at the next unlock.
    pub fn change_master_password(&mut self, old: &str, new: &str) -> Result<()> {
        self.vault().change_password(old, new)?;
        let new_key = self.vault().key().clone();
        if let Err(e) = self.secrets.rekey(&new_key) {
            self.vault().change_password(new, old)?;
            return Err(e);
        }
        self.dirty_since = None;
        if let Some(s) = &self.sync {
            s.send(SyncCommand::LocalChange);
        }
        Ok(())
    }

    /// Time until a pending save is due (for repaint scheduling).
    pub fn save_due_in(&self) -> Option<Duration> {
        self.dirty_since
            .map(|t| SAVE_DEBOUNCE.saturating_sub(t.elapsed()))
    }

    // ---- sync --------------------------------------------------------------

    pub fn sync_state(&self) -> Option<SyncState> {
        self.sync.as_ref().map(|s| s.state())
    }

    #[cfg(test)]
    pub fn sync_active(&self) -> bool {
        self.sync.is_some()
    }

    /// Why sync is enabled but not running, if that is the case.
    pub fn sync_problem(&self) -> Option<&str> {
        self.sync_problem.as_deref()
    }

    /// Saves pending edits and starts a sync right away. The result is
    /// reported through [`SyncState::manual_done`].
    pub fn sync_now(&mut self) -> Result<()> {
        self.flush()?;
        self.sync_send(SyncCommand::ForceSync);
        Ok(())
    }

    pub fn sync_send(&self, cmd: SyncCommand) {
        if let Some(s) = &self.sync {
            s.send(cmd);
        }
    }

    /// Starts the background worker with an arbitrary backend (tests).
    #[cfg(test)]
    pub fn start_sync_with(
        &mut self,
        backend: Box<dyn SyncBackend>,
        key: KeyMaterial,
        timing: Timing,
        on_change: Arc<dyn Fn() + Send + Sync>,
    ) {
        self.start_sync_runtime(backend, key, timing, on_change, false);
    }

    /// Starts the worker; with `replace_remote` the first sync replaces the remote
    /// with local data and then deletes the [`SECRET_SYNC_REPLACE_REMOTE`] flag.
    pub fn start_sync_runtime(
        &mut self,
        backend: Box<dyn SyncBackend>,
        key: KeyMaterial,
        timing: Timing,
        on_change: Arc<dyn Fn() + Send + Sync>,
        replace_remote: bool,
    ) {
        self.stop_sync();
        let vault = self.vault.clone();
        self.sync = Some(if replace_remote {
            let secrets = self.secrets.clone();
            let on_replaced: Arc<dyn Fn() + Send + Sync> = Arc::new(move || {
                let _ = secrets.delete(SECRET_SYNC_REPLACE_REMOTE);
            });
            SyncRuntime::start_replacing_remote(vault, backend, key, timing, on_change, on_replaced)
        } else {
            SyncRuntime::start(vault, backend, key, timing, on_change)
        });
    }

    /// Stores the hash of `password` as the sync password.
    ///
    /// Replacing a previously stored, different password marks the remote for
    /// replacement (it is encrypted with the previous key and cannot be merged).
    /// The first password on this device never does: the remote may already hold
    /// another device's data under it, and must be merged. Saving the same
    /// password again changes nothing.
    pub fn set_sync_password(&self, password: &str) -> Result<()> {
        let hash = paranoid_core::crypto::hash_sync_password(password);
        let previous = self.secrets.get(SECRET_SYNC_PASSWORD)?;
        let changed = previous
            .as_deref()
            .is_some_and(|p| !p.is_empty() && p != hash);
        self.secrets.set(SECRET_SYNC_PASSWORD, &hash)?;
        if changed {
            self.secrets.set(SECRET_SYNC_REPLACE_REMOTE, "true")?;
        }
        Ok(())
    }

    /// Builds the Drive backend from settings + secrets and starts syncing.
    /// Does nothing when sync is disabled. When it is enabled but cannot start
    /// (not signed in, no sync password, unreadable secrets) the reason is kept
    /// in [`Session::sync_problem`], so the UI never shows it as working.
    pub fn start_sync(
        &mut self,
        settings: &Settings,
        on_change: Arc<dyn Fn() + Send + Sync>,
    ) -> Result<bool> {
        self.sync_problem = None;
        let started = self.try_start_sync(settings, on_change);
        if let Err(e) = &started {
            self.sync_problem = Some(format!("Sync is NOT running: {e}"));
        }
        started
    }

    fn try_start_sync(
        &mut self,
        settings: &Settings,
        on_change: Arc<dyn Fn() + Send + Sync>,
    ) -> Result<bool> {
        if !settings.sync_enabled {
            return Ok(false);
        }
        let backend = build_drive_backend(settings, self.secrets.clone());
        if !paranoid_core::sync::SyncBackend::is_authenticated(&backend) {
            self.sync_problem = Some(NOT_SIGNED_IN.into());
            return Ok(false);
        }
        let hash = self.secrets.get(SECRET_SYNC_PASSWORD)?;
        if hash.as_deref().is_none_or(str::is_empty) {
            self.sync_problem = Some(NO_SYNC_PASSWORD.into());
            return Ok(false);
        }
        let key = sync_key_for(hash.as_deref())?;
        let replace_remote =
            self.secrets.get(SECRET_SYNC_REPLACE_REMOTE)?.as_deref() == Some("true");
        self.start_sync_runtime(
            Box::new(backend),
            key,
            Timing::default(),
            on_change,
            replace_remote,
        );
        Ok(true)
    }

    pub fn stop_sync(&mut self) {
        self.sync_problem = None;
        if let Some(s) = self.sync.take() {
            s.stop();
        }
    }

    /// Locks: flushes pending edits, stops sync and drops the vault (key material is zeroized on drop).
    pub fn lock(mut self) -> Result<()> {
        self.dirty_since = Some(Instant::now());
        let r = self.flush();
        self.stop_sync();
        r
    }
}

/// Effective Google OAuth client: user override from secrets, else the built-in one.
pub fn google_client(secrets: &dyn SecretStore) -> (String, String) {
    let id = secrets
        .get(SECRET_GOOGLE_CLIENT_ID)
        .ok()
        .flatten()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| BUILTIN_GOOGLE_CLIENT_ID.to_string());
    let secret = secrets
        .get(SECRET_GOOGLE_CLIENT_SECRET)
        .ok()
        .flatten()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| BUILTIN_GOOGLE_CLIENT_SECRET.to_string());
    (id, secret)
}

pub fn build_drive_backend(
    settings: &Settings,
    secrets: Arc<dyn SecretStore>,
) -> GoogleDriveBackend {
    let (id, secret) = google_client(secrets.as_ref());
    GoogleDriveBackend::new(&id, &secret, &settings.sync_remote_path, secrets)
}

#[cfg(test)]
mod tests {
    use super::*;
    use paranoid_core::crypto::{derive_sync_key, hash_sync_password};
    use paranoid_core::model::VaultEntry;
    use paranoid_core::sync::MemoryBackend;

    fn session(dir: &std::path::Path) -> Session {
        let v = Vault::create_with_iterations(dir, "pw", "dev", 1000).unwrap();
        Session::new(v, Arc::new(MemorySecrets::default()))
    }

    #[test]
    fn autosave_is_debounced_and_flush_persists() {
        let tmp = tempfile::tempdir().unwrap();
        let mut s = session(tmp.path());
        s.vault().add_entry(VaultEntry::new("A"));
        s.mark_dirty();
        assert!(
            !s.flush_if_due().unwrap(),
            "must not save before the debounce elapsed"
        );
        assert!(s.save_due_in().is_some());
        std::thread::sleep(SAVE_DEBOUNCE + Duration::from_millis(50));
        assert!(s.flush_if_due().unwrap());
        assert!(s.save_due_in().is_none());
        assert!(!s.flush_if_due().unwrap(), "nothing left to save");
        let v = Vault::unlock(tmp.path(), "pw", "dev").unwrap();
        assert_eq!(v.entries[0].title, "A");
    }

    #[test]
    fn lock_saves_pending_edits_and_stops_sync() {
        let tmp = tempfile::tempdir().unwrap();
        let mut s = session(tmp.path());
        let remote = MemoryBackend::new();
        let key = derive_sync_key(&hash_sync_password("s")).unwrap();
        s.start_sync_with(
            Box::new(remote.clone()),
            key,
            Timing {
                debounce: 30,
                poll: 200,
                max_retry: 500,
                offline_retry: 100,
                resync_delay: 10,
            },
            Arc::new(|| {}),
        );
        assert!(s.sync_active());
        s.vault().add_entry(VaultEntry::new("pending"));
        s.mark_dirty();
        s.lock().unwrap(); // flushes immediately
        let v = Vault::unlock(tmp.path(), "pw", "dev").unwrap();
        assert_eq!(v.entries[0].title, "pending");
    }

    #[test]
    fn local_changes_reach_the_remote_through_the_worker() {
        let tmp = tempfile::tempdir().unwrap();
        let mut s = session(tmp.path());
        let remote = MemoryBackend::new();
        let key = derive_sync_key(&hash_sync_password("s")).unwrap();
        s.start_sync_with(
            Box::new(remote.clone()),
            key.clone(),
            Timing {
                debounce: 30,
                poll: 150,
                max_retry: 500,
                offline_retry: 100,
                resync_delay: 10,
            },
            Arc::new(|| {}),
        );
        s.vault().add_entry(VaultEntry::new("synced"));
        s.mark_dirty();
        s.flush().unwrap();
        let end = Instant::now() + Duration::from_secs(10);
        loop {
            if let Some(p) = remote.remote.lock().unwrap().clone() {
                if paranoid_core::crypto::dec3(&p.encrypted_vault, &key)
                    .unwrap()
                    .contains("synced")
                {
                    break;
                }
            }
            assert!(Instant::now() < end, "entry never reached the remote");
            std::thread::sleep(Duration::from_millis(30));
        }
        s.stop_sync();
        assert!(!s.sync_active());
    }

    #[test]
    fn google_client_prefers_user_override() {
        let secrets = MemorySecrets::default();
        assert_eq!(
            google_client(&secrets),
            (
                BUILTIN_GOOGLE_CLIENT_ID.to_string(),
                BUILTIN_GOOGLE_CLIENT_SECRET.to_string()
            )
        );
        secrets.set(SECRET_GOOGLE_CLIENT_ID, "my-id").unwrap();
        secrets
            .set(SECRET_GOOGLE_CLIENT_SECRET, "my-secret")
            .unwrap();
        assert_eq!(
            google_client(&secrets),
            ("my-id".to_string(), "my-secret".to_string())
        );
    }

    #[test]
    fn start_sync_is_a_noop_when_disabled_or_signed_out() {
        let tmp = tempfile::tempdir().unwrap();
        let mut s = session(tmp.path());
        let mut st = Settings::default();
        assert!(!s.start_sync(&st, Arc::new(|| {})).unwrap());
        st.sync_enabled = true;
        assert!(
            !s.start_sync(&st, Arc::new(|| {})).unwrap(),
            "no Drive credentials → not started"
        );
        assert!(!s.sync_active());
        assert!(
            s.sync_problem().unwrap().contains("not signed in"),
            "enabled but not running must be reported"
        );
        s.stop_sync();
        assert_eq!(s.sync_problem(), None);
    }

    #[test]
    fn sync_watch_reports_first_failure_and_every_manual_result() {
        let mut w = SyncWatch::default();
        let mut st = SyncState::default();
        assert_eq!(w.update(&st), None);

        st.last_error = Some("invalid_grant".into());
        assert!(
            matches!(w.update(&st), Some(SyncNotice::Failed(t)) if t.contains("sign in again"))
        );
        assert_eq!(w.update(&st), None, "the same outage is reported once");

        st.manual_done = 1;
        assert!(matches!(w.update(&st), Some(SyncNotice::Failed(_))));

        st.last_error = None;
        assert_eq!(w.update(&st), None, "background success is silent");
        st.manual_done = 2;
        assert_eq!(w.update(&st), Some(SyncNotice::Done));
        assert_eq!(w.update(&st), None);
    }

    #[test]
    fn sync_now_saves_and_pushes_edits_still_in_the_debounce() {
        let tmp = tempfile::tempdir().unwrap();
        let mut s = session(tmp.path());
        let remote = MemoryBackend::new();
        let key = derive_sync_key(&hash_sync_password("s")).unwrap();
        // Default timing: without the manual sync the push would take 5 s.
        s.start_sync_with(
            Box::new(remote.clone()),
            key.clone(),
            Timing::default(),
            Arc::new(|| {}),
        );
        s.vault().add_entry(VaultEntry::new("just typed"));
        s.mark_dirty();
        s.sync_now().unwrap();
        let end = Instant::now() + Duration::from_secs(4);
        while s.sync_state().unwrap().manual_done == 0 {
            assert!(Instant::now() < end, "manual sync never answered");
            std::thread::sleep(Duration::from_millis(20));
        }
        let p = remote.remote.lock().unwrap().clone().unwrap();
        assert!(paranoid_core::crypto::dec3(&p.encrypted_vault, &key)
            .unwrap()
            .contains("just typed"));
        s.stop_sync();
    }

    #[test]
    fn set_sync_password_marks_the_remote_only_when_it_changes() {
        let tmp = tempfile::tempdir().unwrap();
        let s = session(tmp.path());
        let flag = |s: &Session| s.secrets.get(SECRET_SYNC_REPLACE_REMOTE).unwrap();

        assert_eq!(flag(&s), None);
        // First password on this device: the remote may hold another device's
        // data under this same password, so it must be merged, never replaced.
        s.set_sync_password("one").unwrap();
        assert_eq!(flag(&s), None, "first password must not mark the remote");

        s.set_sync_password("one").unwrap();
        assert_eq!(flag(&s), None, "same password must not mark the remote");

        s.set_sync_password("two").unwrap();
        assert_eq!(flag(&s).as_deref(), Some("true"));
    }

    #[test]
    fn change_master_password_keeps_file_secrets_readable() {
        let tmp = tempfile::tempdir().unwrap();
        let v = Vault::create_with_iterations(tmp.path(), "pw", "dev", 1000).unwrap();
        let file = FileSecrets::new(v.dir(), v.key().clone());
        let mut s = Session::new(v, Arc::new(file));
        s.set_sync_password("sync").unwrap();

        s.change_master_password("pw", "newpw").unwrap();

        let v = Vault::unlock(tmp.path(), "newpw", "dev").unwrap();
        let reopened = FileSecrets::new(v.dir(), v.key().clone());
        assert_eq!(
            reopened.get(SECRET_SYNC_PASSWORD).unwrap(),
            Some(hash_sync_password("sync"))
        );
    }

    #[test]
    fn replace_flag_is_deleted_after_the_remote_was_replaced() {
        let tmp = tempfile::tempdir().unwrap();
        let mut s = session(tmp.path());
        s.set_sync_password("old").unwrap();
        s.set_sync_password("pw").unwrap();
        assert!(s.secrets.get(SECRET_SYNC_REPLACE_REMOTE).unwrap().is_some());
        let remote = MemoryBackend::new();
        let key = derive_sync_key(&hash_sync_password("pw")).unwrap();
        s.start_sync_runtime(
            Box::new(remote.clone()),
            key,
            Timing {
                debounce: 30,
                poll: 150,
                max_retry: 500,
                offline_retry: 100,
                resync_delay: 10,
            },
            Arc::new(|| {}),
            true,
        );
        let end = Instant::now() + Duration::from_secs(10);
        while s.secrets.get(SECRET_SYNC_REPLACE_REMOTE).unwrap().is_some() {
            assert!(Instant::now() < end, "flag never cleared");
            std::thread::sleep(Duration::from_millis(30));
        }
        assert!(remote.remote.lock().unwrap().is_some());
        s.stop_sync();
    }
}
