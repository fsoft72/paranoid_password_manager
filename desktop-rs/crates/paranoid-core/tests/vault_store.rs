mod common;
use common::*;
use paranoid_core::crypto::*;
use paranoid_core::model::*;
use paranoid_core::store::Vault;
use paranoid_core::Error;
use std::path::Path;

const FILES: [&str; 7] = [
    "vault.meta",
    "vault.enc",
    "templates.enc",
    "otp.enc",
    "workspaces.enc",
    "tombstones.enc",
    "sync_manifest.json",
];

fn copy_fixture(to: &Path) {
    for f in FILES {
        std::fs::copy(fixture_dir().join(f), to.join(f)).unwrap();
    }
}

fn pw() -> String {
    expected()["password"].as_str().unwrap().to_string()
}

#[test]
fn unlocks_flutter_vault_and_reads_everything() {
    let tmp = tempfile::tempdir().unwrap();
    copy_fixture(tmp.path());
    let v = Vault::unlock(tmp.path(), &pw(), "dev").unwrap();

    assert_eq!(v.entries.len(), 2);
    let e = v.entry("11111111-1111-4111-8111-111111111111").unwrap();
    assert_eq!(e.title, "Zürich Bank ☕");
    assert_eq!(e.value("f4"), "p@ss\"w\\ord\n€");
    assert_eq!(e.custom_fields[0].name, "pin");
    assert!(e.custom_fields[0].sensitive);
    assert_eq!(
        e.workspace_ids,
        vec!["22222222-2222-4222-8222-222222222222"]
    );
    assert_eq!(e.icon.as_deref(), Some("bank"));

    assert_eq!(v.templates.len(), 2);
    assert!(v.template("website").unwrap().preferred);
    assert_eq!(v.otp.len(), 2);
    assert_eq!(v.otp[1].digits, 8);
    assert_eq!(v.otp[1].algorithm, OtpAlgorithm::Sha256);
    assert_eq!(v.workspaces[0].name, "Work");
    assert_eq!(v.tombstones.len(), 2);
    assert_eq!(v.manifest.version, 7);
}

#[test]
fn wrong_password_is_rejected() {
    let tmp = tempfile::tempdir().unwrap();
    copy_fixture(tmp.path());
    assert!(matches!(
        Vault::unlock(tmp.path(), "nope", "d"),
        Err(Error::AuthFailed)
    ));
}

#[test]
fn save_then_reopen_roundtrips_and_bumps_manifest() {
    let tmp = tempfile::tempdir().unwrap();
    copy_fixture(tmp.path());
    let mut v = Vault::unlock(tmp.path(), &pw(), "dev-rs").unwrap();
    let before = v.entries.clone();
    v.save().unwrap();
    assert_eq!(v.manifest.version, 8);
    assert_eq!(v.manifest.device_id, "dev-rs");

    let v2 = Vault::unlock(tmp.path(), &pw(), "dev-rs").unwrap();
    assert_eq!(v2.entries, before);
    assert_eq!(v2.manifest.version, 8);
    // no leftover temp files
    assert!(!std::fs::read_dir(tmp.path()).unwrap().any(|f| f
        .unwrap()
        .file_name()
        .to_string_lossy()
        .ends_with(".tmp")));
}

#[test]
fn unknown_fields_are_preserved() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let mut e: VaultEntry = serde_json::from_str(
        r#"{"id":"x","title":"t","idTemplate":"website","futureField":{"a":1}}"#,
    )
    .unwrap();
    e.last_modified = 5;
    v.entries.push(e);
    v.save().unwrap();
    let v2 = Vault::unlock(tmp.path(), "pw", "d").unwrap();
    assert_eq!(v2.entries[0].extra["futureField"]["a"], 1);
}

