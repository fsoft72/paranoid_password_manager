//! Self-describing entry and template models (data format 2).
use paranoid_core::model::*;
use serde_json::json;

fn login_entry() -> VaultEntry {
    let mut e = VaultEntry::new("Example");
    let login = e.add_field("Login", FieldType::TEXT).unwrap();
    let pw = e.add_field("Password", FieldType::PASSWORD).unwrap();
    let url = e.add_field("Site URL", FieldType::URL).unwrap();
    e.fields.get_mut(&login).unwrap().value = "info@example.com".into();
    e.fields.get_mut(&pw).unwrap().value = "abc123".into();
    e.fields.get_mut(&url).unwrap().value = "https://www.example.com".into();
    e
}

fn keys(e: &VaultEntry) -> Vec<&str> {
    e.fields.keys().map(String::as_str).collect()
}

#[test]
fn serializes_spec_shape() {
    let mut e = login_entry();
    e.id = "11111111-1111-4111-8111-111111111111".into();
    let j = serde_json::to_value(&e).unwrap();
    assert_eq!(j["__id"], "11111111-1111-4111-8111-111111111111");
    assert_eq!(j["__title"], "Example");
    assert_eq!(j["__fields"], json!(["login", "password", "site_url"]));
    assert_eq!(j["password"]["type"], "password");
    assert_eq!(j["password"]["sensitive"], true);
    assert_eq!(j["password"]["required"], false);
    assert_eq!(j["login"]["sensitive"], false);
    assert_eq!(j["site_url"]["label"], "Site URL");
    assert!(j["__created"].is_i64() && j["__updated"].is_i64());
    for gone in [
        "values",
        "idTemplate",
        "customFields",
        "id",
        "title",
        "lastModified",
    ] {
        assert!(j.get(gone).is_none(), "{gone} must not be written");
    }
}

#[test]
fn roundtrip_preserves_unknown_meta_and_field_props() {
    let src = json!({
        "__id": "x", "__title": "t", "__created": 1, "__updated": 2,
        "__future": 1,
        "__fields": ["a"],
        "a": {"label": "A", "type": "text", "value": "v", "sensitive": false, "required": false, "hint": "x"}
    });
    let e: VaultEntry = serde_json::from_value(src).unwrap();
    assert_eq!(e.meta["__future"], 1);
    let back = serde_json::to_value(&e).unwrap();
    assert_eq!(back["__future"], 1);
    assert_eq!(back["a"]["hint"], "x");
    assert_eq!(back["a"]["value"], "v");
    assert_eq!((e.created, e.updated), (1, 2));
}

#[test]
fn fields_order_follows_dunder_fields() {
    let e: VaultEntry = serde_json::from_str(
        r#"{"__id":"x","__title":"t","b":{"label":"B","type":"text","value":""},"a":{"label":"A","type":"text","value":""},"__fields":["a","b"]}"#,
    )
    .unwrap();
    assert_eq!(keys(&e), ["a", "b"]);
}

#[test]
fn tolerant_fields_list() {
    let e: VaultEntry = serde_json::from_str(
        r#"{"__id":"x","__title":"t","__fields":["a","ghost","a"],"a":{"label":"A","type":"text","value":"1"},"b":{"label":"B","type":"text","value":"2"}}"#,
    )
    .unwrap();
    assert_eq!(keys(&e), ["a", "b"]);
    let back = serde_json::to_value(&e).unwrap();
    assert_eq!(back["__fields"], json!(["a", "b"]));
    assert!(back.get("ghost").is_none());
}

