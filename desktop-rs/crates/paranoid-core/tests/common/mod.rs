#![allow(dead_code)]
use std::path::PathBuf;

pub fn fixture_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/flutter_vault")
}

pub fn fixture(name: &str) -> String {
    std::fs::read_to_string(fixture_dir().join(name)).unwrap_or_else(|e| panic!("{name}: {e}"))
}

/// Contents of a shared migration fixture (`fixtures/migration/<name>`).
pub fn migration_fixture(name: &str) -> String {
    let p = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../fixtures/migration")
        .join(name);
    std::fs::read_to_string(&p).unwrap_or_else(|e| panic!("{name}: {e}"))
}

/// A migration fixture parsed as JSON.
pub fn migration_json(name: &str) -> serde_json::Value {
    serde_json::from_str(&migration_fixture(name)).unwrap()
}

pub fn expected() -> serde_json::Value {
    serde_json::from_str(&fixture("expected.json")).unwrap()
}

pub fn unhex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}
