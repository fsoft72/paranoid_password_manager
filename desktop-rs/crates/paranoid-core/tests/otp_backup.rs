mod common;
use common::*;
use paranoid_core::backup::*;
use paranoid_core::model::*;
use paranoid_core::otp::*;
use paranoid_core::store::Vault;

fn entry(secret: &str, algo: OtpAlgorithm, digits: u32, period: u32) -> OtpEntry {
    let mut e = OtpEntry::new("svc", secret);
    e.algorithm = algo;
    e.digits = digits;
    e.period = period;
    e
}

#[test]
fn totp_matches_dart_otp_package() {
    let e = expected();
    let t = e["totpTimeMs"].as_i64().unwrap();
    let s1 = "JBSWY3DPEHPK3PXP";
    let s2 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
    for (name, algo) in [
        ("SHA1", OtpAlgorithm::Sha1),
        ("SHA256", OtpAlgorithm::Sha256),
        ("SHA512", OtpAlgorithm::Sha512),
    ] {
        let a = generate_totp_at(&entry(s1, algo, 6, 30), t).replace(' ', "");
        assert_eq!(
            a,
            e["totp"][format!("{name}/6/30")].as_str().unwrap(),
            "{name} 6/30"
        );
        let b = generate_totp_at(&entry(s2, algo, 8, 60), t).replace(' ', "");
        assert_eq!(
            b,
            e["totp"][format!("{name}/8/60")].as_str().unwrap(),
            "{name} 8/60"
        );
    }
}

#[test]
fn totp_rfc6238_vectors() {
    // RFC 6238 appendix B, 8 digits, T = 59s
    let s = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
    assert_eq!(
        generate_totp_at(&entry(s, OtpAlgorithm::Sha1, 8, 30), 59_000).replace(' ', ""),
        "94287082"
    );
    assert_eq!(
        generate_totp_at(&entry(s, OtpAlgorithm::Sha1, 8, 30), 1_111_111_109_000).replace(' ', ""),
        "07081804"
    );
}

#[test]
fn totp_formatting_and_bad_secret() {
    let e = entry("JBSWY3DPEHPK3PXP", OtpAlgorithm::Sha1, 6, 30);
    assert_eq!(generate_totp_at(&e, 0).len(), 7); // "123 456"
    assert_eq!(
        generate_totp_at(
            &entry("jbsw y3dp-ehpk 3pxp==", OtpAlgorithm::Sha1, 6, 30),
            0
        ),
        generate_totp_at(&e, 0)
    );
    assert_eq!(
        generate_totp_at(&entry("!!!", OtpAlgorithm::Sha1, 6, 30), 0),
        "——————"
    );
    assert_eq!(seconds_remaining_at(30, 31_000), 29);
    assert_eq!(seconds_remaining_at(30, 30_000), 30);
}

#[test]
fn otpauth_uri_roundtrip() {
    let e = parse_otpauth_uri("otpauth://totp/ACME%20Co:john@x.com?secret=jbswy3dpehpk3pxp&issuer=ACME&algorithm=sha256&digits=8&period=60").unwrap();
    assert_eq!(e.service_name, "ACME");
    assert_eq!(e.username, "john@x.com");
    assert_eq!(e.secret, "JBSWY3DPEHPK3PXP");
    assert_eq!(
        (e.algorithm, e.digits, e.period),
        (OtpAlgorithm::Sha256, 8, 60)
    );
    let back = parse_otpauth_uri(&build_otpauth_uri(&e)).unwrap();
    assert_eq!(
        (back.service_name, back.username, back.secret),
        (
            "ACME".into(),
            "john@x.com".into(),
            "JBSWY3DPEHPK3PXP".into()
        )
    );
    let no_issuer = parse_otpauth_uri("otpauth://totp/Plain?secret=ABC").unwrap();
    assert_eq!(
        (
            no_issuer.service_name.as_str(),
            no_issuer.digits,
            no_issuer.period
        ),
        ("Plain", 6, 30)
    );
    assert!(parse_otpauth_uri("otpauth://hotp/x?secret=ABC").is_none());
    assert!(parse_otpauth_uri("https://example.com").is_none());
    assert!(parse_otpauth_uri("otpauth://totp/x").is_none());
}

#[test]
fn twofas_roundtrip() {
    let mut a = OtpEntry::new("GitHub", "JBSWY3DPEHPK3PXP");
    a.username = "octo".into();
    let mut b = OtpEntry::new("Bank", "GEZDGNBVGY3TQOJQ");
    b.algorithm = OtpAlgorithm::Sha512;
    b.digits = 8;
    let json = build_2fas_json(&[a, b]);
    let parsed = parse_2fas_json(&json).unwrap();
    assert_eq!(parsed.len(), 2);
    assert_eq!(
        (parsed[0].service_name.as_str(), parsed[0].username.as_str()),
        ("GitHub", "octo")
    );
    assert_eq!(
        (parsed[1].algorithm, parsed[1].digits),
        (OtpAlgorithm::Sha512, 8)
    );
    assert_eq!(parsed[1].order, 1);
    assert!(parse_2fas_json("{}").is_err());
}

fn fixture_bytes(name: &str) -> Vec<u8> {
    std::fs::read(fixture_dir().join(name)).unwrap()
}

#[test]
fn reads_dart_made_zip_and_xzip() {
    let e = expected();
    for (file, pw) in [
        ("backup.zip", None),
        ("backup.xzip", Some(e["backupPassword"].as_str().unwrap())),
    ] {
        let d = read_backup(&fixture_bytes(file), pw).unwrap();
        assert_eq!(d.entries.len(), 2, "{file}");
        assert_eq!(d.templates.len(), 2);
        assert_eq!(d.otp.as_ref().unwrap().len(), 2);
        assert_eq!(d.workspaces.as_ref().unwrap()[0].name, "Work");
    }
    assert!(read_backup(&fixture_bytes("backup.xzip"), None).is_err());
    assert!(read_backup(&fixture_bytes("backup.xzip"), Some("wrong")).is_err());
}

#[test]
fn own_backup_roundtrip_and_apply() {
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "d", 1000).unwrap();
    let ws = v.create_workspace("Work").unwrap();
    let mut e = VaultEntry::new("A", "website");
    e.workspace_ids = vec![ws.clone(), "ghost".into()];
    v.add_entry(e);
    v.add_otp(OtpEntry::new("o", "ABC"));

    for pw in [None, Some("secret")] {
        let bytes = create_backup(&v, pw).unwrap();
        assert_eq!(is_plain_zip(&bytes), pw.is_none());
        let d = read_backup(&bytes, pw).unwrap();

        let tmp2 = tempfile::tempdir().unwrap();
        let mut v2 = Vault::create_with_iterations(tmp2.path(), "x", "d", 1000).unwrap();
        v2.add_entry(VaultEntry::new("will be replaced", "email"));
        apply_backup(&mut v2, d);
        assert_eq!(v2.entries.len(), 1);
        assert_eq!(v2.entries[0].title, "A");
        assert_eq!(v2.entries[0].workspace_ids, vec![ws.clone()]); // "ghost" stripped
        assert_eq!(v2.otp.len(), 1);
        assert_eq!(v2.workspaces.len(), 1);
    }
}
