//! On-disk vault: atomic file I/O and the unlocked [`Vault`] aggregate.

mod fs;
mod vault;

pub use fs::{atomic_write, paranoid_dir};
pub use vault::{Vault, VaultMeta, SAVE_FORMAT};
