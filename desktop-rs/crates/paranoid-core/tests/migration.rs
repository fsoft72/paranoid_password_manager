//! Data format 1 -> 2 migration, shared fixtures (also checked by the Flutter tests).
use paranoid_core::migrate::*;
use paranoid_core::model::*;
use paranoid_core::sync::merge_entries;
use paranoid_core::Error;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::path::PathBuf;

fn fixture_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/migration")
}

fn raw(name: &str) -> String {
    std::fs::read_to_string(fixture_dir().join(name)).unwrap_or_else(|e| panic!("{name}: {e}"))
}

fn json_of(name: &str) -> Value {
    serde_json::from_str(&raw(name)).unwrap()
}

#[test]
fn fixture_v1_migrates_to_v2() {
    let (vault, templates) = migrate_v1(&json_of("v1_vault.json"), &json_of("v1_templates.json"));
    assert_eq!(vault, json_of("v2_vault.json"));
    assert_eq!(templates, json_of("v2_templates.json"));
}

#[test]
fn migrated_fixture_keeps_every_non_empty_value() {
    let v1 = json_of("v1_vault.json");
    let (v2, _) = migrate_v1(&v1, &json_of("v1_templates.json"));
    for (old, new) in v1["entries"]
        .as_array()
        .unwrap()
        .iter()
        .zip(v2["entries"].as_array().unwrap())
    {
        let mut want: Vec<&str> = old["values"]
            .as_object()
            .unwrap()
            .values()
            .filter_map(Value::as_str)
            .filter(|s| !s.is_empty())
            .collect();
        let e: VaultEntry = serde_json::from_value(new.clone()).unwrap();
        let mut got: Vec<&str> = e
            .fields
            .values()
            .map(|f| f.value.as_str())
            .filter(|s| !s.is_empty())
            .collect();
        want.sort();
        got.sort();
        assert_eq!(got, want, "{}", old["id"]);
    }
}

#[test]
fn payload_format_defaults_to_one() {
    assert_eq!(payload_format(&json!({"entries": []})), 1);
    assert_eq!(payload_format(&json!({"format": 2, "entries": []})), 2);
    assert_eq!(DATA_FORMAT, 2);
}

#[test]
fn decode_payload_marks_migrated() {
    let d = decode_payload(&raw("v1_vault.json"), &raw("v1_templates.json")).unwrap();
    assert!(d.migrated);
    assert_eq!(d.entries.len(), 4);
    assert_eq!(d.templates.len(), 2);
    assert_eq!(
        d.entries[0].fields["password"].field_type,
        FieldType::PASSWORD
    );
    assert_eq!(d.templates[1].fields[1].field_type, FieldType::URL);
}

#[test]
fn decode_payload_v2_not_migrated() {
    let d = decode_payload(&raw("v2_vault.json"), &raw("v2_templates.json")).unwrap();
    assert!(!d.migrated);
    assert_eq!(d.entries.len(), 4);
    assert_eq!(d.entries[1].title, "Server");
    // empty / missing templates payload is allowed
    let d = decode_payload(&raw("v2_vault.json"), "").unwrap();
    assert!(!d.migrated && d.templates.is_empty());
    let d = decode_payload("", "").unwrap();
    assert!(d.entries.is_empty() && !d.migrated);
}

/// A v2 vault next to v1 templates (the only intermediate state an
/// interrupted write or upload can leave): the entries are kept as they are
/// and the templates are migrated on their own.
#[test]
fn decode_payload_v2_vault_with_v1_templates() {
    let d = decode_payload(&raw("v2_vault.json"), &raw("v1_templates.json")).unwrap();
    assert!(d.migrated);
    assert_eq!(
        serde_json::to_value(&d.entries).unwrap(),
        json_of("v2_vault.json")["entries"]
    );
    assert_eq!(
        serde_json::to_value(&d.templates).unwrap(),
        json_of("v2_templates.json")["templates"]
    );
}

