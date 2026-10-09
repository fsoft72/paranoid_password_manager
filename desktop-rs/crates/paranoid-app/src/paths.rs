//! Where the vault and the settings live.
//!
//! The vault folder matches Flutter's `getApplicationDocumentsDirectory()/Paranoid`:
//! the Documents folder on Linux/Windows, and on macOS the sandbox container used
//! by the Flutter app when it exists.

use std::path::{Path, PathBuf};

pub const APP_QUALIFIER: (&str, &str, &str) = ("it", "os3", "paranoid");
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
pub const MACOS_BUNDLE_ID: &str = "com.example.test";

#[derive(Debug, Clone)]
pub struct AppPaths {
    /// `<documents>/Paranoid` — vault.meta, *.enc …
    pub vault_dir: PathBuf,
    /// Non-secret preferences (JSON).
    pub settings_path: PathBuf,
}

/// Finds the Flutter app's sandbox container on macOS that already holds a vault
/// (or the default container for the app's bundle id).
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
pub fn macos_container_documents(home: &Path) -> Option<PathBuf> {
    let containers = home.join("Library/Containers");
    let default = containers.join(MACOS_BUNDLE_ID).join("Data/Documents");
    if default.join("Paranoid/vault.meta").is_file() {
        return Some(default);
    }
    for e in std::fs::read_dir(&containers).ok()?.flatten() {
        let docs = e.path().join("Data/Documents");
        if docs.join("Paranoid/vault.meta").is_file() {
            return Some(docs);
        }
    }
    default.is_dir().then_some(default)
}

fn documents_dir() -> PathBuf {
    let user = directories::UserDirs::new();
    #[cfg(target_os = "macos")]
    if let Some(u) = &user {
        if let Some(c) = macos_container_documents(u.home_dir()) {
            return c;
        }
    }
    user.as_ref()
        .and_then(|u| u.document_dir().map(Path::to_path_buf))
        .or_else(|| user.map(|u| u.home_dir().join("Documents")))
        .unwrap_or_else(|| PathBuf::from("."))
}

impl AppPaths {
    /// `data_dir` overrides the folder that *contains* `Paranoid/`.
    pub fn resolve(data_dir: Option<PathBuf>, config_dir: Option<PathBuf>) -> AppPaths {
        let base = data_dir.unwrap_or_else(documents_dir);
        let cfg = config_dir.unwrap_or_else(|| {
            directories::ProjectDirs::from(APP_QUALIFIER.0, APP_QUALIFIER.1, APP_QUALIFIER.2)
                .map(|p| p.config_dir().to_path_buf())
                .unwrap_or_else(|| base.join("Paranoid"))
        });
        AppPaths {
            vault_dir: paranoid_core::store::paranoid_dir(&base),
            settings_path: cfg.join("settings.json"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn override_and_macos_container_detection() {
        let tmp = tempfile::tempdir().unwrap();
        let p = AppPaths::resolve(Some(tmp.path().to_path_buf()), Some(tmp.path().join("cfg")));
        assert_eq!(p.vault_dir, tmp.path().join("Paranoid"));
        assert_eq!(p.settings_path, tmp.path().join("cfg/settings.json"));

        let home = tmp.path();
        assert!(macos_container_documents(home).is_none());
        let other = home.join("Library/Containers/org.other.app/Data/Documents/Paranoid");
        std::fs::create_dir_all(&other).unwrap();
        std::fs::write(other.join("vault.meta"), "{}").unwrap();
        assert_eq!(
            macos_container_documents(home).unwrap(),
            home.join("Library/Containers/org.other.app/Data/Documents")
        );
        let dflt = home.join(format!(
            "Library/Containers/{MACOS_BUNDLE_ID}/Data/Documents/Paranoid"
        ));
        std::fs::create_dir_all(&dflt).unwrap();
        std::fs::write(dflt.join("vault.meta"), "{}").unwrap();
        assert_eq!(
            macos_container_documents(home).unwrap(),
            home.join(format!(
                "Library/Containers/{MACOS_BUNDLE_ID}/Data/Documents"
            ))
        );
    }
}
