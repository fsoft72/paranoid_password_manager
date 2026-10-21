mod common;
use common::*;
use paranoid_core::crypto::*;
use paranoid_core::migrate::{DATA_FORMAT, FORMAT_TOO_NEW_MESSAGE};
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

    // The Flutter fixture is format 1: it is migrated on unlock.
    assert_eq!(v.entries.len(), 2);
    let e = v.entry("11111111-1111-4111-8111-111111111111").unwrap();
    assert_eq!(e.title, "Zürich Bank ☕");
    let keys: Vec<_> = e.fields.keys().map(String::as_str).collect();
    assert_eq!(keys, ["name", "url", "username", "password", "pin"]);
    assert_eq!(e.value("password"), "p@ss\"w\\ord\n€");
    assert_eq!(e.fields["password"].field_type, FieldType::PASSWORD);
    assert!(e.fields["password"].required);
    assert_eq!(e.fields["pin"].label, "Pin");
    assert!(e.fields["pin"].sensitive);
    assert_eq!(e.updated, 1700000002000);
    let mail = v.entry("33333333-3333-4333-8333-333333333333").unwrap();
    assert_eq!(mail.fields["imap_port"].label, "Imap port");
    assert_eq!(mail.value("imap_port"), "993");
    assert_eq!(
        e.workspace_ids,
        vec!["22222222-2222-4222-8222-222222222222"]
    );
    assert_eq!(e.icon.as_deref(), Some("bank"));

    assert_eq!(v.templates.len(), 2);
    assert!(v.template("website").unwrap().preferred);
    assert_eq!(
        v.template("website").unwrap().fields[3].field_type,
        FieldType::PASSWORD
    );
    assert_eq!(v.otp.len(), 2);
    assert_eq!(v.otp[1].digits, 8);
    assert_eq!(v.otp[1].algorithm, OtpAlgorithm::Sha256);
    assert_eq!(v.workspaces[0].name, "Work");
    assert_eq!(v.tombstones.len(), 2);
    // the migration re-saved the vault once
    assert_eq!(v.manifest.version, 8);
    assert_eq!(v.manifest.format, DATA_FORMAT);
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
    let version = v.manifest.version;
    v.save().unwrap();
    assert_eq!(v.manifest.version, version + 1);
    assert_eq!(v.manifest.device_id, "dev-rs");

    let v2 = Vault::unlock(tmp.path(), &pw(), "dev-rs").unwrap();
    assert_eq!(v2.entries, before);
    assert_eq!(v2.manifest.version, version + 1);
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
        r#"{"__id":"x","__title":"t","__futureField":{"a":1},"__fields":["k"],"k":{"label":"K","type":"text","value":"v","hint":2}}"#,
    )
    .unwrap();
    e.updated = 5;
    v.entries.push(e);
    v.save().unwrap();
    let v2 = Vault::unlock(tmp.path(), "pw", "d").unwrap();
    assert_eq!(v2.entries[0].meta["__futureField"]["a"], 1);
    assert_eq!(v2.entries[0].fields["k"].extra["hint"], 2);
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

    let mut e = VaultEntry::from_template(v.template("website").unwrap(), "GitHub");
    e.fields[0].value = "gh".into();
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

    let mut e = VaultEntry::new("x");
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
    let mut e = VaultEntry::new("bank");
    let iban = e.add_field("IBAN code", FieldType::PASSWORD).unwrap();
    e.add_field("Recovery phrase", FieldType::TEXT).unwrap();
    e.fields[&iban].value = "IT60X0542811101000000123456".into();
    v.add_entry(e);

    assert_eq!(v.search_entries("iban", None).len(), 1); // label match
    assert_eq!(v.search_entries("IT60X", None).len(), 0); // sensitive value stays hidden
    assert_eq!(v.search_entries("recovery", None).len(), 0); // label of an empty field
}

#[test]
fn search_never_matches_password_values_even_when_not_sensitive() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let mut e = VaultEntry::new("site");
    let pw = e.add_field("Secret word", FieldType::PASSWORD).unwrap();
    e.fields[&pw].value = "hunter2swordfish".into();
    e.fields[&pw].sensitive = false;
    v.add_entry(e);

    assert_eq!(v.search_entries("swordfish", None).len(), 0); // password value hidden
    assert_eq!(v.search_entries("secret", None).len(), 1); // label still matches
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
    v.add_entry(VaultEntry::new("t"));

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