#[test]
fn decode_payload_refuses_format_3() {
    let v3 = json!({"format": 3, "entries": []}).to_string();
    let t2 = json!({"format": 2, "templates": []}).to_string();
    let t3 = json!({"format": 3, "templates": []}).to_string();
    for (v, t) in [(v3.as_str(), t2.as_str()), (&raw("v2_vault.json"), &t3)] {
        let err = decode_payload(v, t).unwrap_err();
        assert!(matches!(err, Error::FormatTooNew), "{err:?}");
        assert_eq!(err.to_string(), FORMAT_TOO_NEW_MESSAGE);
    }
    assert_eq!(
        FORMAT_TOO_NEW_MESSAGE,
        "Synced data was written by a newer version of Paranoid: update the app."
    );
}

#[test]
fn orphans_become_sensitive_text_fields() {
    let vault = json!({"entries": [{
        "id": "o", "title": "t", "idTemplate": "gone", "lastModified": 7,
        "values": {"k1": "one", "k2": "", "k3": "three"},
        "customFields": [{"id": "k3", "name": "known", "type": "text", "sensitive": false}]
    }]});
    let (v2, _) = migrate_v1(&vault, &json!({"templates": []}));
    let e: VaultEntry = serde_json::from_value(v2["entries"][0].clone()).unwrap();
    let labels: Vec<_> = e.fields.values().map(|f| f.label.as_str()).collect();
    assert_eq!(labels, ["Known", "Field 1"]);
    let orphan = &e.fields["field_1"];
    assert_eq!(
        (orphan.field_type.as_str(), orphan.value.as_str()),
        ("text", "one")
    );
    assert!(orphan.sensitive && !orphan.required);
    assert_eq!((e.created, e.updated), (7, 7));
}

#[test]
fn merge_entries_tie_break_is_deterministic() {
    let mk = |title: &str| {
        let mut e = VaultEntry::new(title);
        e.id = "same".into();
        e.updated = 5;
        e
    };
    let (a, b) = (mk("alpha"), mk("beta"));
    let ab = merge_entries(std::slice::from_ref(&a), std::slice::from_ref(&b), &[]);
    let ba = merge_entries(std::slice::from_ref(&b), std::slice::from_ref(&a), &[]);
    assert_eq!(ab, ba);
    let want = if tie_break_hash(&a) > tie_break_hash(&b) {
        "alpha"
    } else {
        "beta"
    };
    assert_eq!(ab[0].title, want);
    // a newer timestamp still wins regardless of the hash
    let mut newer = mk("loser-by-hash");
    newer.updated = 6;
    assert_eq!(
        merge_entries(std::slice::from_ref(&a), std::slice::from_ref(&newer), &[])[0].updated,
        6
    );
    assert_eq!(merge_entries(&[newer], &[b], &[])[0].updated, 6);
}

#[test]
fn tie_break_hash_uses_the_canonical_string() {
    let e: VaultEntry = serde_json::from_value(json_of("tiebreak.json")["a"].clone()).unwrap();
    let canonical = "Tie ☕\nweb\n\nw1,w2\n\
                     login\tLogin\ttext\tme@x.ch\t0\t0\n\
                     password\tPassword\tpassword\tp\tw\n€\t1\t1\n";
    let want: String = Sha256::digest(canonical.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    assert_eq!(tie_break_hash(&e), want);
}

#[test]
fn tiebreak_fixture() {
    let f = json_of("tiebreak.json");
    let a: VaultEntry = serde_json::from_value(f["a"].clone()).unwrap();
    let b: VaultEntry = serde_json::from_value(f["b"].clone()).unwrap();
    assert_eq!((a.id.as_str(), a.updated), (b.id.as_str(), b.updated));
    let winner = if f["winner"] == "a" { &a } else { &b };
    assert!(f["winner"] == "a" || f["winner"] == "b");
    assert_eq!(
        &merge_entries(std::slice::from_ref(&a), std::slice::from_ref(&b), &[])[0],
        winner
    );
    assert_eq!(
        &merge_entries(std::slice::from_ref(&b), std::slice::from_ref(&a), &[])[0],
        winner
    );
}
