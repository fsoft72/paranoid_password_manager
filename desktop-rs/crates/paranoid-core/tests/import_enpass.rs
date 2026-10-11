use paranoid_core::import::*;
use paranoid_core::store::Vault;
use serde_json::json;

fn field(label: &str, t: &str, value: &str, order: i64) -> serde_json::Value {
    json!({"label": label, "type": t, "value": value, "order": order, "sensitive": 0, "deleted": 0})
}

fn export() -> String {
    json!({
        "folders": [{"uuid": "f1", "title": "Work"}],
        "items": [
            {"title": " Mail ", "category_name": "Login", "folders": ["f1"], "note": "hi",
             "fields": [field("Password", "password", "pw", 2), field("User", "email", "a@b.c", 1), field("Empty", "text", "", 3)],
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
    assert_eq!(item.folder_names, vec!["Work"]);
    let names: Vec<_> = item.fields.iter().map(|f| f.name.as_str()).collect();
    assert_eq!(names, ["User", "Password", "Notes"]);
    assert_eq!(item.attachments.len(), 1);
}

#[test]
fn parse_rejects_invalid() {
    assert!(parse_enpass("nope").is_err());
    assert!(parse_enpass("{\"a\":1}").is_err());
}

#[test]
fn apply_creates_template_workspace_and_attachment() {
    let (_d, mut v) = vault();
    let r = parse_enpass(&export()).unwrap();
    let s = apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    assert_eq!((s.created, s.templates_created, s.workspaces_created), (1, 1, 1));

    let e = &v.entries[0];
    let t = v.templates.iter().find(|t| t.id == e.id_template).unwrap();
    assert_eq!(t.name, "Enpass - Login");
    let user = t.field_by_name("user").unwrap();
    assert_eq!(e.value(&user.id), "a@b.c");
    assert_eq!(e.workspace_ids, vec![v.workspaces[0].id.clone()]);
    assert_eq!(e.custom_fields[0].name, "Key.jks");
    assert_eq!(e.value(&e.custom_fields[0].id), "AAAA");
}

#[test]
fn conflicts_overwrite_keep_id_or_skip() {
    let (_d, mut v) = vault();
    let r = parse_enpass(&export()).unwrap();
    apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    let id = v.entries[0].id.clone();

    assert_eq!(find_conflicts(&v, &r.items), vec![0]);

    let s = apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Skip);
    assert_eq!((s.created, s.skipped_duplicates, v.entries.len()), (0, 1, 1));

    let s = apply_import(&mut v, &r.items, &mut |_, _| ConflictDecision::Overwrite);
    assert_eq!((s.overwritten, v.entries.len()), (1, 1));
    assert_eq!(v.entries[0].id, id);
    assert_eq!(v.templates.iter().filter(|t| t.name == "Enpass - Login").count(), 1);
    assert_eq!(v.workspaces.len(), 1);
}
