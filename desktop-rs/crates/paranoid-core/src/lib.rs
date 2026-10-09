//! Core library of the Paranoid Password Manager desktop port.
//! No UI dependencies: crypto, models, storage, OTP, backup and sync merge.

pub mod crypto;
pub mod error;
pub mod backup;
pub mod model;
pub mod otp;
pub mod store;

pub use error::{Error, Result};