#[test]
fn legacy_kdf_vault_is_migrated_to_hkdf_and_current_iterations() {
    use base64::Engine;
    let tmp = tempfile::tempdir().unwrap();
    // Build a legacy-scheme vault by hand: no `kdf` field, 1000 iterations.
    let salt = [9u8; 16];
    let km = derive_legacy("legacy-pw", &salt, 1000);
    let entries = serde_json::json!({"entries":[{"id":"a","title":"old","idTemplate":"website","values":{},"customFields":[],"lastModified":1,"workspaceIds":[]}]});
    std::fs::write(
        tmp.path().join("vault.enc"),
        enc3(&entries.to_string(), &km),
    )
    .unwrap();
    let meta = serde_json::json!({
        "version":"1.9","dt":1,"enc":make_check_token(&km),"format":4,
        "salt":base64::engine::general_purpose::STANDARD.encode(salt),"iterations":1000
    });
    std::fs::write(tmp.path().join("vault.meta"), meta.to_string()).unwrap();

    let v = Vault::unlock(tmp.path(), "legacy-pw", "d").unwrap();
    assert_eq!(v.entries[0].title, "old");
    let m = Vault::read_meta(tmp.path()).unwrap();
    assert_eq!(m.kdf.as_deref(), Some("pbkdf2_hkdf"));
    assert_eq!(m.iterations, Some(PBKDF2_ITERATIONS));
    // everything (incl. templates.enc) re-encrypted under the new key
    let v2 = Vault::unlock(tmp.path(), "legacy-pw", "d").unwrap();
    assert_eq!(v2.entries[0].title, "old");
    assert_eq!(v2.templates.len(), 2);
}

#[test]
fn refuses_old_and_future_formats() {
    let tmp = tempfile::tempdir().unwrap();
    std::fs::write(
        tmp.path().join("vault.meta"),
        r#"{"dt":1,"enc":"abc","format":3,"salt":"AAAA"}"#,
    )
    .unwrap();
    assert!(matches!(
        Vault::unlock(tmp.path(), "x", "d"),
        Err(Error::UnsupportedFormat(3))
    ));
    std::fs::write(
        tmp.path().join("vault.meta"),
        r#"{"dt":1,"enc":"abc","format":5,"salt":"AAAA"}"#,
    )
    .unwrap();
    assert!(matches!(
        Vault::unlock(tmp.path(), "x", "d"),
        Err(Error::UnsupportedFormat(5))
    ));
}

#[test]
fn corrupted_file_aborts_unlock_instead_of_wiping_data() {
    let tmp = tempfile::tempdir().unwrap();
    copy_fixture(tmp.path());
    std::fs::write(tmp.path().join("otp.enc"), "gcm:AAAA:BBBB").unwrap();
    assert!(Vault::unlock(tmp.path(), &pw(), "d").is_err());
}

#[test]
fn create_has_default_templates_and_crud_with_tombstones() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    assert_eq!(
        v.templates
            .iter()
            .map(|t| t.id.as_str())
            .collect::<Vec<_>>(),
        ["website", "email"]
    );

    let mut e = VaultEntry::new("GitHub", "website");
    e.values.insert(
        v.template("website").unwrap().fields[0].id.clone(),
        "gh".into(),
    );
    let id = v.add_entry(e);
    assert!(v.delete_entry(&id));
    assert!(v
        .tombstones
        .iter()
        .any(|t| t.id == id && t.is(TombstoneType::Entry)));

    let copy = v.duplicate_template("website").unwrap();
    assert_eq!(v.template(&copy).unwrap().name, "website (copy)");
    assert!(v.delete_template(&copy));
    assert!(v
        .tombstones
        .iter()
        .any(|t| t.id == copy && t.is(TombstoneType::Template)));
    assert!(Vault::exists(tmp.path()));
    assert!(matches!(
        Vault::create(tmp.path(), "pw", "d"),
        Err(Error::VaultExists)
    ));
}

