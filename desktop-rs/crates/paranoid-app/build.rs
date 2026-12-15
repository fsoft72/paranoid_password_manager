/// Reads KEY from the project `.env` (no shell evaluation), stripping optional quotes.
fn dotenv_value(content: &str, key: &str) -> Option<String> {
    let prefix = format!("{key}=");
    let v = content
        .lines()
        .rev()
        .find_map(|l| l.trim().strip_prefix(prefix.as_str()))?
        .trim()
        .trim_matches(|c| c == '"' || c == '\'');
    (!v.is_empty()).then(|| v.to_string())
}

/// Embeds the default Google OAuth client: explicit `PARANOID_GOOGLE_*` variables
/// win, otherwise `GOOGLE_CLIENT_*` from the repository `.env` is used.
fn embed_google_client() {
    let env_file = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../.env");
    println!("cargo:rerun-if-changed={}", env_file.display());
    println!("cargo:rerun-if-env-changed=PARANOID_GOOGLE_CLIENT_ID");
    println!("cargo:rerun-if-env-changed=PARANOID_GOOGLE_CLIENT_SECRET");
    let content = std::fs::read_to_string(&env_file).unwrap_or_default();
    for (var, key) in [
        ("PARANOID_GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_ID"),
        ("PARANOID_GOOGLE_CLIENT_SECRET", "GOOGLE_CLIENT_SECRET"),
    ] {
        if std::env::var(var).is_ok_and(|v| !v.is_empty()) {
            continue;
        }
        if let Some(v) = dotenv_value(&content, key) {
            println!("cargo:rustc-env={var}={v}");
        }
    }
}

fn main() {
    embed_google_client();
    // Embed the application icon into the Windows executable.
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        #[cfg(windows)]
        {
            let mut res = winresource::WindowsResource::new();
            res.set_icon("assets/icon.ico");
            res.set("ProductName", "Paranoid Password Manager");
            res.set("FileDescription", "Paranoid Password Manager");
            let _ = res.compile();
        }
    }
}
