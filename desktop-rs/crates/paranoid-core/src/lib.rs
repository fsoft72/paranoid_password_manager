//! Core library of the Paranoid Password Manager desktop port.
//! No UI dependencies: crypto, models, storage, OTP, backup and sync merge.

pub mod crypto;
pub mod error;
pub mod model;
pub mod store;

pub use error::{Error, Result};