#[test]
fn workspace_rules_and_cross_cleanup() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let b = v.create_workspace("  Beta ").unwrap();
    let a = v.create_workspace("alpha").unwrap();
    assert_eq!(v.workspaces[0].name, "alpha"); // sorted, case-insensitive
    assert!(v.create_workspace("ALPHA").is_err());
    assert!(v.create_workspace("   ").is_err());
    v.rename_workspace(&a, "Alpha").unwrap(); // case-only rename allowed
    assert!(v.rename_workspace(&a, "beta").is_err());

    let mut e = VaultEntry::new("x", "website");
    e.workspace_ids = vec![a.clone(), b.clone()];
    v.add_entry(e);
    let mut o = OtpEntry::new("svc", "JBSWY3DPEHPK3PXP");
    o.workspace_ids = vec![a.clone()];
    v.add_otp(o);

    assert_eq!(v.search_entries("", Some(&a)).len(), 1);
    assert_eq!(v.search_entries("", Some("zzz")).len(), 0);
    assert_eq!(v.search_entries("", Some("")).len(), 1);

    assert!(v.delete_workspace(&a));
    assert_eq!(v.entries[0].workspace_ids, vec![b.clone()]);
    assert!(v.otp[0].workspace_ids.is_empty());
    assert!(v
        .tombstones
        .iter()
        .any(|t| t.id == a && t.is(TombstoneType::Workspace)));
    assert_eq!(v.reconcile_workspace(&a), "");
    assert_eq!(v.reconcile_workspace(&b), b);
}

#[test]
fn search_ignores_sensitive_fields() {
    let tmp = tempfile::tempdir().unwrap();
    copy_fixture(tmp.path());
    let v = Vault::unlock(tmp.path(), &pw(), "d").unwrap();
    assert_eq!(v.search_entries("bank.example", None).len(), 1); // url field
    assert_eq!(v.search_entries("p@ss", None).len(), 0); // password is sensitive
    assert_eq!(v.search_entries("custom", None).len(), 0); // sensitive custom field
    assert_eq!(v.search_entries("MAIL", None).len(), 1);
    assert_eq!(v.search_entries("PIN", None).len(), 1); // label of a sensitive custom field
}

#[test]
fn search_matches_labels_of_filled_fields_only() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let mut e = VaultEntry::new("bank", "website");
    e.add_custom_field(FieldDescription::new("IBAN code", "text", true));
    e.add_custom_field(FieldDescription::new("Recovery phrase", "text", false));
    let iban_id = e.custom_fields[0].id.clone();
    e.values.insert(iban_id, "IT60X0542811101000000123456".into());
    v.add_entry(e);

    assert_eq!(v.search_entries("iban", None).len(), 1); // label match
    assert_eq!(v.search_entries("IT60X", None).len(), 0); // sensitive value stays hidden
    assert_eq!(v.search_entries("recovery", None).len(), 0); // label of an empty field
}

#[test]
fn otp_import_dedupes() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let n = v.import_otp(vec![
        OtpEntry::new("a", "S1"),
        OtpEntry::new("a", "S1"),
        OtpEntry::new("b", "S1"),
    ]);
    assert_eq!(n, 2);
    v.clear_otp();
    assert!(v.otp.is_empty());
    assert_eq!(
        v.tombstones
            .iter()
            .filter(|t| t.is(TombstoneType::Otp))
            .count(),
        2
    );
}

#[test]
fn plain_json_copy_is_optional_and_removed_when_disabled() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    v.save_plain_json = true;
    v.save().unwrap();
    assert!(tmp.path().join("vault.json").exists());
    v.save_plain_json = false;
    v.save().unwrap();
    assert!(!tmp.path().join("vault.json").exists());
}

#[test]
fn change_password_reencrypts_and_rejects_wrong_old_password() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "old-pw", "dev", 1000).unwrap();
    v.add_entry(VaultEntry::new("t", "tpl"));

    assert!(matches!(
        v.change_password("wrong", "new-pw"),
        Err(Error::AuthFailed)
    ));
    assert!(Vault::unlock(tmp.path(), "old-pw", "dev").is_ok());

    v.change_password("old-pw", "new-pw").unwrap();
    assert!(matches!(
        Vault::unlock(tmp.path(), "old-pw", "dev"),
        Err(Error::AuthFailed)
    ));
    let reopened = Vault::unlock(tmp.path(), "new-pw", "dev").unwrap();
    assert_eq!(reopened.entries.len(), 1);
}