#[test]
fn missing_field_props_default() {
    let e: VaultEntry =
        serde_json::from_str(r#"{"__id":"x","__fields":["a"],"a":{"label":"A"}}"#).unwrap();
    let a = &e.fields["a"];
    assert_eq!((a.field_type.as_str(), a.value.as_str()), ("text", ""));
    assert!(!a.sensitive && !a.required);
    assert!(e.workspace_ids.is_empty() && e.icon.is_none());
}

#[test]
fn entry_without_id_is_rejected() {
    assert!(serde_json::from_str::<VaultEntry>(r#"{"id":"x","title":"v1"}"#).is_err());
}

#[test]
fn make_key_cases() {
    assert_eq!(make_key("Site URL", &[]), "site_url");
    assert_eq!(make_key("!!!", &[]), "field");
    assert_eq!(make_key("Pässwort", &[]), "p_sswort");
    assert_eq!(make_key("__x", &[]), "x");
    assert_eq!(make_key("  IMAP  port 2 ", &[]), "imap_port_2");
    assert_eq!(make_key("Name", &["name"]), "name1");
    assert_eq!(make_key("Name", &["name", "name1"]), "name2");
    assert_eq!(make_key("☕", &["field"]), "field1");
}

#[test]
fn validate_label_cases() {
    assert!(validate_label("").is_err());
    assert!(validate_label("  ").is_err());
    assert_eq!(
        validate_label("__a"),
        Err("Labels cannot start with __".to_string())
    );
    assert_eq!(validate_label(" "), Err("Label is required".to_string()));
    assert!(validate_label("Login").is_ok());
}

#[test]
fn rename_keeps_key() {
    let mut e = login_entry();
    e.rename_field("login", "E-mail").unwrap();
    assert_eq!(e.fields["login"].label, "E-mail");
    assert_eq!(keys(&e), ["login", "password", "site_url"]);
    assert!(e.rename_field("login", "__bad").is_err());
    assert!(e.rename_field("login", " ").is_err());
    assert_eq!(e.fields["login"].label, "E-mail");
}

#[test]
fn set_type_password_sets_sensitive() {
    let mut e = login_entry();
    e.set_field_type("login", FieldType::PASSWORD);
    assert_eq!(e.fields["login"].field_type, "password");
    assert!(e.fields["login"].sensitive);
    assert_eq!(e.fields["login"].value, "info@example.com"); // value kept
}

#[test]
fn set_type_from_password_keeps_sensitive() {
    let mut e = login_entry();
    e.set_field_type("password", FieldType::TEXT);
    assert_eq!(e.fields["password"].field_type, "text");
    assert!(e.fields["password"].sensitive);
}

#[test]
fn move_field_reorders() {
    let mut e = login_entry();
    e.move_field("site_url", 0);
    assert_eq!(keys(&e), ["site_url", "login", "password"]);
    e.move_field("site_url", 99);
    assert_eq!(keys(&e), ["login", "password", "site_url"]);
    e.move_field("ghost", 0);
    assert_eq!(keys(&e), ["login", "password", "site_url"]);
    e.remove_field("login");
    assert_eq!(keys(&e), ["password", "site_url"]);
}

#[test]
fn add_field_rejects_dunder() {
    let mut e = VaultEntry::new("t");
    assert!(e.add_field("__fields", FieldType::TEXT).is_err());
    assert!(e.add_field("", FieldType::TEXT).is_err());
    assert!(e.fields.is_empty());
    assert_eq!(e.add_field("Name", FieldType::TEXT).unwrap(), "name");
    assert_eq!(e.add_field("name", FieldType::TEXT).unwrap(), "name1");
    assert_eq!(e.add_field(" Name ", FieldType::TEXT).unwrap(), "name2");
    assert_eq!(e.fields["name2"].label, "Name");
}

#[test]
fn missing_required_lists_labels() {
    let mut e = login_entry();
    assert!(e.missing_required().is_empty());
    e.fields.get_mut("password").unwrap().required = true;
    e.fields.get_mut("password").unwrap().value = "  ".into();
    let s = e.add_field("Head", FieldType::SECTION).unwrap();
    e.fields.get_mut(&s).unwrap().required = true;
    assert_eq!(e.missing_required(), ["Password"]);
}

#[test]
fn from_template_copies_fields_and_icon() {
    let web = FormTemplate::defaults().remove(0);
    let e = VaultEntry::from_template(&web, "My site");
    assert_eq!(e.title, "My site");
    assert_eq!(keys(&e), ["name", "url", "username", "password"]);
    assert!(e.fields.values().all(|f| f.value.is_empty()));
    assert_eq!(e.fields["password"].field_type, "password");
    assert!(e.fields["password"].sensitive);
    assert_eq!(e.fields["url"].label, "URL");
    assert_eq!(e.icon, web.icon);
    assert_eq!(e.icon_color, web.icon_color);
    assert!(!e.id.is_empty());

    let mut dup = FormTemplate::new("dup");
    dup.add("Name", FieldType::TEXT);
    dup.add("Name", FieldType::TEXT);
    dup.add("!!!", FieldType::SECTION);
    assert_eq!(
        keys(&VaultEntry::from_template(&dup, "x")),
        ["name", "name1", "field"]
    );
}

#[test]
fn from_entry_drops_values() {
    let mut e = login_entry();
    e.fields.get_mut("password").unwrap().required = true;
    e.icon = Some("web".into());
    let t = FormTemplate::from_entry(&e, "Login");
    assert_eq!(t.name, "Login");
    assert_eq!(t.icon.as_deref(), Some("web"));
    let labels: Vec<_> = t.fields.iter().map(|f| f.label.as_str()).collect();
    assert_eq!(labels, ["Login", "Password", "Site URL"]);
    assert_eq!(t.fields[1].field_type, "password");
    assert!(t.fields[1].sensitive && t.fields[1].required);
    let j = serde_json::to_value(&t).unwrap();
    assert!(!j.to_string().contains("abc123"));
    assert!(j["fields"][0].get("value").is_none());
    assert!(j["fields"][0].get("id").is_none());
    assert_ne!(t.id, e.id);
}

#[test]
fn template_field_new_defaults() {
    let p = TemplateField::new("Pin", FieldType::PASSWORD);
    assert!(p.sensitive && !p.required);
    assert!(!TemplateField::new("Name", FieldType::TEXT).sensitive);
    assert_eq!(FieldType::ALL.len(), 8);
    assert!(FieldType::ALL.contains(&("Password", FieldType::PASSWORD)));
    assert!(FieldType::ALL.contains(&("Text Area", FieldType::TEXTAREA)));
}

#[test]
fn default_templates_new_shape() {
    let d = FormTemplate::defaults();
    let j = serde_json::to_value(&d).unwrap();
    assert_eq!(
        j[0]["fields"][3],
        json!({"label": "Password", "type": "password", "sensitive": true, "required": false})
    );
    let email: Vec<_> = d[1].fields.iter().map(|f| f.label.as_str()).collect();
    assert_eq!(
        email,
        [
            "Email",
            "Password",
            "IMAP",
            "SMTP",
            "IMAP port",
            "SMTP port"
        ]
    );
    assert_eq!(d[1].fields[4].field_type, "number");
    // duplicate keeps the fields and gets a fresh id
    let c = d[0].duplicate();
    assert_ne!(c.id, d[0].id);
    assert_eq!(c.fields, d[0].fields);
}

#[test]
fn matches_skips_sensitive_values_but_matches_labels() {
    let mut e = login_entry();
    e.add_field("Recovery phrase", FieldType::TEXT).unwrap(); // empty
    assert!(e.matches("EXAMPLE")); // title
    assert!(e.matches("info@")); // non-sensitive value
    assert!(!e.matches("abc123")); // sensitive value
    assert!(e.matches("passw")); // label of a filled sensitive field
    assert!(!e.matches("recovery")); // label of an empty field

    // a password value never matches, even with sensitive unticked
    let pin = e.add_field("PIN", FieldType::PASSWORD).unwrap();
    let f = e.fields.get_mut(&pin).unwrap();
    f.value = "9876".into();
    f.sensitive = false;
    assert!(!e.matches("9876")); // password value
    assert!(e.matches("pin")); // its label still matches
}

#[test]
fn touch_updates_timestamp() {
    let mut e = VaultEntry::new("t");
    e.updated = 1;
    e.touch();
    assert!(e.updated > 1);
}

#[test]
fn tags_are_lower_case_unique_and_searchable() {
    let mut e = VaultEntry::new("Example");
    assert!(e.add_tag(" Work "));
    assert!(!e.add_tag("WORK"));
    assert!(!e.add_tag("   "));
    assert_eq!(e.tags, ["work"]);
    assert!(e.has_tag("WoRk"));
    assert!(e.matches("WOR"));
    assert!(!e.matches("home"));
}

#[test]
fn tags_round_trip_and_are_omitted_when_empty() {
    let mut e = VaultEntry::new("Example");
    assert!(serde_json::to_value(&e).unwrap().get("__tags").is_none());

    e.add_tag("work");
    let j = serde_json::to_value(&e).unwrap();
    assert_eq!(j["__tags"], json!(["work"]));
    let back: VaultEntry = serde_json::from_value(j).unwrap();
    assert_eq!(back.tags, ["work"]);
    assert!(back.meta.is_empty());
}

#[test]
fn tags_are_normalized_when_read() {
    let e: VaultEntry =
        serde_json::from_value(json!({"__id": "a", "__tags": ["Work", "work", " HOME "]})).unwrap();
    assert_eq!(e.tags, ["work", "home"]);
}

#[test]
fn tie_break_hash_ignores_missing_tags_but_sees_present_ones() {
    let mut a = VaultEntry::new("Example");
    let without = paranoid_core::migrate::tie_break_hash(&a);
    a.add_tag("work");
    assert_ne!(paranoid_core::migrate::tie_break_hash(&a), without);
    let mut b = a.clone();
    a.add_tag("home");
    b.tags = vec!["home".into(), "work".into()];
    assert_eq!(
        paranoid_core::migrate::tie_break_hash(&a),
        paranoid_core::migrate::tie_break_hash(&b)
    );
}
