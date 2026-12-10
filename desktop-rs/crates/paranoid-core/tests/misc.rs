use paranoid_core::crypto::derive_v2;
use paranoid_core::security::*;
use paranoid_core::settings::*;

#[test]
fn strength_rules_match_flutter() {
    assert_eq!(password_strength(""), 0);
    assert_eq!(password_strength("abc"), 1);
    assert_eq!(password_strength("Abcdefghijkl1!"), 5);
    assert!(is_acceptable_master_password("Abcdefghijkl1!"));
    assert!(!is_acceptable_master_password("abcdefghijkl1!")); // no uppercase
    assert!(!is_acceptable_master_password("Ab1!")); // too short
    assert_eq!(strength_label(5), "Very strong");
}

#[test]
fn throttle_doubles_and_caps_at_five_minutes() {
    let mut t = LoginThrottle::default();
    assert!(!t.is_locked(0));
    t.record_failure(0);
    assert_eq!(t.remaining_ms(0), 1000);
    t.record_failure(0);
    assert_eq!(t.remaining_ms(0), 2000);
    for _ in 0..30 {
        t.record_failure(0);
    }
    assert_eq!(t.remaining_ms(0), 300_000);
    assert!(!t.is_locked(300_000));
    t.record_success();
    assert!(!t.is_locked(0));
}

#[test]
fn generated_passwords_have_all_selected_classes() {
    for _ in 0..50 {
        let p = generate_password(16, true, true, true);
        assert_eq!(p.len(), 16);
        assert_eq!(password_strength(&p), 5, "{p}");
    }
    let p = generate_password(3, false, false, false);
    assert!(p.chars().all(|c| c.is_ascii_lowercase()));
}

#[test]
fn generated_passwords_keep_symbols_few() {
    for len in [4usize, 12, 24, 64] {
        for _ in 0..30 {
            let p = generate_password(len, true, true, true);
            assert_eq!(p.len(), len);
            let n = p.chars().filter(|c| is_generator_symbol(*c)).count();
            assert_eq!(n, symbol_count(len), "{p}");
        }
    }
    let p = generate_password(24, true, true, false);
    assert!(p.chars().all(|c| c.is_ascii_alphanumeric()));
}

#[test]
fn settings_roundtrip_and_defaults() {
    let tmp = tempfile::tempdir().unwrap();
    let path = tmp.path().join("settings.json");
    let mut s = Settings::load(&path).unwrap();
    assert!(!s.device_id.is_empty());
    assert_eq!(s.sync_remote_path, "ParanoidPasswordManager");
    s.inactivity_timeout_min = 5;
    s.save(&path).unwrap();
    assert_eq!(Settings::load(&path).unwrap(), s);
    std::fs::write(&path, r#"{"saveJson": true}"#).unwrap();
    assert_eq!(Settings::load(&path).unwrap().clipboard_clear_secs, 30); // unknown/missing keys tolerated
}

#[test]
fn file_secrets_are_encrypted_and_fallback_works() {
    let tmp = tempfile::tempdir().unwrap();
    let km = derive_v2("pw", &[1u8; 16], 1000);
    let f = FileSecrets::new(tmp.path(), km.clone());
    f.set("token", "s3cr3t-value").unwrap();
    let raw = std::fs::read_to_string(tmp.path().join("secrets.enc")).unwrap();
    assert!(raw.starts_with("gcm:") && !raw.contains("s3cr3t"));
    assert_eq!(
        FileSecrets::new(tmp.path(), km)
            .get("token")
            .unwrap()
            .as_deref(),
        Some("s3cr3t-value")
    );
    assert!(
        FileSecrets::new(tmp.path(), derive_v2("other", &[1u8; 16], 1000))
            .get("token")
            .is_err()
    );

    struct Broken;
    impl SecretStore for Broken {
        fn get(&self, _: &str) -> paranoid_core::Result<Option<String>> {
            Err(paranoid_core::Error::Invalid("no keyring".into()))
        }
        fn set(&self, _: &str, _: &str) -> paranoid_core::Result<()> {
            Err(paranoid_core::Error::Invalid("no keyring".into()))
        }
        fn delete(&self, _: &str) -> paranoid_core::Result<()> {
            Err(paranoid_core::Error::Invalid("no keyring".into()))
        }
    }
    let fb = FallbackSecrets {
        primary: Box::new(Broken),
        fallback: Box::new(MemorySecrets::default()),
    };
    fb.set("a", "1").unwrap();
    assert_eq!(fb.get("a").unwrap().as_deref(), Some("1"));
    let ok = FallbackSecrets {
        primary: Box::new(MemorySecrets::default()),
        fallback: Box::new(MemorySecrets::default()),
    };
    ok.set("b", "2").unwrap();
    assert_eq!(ok.get("b").unwrap().as_deref(), Some("2"));
}

#[test]
fn file_secrets_rekey_rewrites_the_file_under_the_new_key() {
    let tmp = tempfile::tempdir().unwrap();
    let old = derive_v2("old", &[1u8; 16], 1000);
    let new = derive_v2("new", &[2u8; 16], 1000);
    let f = FileSecrets::new(tmp.path(), old.clone());
    f.set("syncPassword", "hash").unwrap();

    f.rekey(&new).unwrap();
    assert_eq!(f.get("syncPassword").unwrap().as_deref(), Some("hash"));
    assert_eq!(
        FileSecrets::new(tmp.path(), new)
            .get("syncPassword")
            .unwrap()
            .as_deref(),
        Some("hash")
    );
    assert!(FileSecrets::new(tmp.path(), old)
        .get("syncPassword")
        .is_err());
}

#[test]
fn file_secrets_rekey_moves_an_undecryptable_file_aside() {
    let tmp = tempfile::tempdir().unwrap();
    let stale = derive_v2("older", &[3u8; 16], 1000);
    let current = derive_v2("old", &[1u8; 16], 1000);
    let new = derive_v2("new", &[2u8; 16], 1000);
    FileSecrets::new(tmp.path(), stale)
        .set("syncPassword", "hash")
        .unwrap();

    let f = FileSecrets::new(tmp.path(), current);
    let err = f.get("syncPassword").unwrap_err();
    assert!(
        !matches!(err, paranoid_core::Error::AuthFailed),
        "a stale secrets file must not look like a wrong password"
    );

    f.rekey(&new).unwrap();
    assert!(tmp.path().join("secrets.enc.stale").is_file());
    assert_eq!(f.get("syncPassword").unwrap(), None);
    f.set("syncPassword", "again").unwrap();
    assert_eq!(
        FileSecrets::new(tmp.path(), new)
            .get("syncPassword")
            .unwrap()
            .as_deref(),
        Some("again")
    );
}
