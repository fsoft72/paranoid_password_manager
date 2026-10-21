use thiserror::Error;

pub type Result<T> = std::result::Result<T, Error>;

#[derive(Debug, Error)]
pub enum Error {
    #[error("wrong password or corrupted data (authentication failed)")]
    AuthFailed,
    #[error("invalid data format: {0}")]
    Format(String),
    #[error("unsupported vault format {0}: open and migrate it with the Flutter app first")]
    UnsupportedFormat(i64),
    #[error("vault not found")]
    VaultNotFound,
    #[error("vault already exists")]
    VaultExists,
    #[error("vault is locked")]
    Locked,
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("json error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("zip error: {0}")]
    Zip(String),
    #[error("{0}")]
    Invalid(String),
    #[error("not found: {0}")]
    NotFound(String),
    #[error("network error: {0}")]
    Network(String),
    #[error("sync error: {0}")]
    Sync(String),
    #[error("a sync password is required: set one in Settings to resume sync")]
    SyncPasswordRequired,
    /// Local, remote or backup data written in a data format newer than this version.
    #[error("{}", crate::migrate::FORMAT_TOO_NEW_MESSAGE)]
    FormatTooNew,
}
