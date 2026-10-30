use paranoid_core::import::*;
use paranoid_core::model::{validate_label, FieldType};
use paranoid_core::store::Vault;
use serde_json::json;

fn field(label: &str, t: &str, value: &str, order: i64) -> serde_json::Value {
    json!({"label": label, "type": t, "value": value, "order": order, "sensitive": 0, "deleted": 0})
}

fn secret(label: &str, value: &str, order: i64) -> serde_json::Value {
    json!({"label": label, "type": "text", "value": value, "order": order, "sensitive": 1, "deleted": 0})
}

fn export() -> String {
    json!({
        "folders": [{"uuid": "f1", "title": "Work"}],
        "items": [
            {"title": " Mail ", "category_name": "Login", "folders": ["f1"], "note": "hi",
             "fields": [field("Password", "password", "pw", 2), field("User", "email", "a@b.c", 1), field("Empty", "text", "", 3), secret("Secret", "s3", 4)],
             "attachments": [{"name": "Key.jks", "data": "AAAA"}]},
            {"title": "Trash", "trashed": 1},
            {"title": "Old", "archived": 1},
        ]
    })
    .to_string()
}

fn vault() -> (tempfile::TempDir, Vault) {
    let d = tempfile::tempdir().unwrap();
    let v = Vault::create_with_iterations(d.path(), "pw", "dev", 1000).unwrap();
    (d, v)
}

#[test]
fn parse_skips_trashed_archived_and_empty() {
    let r = parse_enpass(&export()).unwrap();
    assert_eq!((r.skipped_trashed, r.skipped_archived), (1, 1));
    let item = &r.items[0];
    assert_eq!(item.title, "Mail");
    assert_eq!(item.tags, vec!["Work"]);
    let names: Vec<_> = item.fields.iter().map(|f| f.name.as_str()).collect();
    assert_eq!(names, ["User", "Password", "Secret", "Notes"]);
    assert_eq!(item.attachments.len(), 1);
}

#[test]
fn parse_rejects_invalid() {
    assert!(parse_enpass("nope").is_err());
    assert!(parse_enpass("{\"a\":1}").is_err());
}

#[test]
fn apply_builds_self_describing_entries_without_templates() {
    let (_d, mut v) = vault();
    let templates_before = v.templates.clone();
    let r = parse_enpass(&export()).unwrap();
    let s = apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    assert_eq!(s.created, 1);
    assert!(v.workspaces.is_empty()); // Enpass has no workspaces
    assert_eq!(v.templates, templates_before); // no template created

    let e = &v.entries[0];
    assert_eq!(e.title, "Mail");
    let labels: Vec<_> = e.fields.values().map(|f| f.label.as_str()).collect();
    assert_eq!(labels, ["User", "Password", "Secret", "Notes", "Key.jks"]); // source order, attachments last
    let by_label = |l: &str| e.fields.values().find(|f| f.label == l).unwrap();
    assert_eq!(by_label("User").value, "a@b.c");
    assert_eq!(by_label("User").field_type, FieldType::TEXT);
    assert_eq!(by_label("Password").field_type, FieldType::PASSWORD);
    assert!(by_label("Password").sensitive);
    assert_eq!(by_label("Secret").field_type, FieldType::PASSWORD); // sensitive source field
    assert!(by_label("Secret").sensitive);
    assert_eq!(by_label("Key.jks").field_type, FieldType::FILE);
    assert_eq!(by_label("Key.jks").value, "AAAA");
    assert!(!e.fields.values().any(|f| f.label == "Empty")); // empty values skipped
    assert!(e.workspace_ids.is_empty());
    assert_eq!(e.tags, ["work"]); // tags are always lower case
    assert!(e.fields.keys().all(|k| !k.starts_with("__")));
}

#[test]
fn apply_sanitizes_reserved_and_duplicate_labels() {
    let (_d, mut v) = vault();
    let src = json!({"items": [{"title": "X", "fields": [
        field("__id", "text", "a", 1), field("Name", "text", "b", 2), field("name", "text", "c", 3)
    ]}]})
    .to_string();
    let r = parse_enpass(&src).unwrap();
    apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    let e = &v.entries[0];
    let keys: Vec<_> = e.fields.keys().map(String::as_str).collect();
    assert_eq!(keys, ["id", "name", "name1"]);
    assert!(e.fields.values().all(|f| validate_label(&f.label).is_ok()));
    let values: Vec<_> = e.fields.values().map(|f| f.value.as_str()).collect();
    assert_eq!(values, ["a", "b", "c"]);
}

#[test]
fn conflicts_overwrite_keep_id_or_skip() {
    let (_d, mut v) = vault();
    let r = parse_enpass(&export()).unwrap();
    apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    let id = v.entries[0].id.clone();

    assert_eq!(find_conflicts(&v, &r.items), vec![0]);

    let s = apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    assert_eq!(
        (s.created, s.skipped_duplicates, v.entries.len()),
        (0, 1, 1)
    );

    let s = apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Overwrite);
    assert_eq!((s.overwritten, v.entries.len()), (1, 1));
    assert_eq!(v.entries[0].id, id);
    assert_eq!(v.templates.len(), 2); // only the defaults
    assert!(v.workspaces.is_empty());
}

#[test]
fn overwrite_keeps_the_workspaces_of_the_existing_entry() {
    let (_d, mut v) = vault();
    let r = parse_enpass(&export()).unwrap();
    apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    v.entries[0].workspace_ids = vec!["ws1".into()];

    apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Overwrite);
    assert_eq!(v.entries[0].workspace_ids, ["ws1"]);
    assert_eq!(v.entries[0].tags, ["work"]);
}

#[test]
fn folders_become_normalized_unique_tags() {
    let (_d, mut v) = vault();
    let src = json!({
        "folders": [{"uuid": "a", "title": " Work "}, {"uuid": "b", "title": "WORK"}, {"uuid": "c", "title": "Home"}],
        "items": [{"title": "X", "folders": ["a", "b", "c", "unknown"]}]
    })
    .to_string();
    let r = parse_enpass(&src).unwrap();
    apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    assert_eq!(v.entries[0].tags, ["work", "home"]);
    assert_eq!(v.all_tags(), ["home", "work"]);
}
