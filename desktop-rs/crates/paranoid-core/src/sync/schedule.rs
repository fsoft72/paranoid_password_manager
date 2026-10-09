//! Pure state machine for the background sync schedule (times are caller-supplied
//! milliseconds, so it is deterministic and unit-testable).

pub const DEBOUNCE_MS: u64 = 5_000;
pub const POLL_MS: u64 = 60_000;
pub const MAX_RETRY_MS: u64 = 300_000;
pub const OFFLINE_RETRY_MS: u64 = 30_000;
pub const RESYNC_DELAY_MS: u64 = 1_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum SyncStatus {
    #[default]
    Idle,
    Checking,
    Syncing,
    Synced,
    Error,
    Offline,
    PendingPush,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SchedAction {
    /// Check the remote manifest, then sync if anything differs.
    CheckAndSync,
    /// Debounced push after a local change (full sync).
    AutoPush,
}

#[derive(Debug, Default)]
pub struct Scheduler {
    stopped: bool,
    running: bool,
    pending_resync: bool,
    debounce_at: Option<u64>,
    poll_at: Option<u64>,
    resync_at: Option<u64>,
    failures: u32,
}

impl Scheduler {
    pub fn new() -> Self {
        Self { stopped: true, ..Default::default() }
    }

    pub fn is_stopped(&self) -> bool {
        self.stopped
    }
    pub fn failures(&self) -> u32 {
        self.failures
    }

    /// Starts after unlock: immediate check + periodic polling.
    pub fn start(&mut self, now: u64) {
        *self = Self { stopped: false, resync_at: Some(now), poll_at: Some(now + POLL_MS), ..Default::default() };
    }

    pub fn stop(&mut self) {
        *self = Self::new();
    }

    pub fn notify_local_change(&mut self, now: u64) {
        if !self.stopped {
            self.debounce_at = Some(now + DEBOUNCE_MS);
        }
    }

    pub fn on_app_resumed(&mut self, now: u64) {
        if !self.stopped {
            self.resync_at = Some(now);
            self.poll_at = Some(now + POLL_MS);
        }
    }

    /// User pressed "Sync now": resets the failure counter.
    pub fn force_sync(&mut self, now: u64) {
        if !self.stopped {
            self.failures = 0;
            self.resync_at = Some(now);
        }
    }

    /// Returns the action to run now, if any. The caller must then call
    /// [`finish_ok`] or [`finish_err`] when it completes.
    pub fn poll(&mut self, now: u64) -> Option<SchedAction> {
        if self.stopped {
            return None;
        }
        let due = |t: Option<u64>| t.is_some_and(|t| t <= now);
        if self.running {
            if due(self.debounce_at) || due(self.poll_at) || due(self.resync_at) {
                self.pending_resync = true;
                self.debounce_at = None;
                self.resync_at = None;
                if due(self.poll_at) {
                    self.poll_at = Some(now + POLL_MS);
                }
            }
            return None;
        }
        if due(self.debounce_at) {
            self.debounce_at = None;
            self.running = true;
            return Some(SchedAction::AutoPush);
        }
        if due(self.resync_at) || due(self.poll_at) {
            self.resync_at = None;
            if due(self.poll_at) {
                self.poll_at = Some(now + POLL_MS);
            }
            self.running = true;
            return Some(SchedAction::CheckAndSync);
        }
        None
    }

    pub fn finish_ok(&mut self, now: u64) {
        self.running = false;
        self.failures = 0;
        self.after_run(now);
    }

    pub fn finish_err(&mut self, now: u64, offline: bool) {
        self.running = false;
        self.failures += 1;
        if offline {
            self.poll_at = Some(now + OFFLINE_RETRY_MS);
        } else if self.failures >= 3 {
            let backoff = (POLL_MS * self.failures as u64).clamp(POLL_MS, MAX_RETRY_MS);
            self.poll_at = Some(now + backoff);
        }
        self.after_run(now);
    }

    fn after_run(&mut self, now: u64) {
        if self.pending_resync && !self.stopped {
            self.pending_resync = false;
            self.resync_at = Some(now + RESYNC_DELAY_MS);
        }
    }

    /// Earliest instant something is due (for sleeping until then).
    pub fn next_due(&self) -> Option<u64> {
        if self.stopped {
            return None;
        }
        [self.debounce_at, self.poll_at, self.resync_at].into_iter().flatten().min()
    }
}
