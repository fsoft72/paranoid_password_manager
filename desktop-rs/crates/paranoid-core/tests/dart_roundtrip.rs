//! Rust writes a vault, the real Dart crypto stack (tools/dart_fixtures) opens it.
//! Skipped automatically when `dart` (or `DART` env var) is not available.
use paranoid_core::model::*;
use paranoid_core::store::Vault;
use std::path::PathBuf;
use std::process::Command;

fn dart() -> Option<String> {
    let cand = std::env::var("DART").unwrap_or_else(|_| "dart".into());
    Command::new(&cand)
        .arg("--version")
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|_| cand)
}

#[test]
fn dart_opens_vault_written_by_rust() {
    let Some(dart) = dart() else {
        eprintln!("dart not found, skipping");
        return;
    };
    let tool = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../tools/dart_fixtures");
    if !tool.join(".dart_tool").exists() {
        eprintln!("dart_fixtures: run `dart pub get` first, skipping");
        return;
    }
    let tmp = tempfile::tempdir().unwrap();
    let pw = "pässwörd ☕ \"x\"";
    let mut v = Vault::create(tmp.path(), pw, "dev").unwrap();
    let mut e = VaultEntry::new("Zürich ☕");
    let k = e.add_field("K", FieldType::TEXT).unwrap();
    e.fields[&k].value = "v€\n".into();
    v.add_entry(e);
    v.add_otp(OtpEntry::new("svc", "JBSWY3DPEHPK3PXP"));
    v.create_workspace("Work").unwrap();
    v.save().unwrap();

    let out = Command::new(&dart)
        .current_dir(&tool)
        .args(["run", "bin/main.dart", "verify"])
        .arg(tmp.path())
        .arg(pw)
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "dart failed: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    let j: serde_json::Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(j["vault.enc"]["format"], 2);
    assert_eq!(j["vault.enc"]["entries"][0]["__title"], "Zürich ☕");
    assert_eq!(j["vault.enc"]["entries"][0]["k"]["value"], "v€\n");
    assert_eq!(j["otp.enc"]["otpEntries"][0]["serviceName"], "svc");
    assert_eq!(j["workspaces.enc"]["workspaces"][0]["name"], "Work");
    assert_eq!(j["templates.enc"]["templates"].as_array().unwrap().len(), 2);
}

#[test]
fn dart_opens_xzip_written_by_rust() {
    use paranoid_core::backup::create_backup;
    let Some(dart) = dart() else { return };
    let tool = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../tools/dart_fixtures");
    if !tool.join(".dart_tool").exists() {
        return;
    }
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    v.add_entry(VaultEntry::new("Backup ☕"));
    for (name, pw) in [("b.zip", None), ("b.xzip", Some("bäckup"))] {
        let f = tmp.path().join(name);
        std::fs::write(&f, create_backup(&v, pw).unwrap()).unwrap();
        let out = Command::new(&dart)
            .current_dir(&tool)
            .args(["run", "bin/main.dart", "verify-backup"])
            .arg(&f)
            .arg(pw.unwrap_or(""))
            .output()
            .unwrap();
        assert!(
            out.status.success(),
            "{name}: {}",
            String::from_utf8_lossy(&out.stderr)
        );
        let j: serde_json::Value = serde_json::from_slice(&out.stdout).unwrap();
        assert_eq!(j["vault"]["entries"][0]["__title"], "Backup ☕", "{name}");
    }
}
