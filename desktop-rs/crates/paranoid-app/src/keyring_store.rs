//! OS keyring (Secret Service / Keychain / Credential Manager) as a [`SecretStore`].

use paranoid_core::settings::SecretStore;
use paranoid_core::{Error, Result};

pub const SERVICE: &str = "it.os3.paranoid";

pub struct KeyringStore;

fn entry(key: &str) -> Result<keyring::Entry> {
    keyring::Entry::new(SERVICE, key).map_err(|e| Error::Invalid(format!("keyring: {e}")))
}

impl SecretStore for KeyringStore {
    fn get(&self, key: &str) -> Result<Option<String>> {
        match entry(key)?.get_password() {
            Ok(v) => Ok(Some(v)),
            Err(keyring::Error::NoEntry) => Ok(None),
            Err(e) => Err(Error::Invalid(format!("keyring: {e}"))),
        }
    }
    fn set(&self, key: &str, value: &str) -> Result<()> {
        entry(key)?
            .set_password(value)
            .map_err(|e| Error::Invalid(format!("keyring: {e}")))
    }
    fn delete(&self, key: &str) -> Result<()> {
        match entry(key)?.delete_credential() {
            Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
            Err(e) => Err(Error::Invalid(format!("keyring: {e}"))),
        }
    }
}