/// Decrypts a vault file of `dir` with the vault key.
fn read_plain(v: &Vault, name: &str) -> serde_json::Value {
    let enc = std::fs::read_to_string(v.dir().join(name)).unwrap();
    serde_json::from_str(&dec3(&enc, v.key()).unwrap()).unwrap()
}

#[test]
fn v1_vault_is_migrated_and_resaved_on_unlock() {
    let tmp = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    for (file, fixture) in [
        ("vault.enc", "v1_vault.json"),
        ("templates.enc", "v1_templates.json"),
    ] {
        std::fs::write(
            tmp.path().join(file),
            enc3(&migration_fixture(fixture), v.key()),
        )
        .unwrap();
    }
    drop(v);

    let v = Vault::unlock(tmp.path(), "pw", "d").unwrap();
    let want = migration_json("v2_vault.json");
    assert_eq!(serde_json::to_value(&v.entries).unwrap(), want["entries"]);
    assert_eq!(
        serde_json::to_value(&v.templates).unwrap(),
        migration_json("v2_templates.json")["templates"]
    );
    // the vault was re-saved in format 2 right away
    let on_disk = read_plain(&v, "vault.enc");
    assert_eq!(on_disk["format"], DATA_FORMAT);
    assert_eq!(on_disk["entries"], want["entries"]);
    assert_eq!(read_plain(&v, "templates.enc")["format"], DATA_FORMAT);
    let manifest = std::fs::read_to_string(tmp.path().join("sync_manifest.json")).unwrap();
    assert!(manifest.contains("\"format\":2"), "{manifest}");
}

#[test]
fn legacy_plain_templates_file_is_migrated() {
    let tmp = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    std::fs::write(
        tmp.path().join("vault.enc"),
        enc3(&migration_fixture("v1_vault.json"), v.key()),
    )
    .unwrap();
    std::fs::remove_file(tmp.path().join("templates.enc")).unwrap();
    std::fs::write(
        tmp.path().join("templates.json"),
        migration_fixture("v1_templates.json"),
    )
    .unwrap();
    drop(v);
    let v = Vault::unlock(tmp.path(), "pw", "d").unwrap();
    assert_eq!(
        serde_json::to_value(&v.entries).unwrap(),
        migration_json("v2_vault.json")["entries"]
    );
    assert!(!tmp.path().join("templates.json").exists());
}

#[test]
fn vault_refuses_local_format_3() {
    let tmp = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let v3 = serde_json::json!({"format": 3, "entries": [{"__id": "x", "__title": "future"}]});
    std::fs::write(tmp.path().join("vault.enc"), enc3(&v3.to_string(), v.key())).unwrap();
    drop(v);
    let snapshot = || {
        ["vault.enc", "sync_manifest.json", "vault.meta"]
            .map(|f| std::fs::read(tmp.path().join(f)).unwrap())
    };
    let before = snapshot();
    let err = Vault::unlock(tmp.path(), "pw", "d").unwrap_err();
    assert!(matches!(err, Error::FormatTooNew), "{err:?}");
    assert_eq!(err.to_string(), FORMAT_TOO_NEW_MESSAGE);
    // nothing was rewritten: same bytes before and after the refused unlock
    assert_eq!(snapshot(), before);
}

#[test]
fn vault_is_written_before_templates() {
    let tmp = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let names: Vec<&str> = v.plain_files().unwrap().iter().map(|(n, _)| *n).collect();
    let pos = |n: &str| names.iter().position(|x| *x == n).unwrap();
    assert!(pos("vault.enc") < pos("templates.enc"), "{names:?}");
}

#[test]
fn saved_files_carry_the_data_format() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    v.add_entry(VaultEntry::new("x"));
    v.save_plain_json = true;
    v.save().unwrap();
    assert_eq!(read_plain(&v, "vault.enc")["format"], DATA_FORMAT);
    assert_eq!(read_plain(&v, "templates.enc")["format"], DATA_FORMAT);
    let plain: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(tmp.path().join("vault.json")).unwrap())
            .unwrap();
    assert_eq!(plain["format"], DATA_FORMAT);
    assert_eq!(v.manifest.format, DATA_FORMAT);
}
