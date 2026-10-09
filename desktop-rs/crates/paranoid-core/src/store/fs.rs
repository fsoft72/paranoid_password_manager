use crate::Result;
use std::path::{Path, PathBuf};

/// `<base>/Paranoid`, the folder that holds all vault files.
pub fn paranoid_dir(base: &Path) -> PathBuf {
    base.join("Paranoid")
}

fn tmp_path(path: &Path) -> PathBuf {
    let mut s = path.as_os_str().to_owned();
    s.push(".tmp");
    PathBuf::from(s)
}

/// Writes `<path>.tmp` then renames over `path` (atomic on the same filesystem).
pub fn atomic_write(path: &Path, data: &[u8]) -> Result<()> {
    let tmp = write_tmp(path, data)?;
    std::fs::rename(&tmp, path)?;
    Ok(())
}

/// First half of [`atomic_write`]; returns the temp path to be renamed later.
pub(crate) fn write_tmp(path: &Path, data: &[u8]) -> Result<PathBuf> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let tmp = tmp_path(path);
    {
        use std::io::Write;
        let mut opts = std::fs::OpenOptions::new();
        opts.write(true).create(true).truncate(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            opts.mode(0o600);
        }
        let mut f = opts.open(&tmp)?;
        f.write_all(data)?;
        f.sync_all()?;
    }
    Ok(tmp)
}

pub(crate) fn read_opt(path: &Path) -> Result<Option<String>> {
    match std::fs::read_to_string(path) {
        Ok(s) => Ok(Some(s)),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e.into()),
    }
}
