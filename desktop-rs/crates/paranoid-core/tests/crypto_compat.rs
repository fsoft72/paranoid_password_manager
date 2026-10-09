mod common;
use common::*;
use paranoid_core::crypto::*;

fn meta() -> serde_json::Value {
    serde_json::from_str(&fixture("vault.meta")).unwrap()
}

fn fixture_key() -> KeyMaterial {
    use base64::Engine;
    let m = meta();
    let salt = base64::engine::general_purpose::STANDARD
        .decode(m["salt"].as_str().unwrap())
        .unwrap();
    let pw = expected()["password"].as_str().unwrap().to_string();
    derive_v2(&pw, &salt, m["iterations"].as_u64().unwrap() as u32)
}

#[test]
fn hkdf_matches_dart_vector() {
    let e = expected();
    let prk = unhex(e["hkdfVector"]["prkHex"].as_str().unwrap());
    let okm = hkdf_expand(&prk, HKDF_INFO.as_bytes(), 96);
    assert_eq!(okm, unhex(e["hkdfVector"]["okmHex"].as_str().unwrap()));
}

#[test]
fn derived_key_matches_dart() {
    let km = fixture_key();
    assert_eq!(
        km.as_bytes().to_vec(),
        unhex(expected()["derivedKeyHex"].as_str().unwrap())
    );
}

#[test]
fn check_token_from_dart_verifies() {
    let km = fixture_key();
    assert!(verify_check_token(meta()["enc"].as_str().unwrap(), &km));
    let wrong = derive_v2("wrong", &[0u8; 16], 1000);
    assert!(!verify_check_token(meta()["enc"].as_str().unwrap(), &wrong));
}

#[test]
fn decrypts_every_dart_encrypted_file() {
    let km = fixture_key();
    for (enc, plain) in [
        ("vault.enc", "vault.json"),
        ("templates.enc", "templates.json"),
        ("otp.enc", "otp.json"),
        ("workspaces.enc", "workspaces.json"),
        ("tombstones.enc", "tombstones.json"),
    ] {
        let got = dec3(&fixture(enc), &km).unwrap();
        assert_eq!(got, fixture(plain), "{enc}");
    }
}

#[test]
fn enc3_roundtrip_and_tamper() {
    let km = fixture_key();
    let s = enc3("héllo ☕ \"quoted\"", &km);
    assert!(s.starts_with("gcm:"));
    assert_eq!(dec3(&s, &km).unwrap(), "héllo ☕ \"quoted\"");
    let mut bad = s.clone();
    bad.pop();
    bad.push('A');
    assert!(dec3(&bad, &km).is_err());
    let other = derive_v2("other", &[1u8; 16], 1000);
    assert!(dec3(&s, &other).is_err());
}

#[test]
fn sync_keys_match_dart() {
    let e = expected();
    let hash = hash_sync_password(e["syncPassword"].as_str().unwrap());
    assert_eq!(hash, e["syncHash"].as_str().unwrap());
    let skm = derive_sync_key(&hash).unwrap();
    assert_eq!(
        skm.as_bytes().to_vec(),
        unhex(e["syncKeyHex"].as_str().unwrap())
    );
    let got = dec3(&fixture("sync_vault.enc"), &skm).unwrap();
    assert_eq!(got, fixture("vault.json"));
}

#[test]
fn bytes3_roundtrip() {
    let km = fixture_key();
    let data = vec![7u8; 1000];
    let enc = enc_bytes3(&data, &km);
    assert_eq!(&enc[..4], &GCM_MAGIC);
    assert_eq!(dec_bytes3(&enc, &km).unwrap(), data);
}
