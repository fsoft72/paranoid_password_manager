//! Core library of the Paranoid Password Manager desktop port.
//! No UI dependencies: crypto, models, storage, OTP, backup and sync merge.

pub mod backup;
pub mod crypto;
pub mod error;
pub mod import;
pub mod migrate;
pub mod model;
pub mod otp;
pub mod security;
pub mod settings;
pub mod store;
pub mod sync;

pub use error::{Error, Result};
