//! Sync: backend abstraction, merge algorithm, engine and scheduler state machine.
//! Behaviour mirrors `lib/sync/*` of the Flutter app so both clients can share a remote.

mod backend;
mod engine;
mod memory;
mod merge;
mod runtime;
mod schedule;

pub use backend::{SyncBackend, SyncPayload};
pub use engine::{
    build_payload, check_for_updates, merge_remote, perform_sync, plan_sync, sync_key_for,
    SyncCheckResult, SyncOutcome, SyncPlan,
};
pub use memory::MemoryBackend;
pub use merge::{merge_by_timestamp, merge_entries, merge_tombstones};
pub use runtime::{sync_busy, SyncCommand, SyncRuntime, SyncState};
pub use schedule::{SchedAction, Scheduler, SyncStatus, Timing};
