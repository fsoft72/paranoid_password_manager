# Self-describing Vault Entries Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Entries store their own field definitions (label, type, value, sensitive, required) plus `__` metadata; templates only seed new entries; old data (format 1) is migrated automatically in both apps.

**Architecture:** The migration works on raw JSON (serde_json `Value` in Rust, `Map<String, dynamic>` in Dart) so both implementations are checked against the same fixture files. Models get custom (de)serialization producing the flat `__`-prefixed object. A `format` integer (current `2`) in the manifest and in each payload lets newer formats be refused.

**Tech Stack:** Rust (serde, serde_json, indexmap, sha2, egui app), Flutter/Dart (GetX, crypto package, flutter_test).

**Spec:** `docs/superpowers/specs/2026-10-21-self-describing-entries-design.md` (read it before any task).

## Global Constraints

- Never use the em dash character in code, comments or docs; use `-`.
- Code and comments in English. Public functions documented (rustdoc / dartdoc). Constants UPPERCASE with `_`.
- Early exits at the top of functions, one-liners when possible.
- Metadata keys start with `__`; a field label or key starting with `__` is rejected.
- Field types: `text`, `password`, `url`, `date`, `number`, `section`, `file`. `password` defaults to `sensitive: true`. No `url` boolean any more.
- `__created` / `__updated`: integer ms since epoch UTC. `__updated` replaces `lastModified` for entries.
- Current data format: `DATA_FORMAT = 2`; missing `format` means `1`.
- Refusal message (exact copy): `Synced data was written by a newer version of Paranoid: update the app.`
- File names (local and Drive) unchanged. No `__template` metadata. No `customFields`.
- After each task: commit only the files touched, no AI attribution lines, never `--no-verify`. Append a short entry to `CHANGES.md` (root) in the final task.
- Every commit must compile: `cd desktop-rs && cargo build --workspace --all-targets` for Rust, `flutter analyze` with no errors for Dart. If a task cannot compile on its own (the model change breaks callers owned by later tasks), keep going with the next tasks and commit them together once it compiles and tests pass. Never delete or `#[ignore]` / `skip` existing tests: adapt them.
- Rust checks: `cd desktop-rs && cargo test -p paranoid-core && cargo clippy --all-targets -- -D warnings` (clippy only if the repo CI uses it; check `.github/workflows/desktop-rs.yml`). Dart checks: `flutter analyze && flutter test`.

## Review Focus

1. A v1 entry whose template is missing, or whose values reference unknown field ids: every non-empty value must survive as `Field N` (text, sensitive). Pinned in Task 2 / Task 7 fixtures.
2. Two fields whose labels slugify to the same key, or labels made only of symbols / emoji / accented letters (`"Pässwort"`, `"!!!"`): keys must be unique, non-empty, never start with `__`. Pinned in Task 1 / Task 6 tests.
3. An entry JSON where `__fields` and the field objects disagree (missing / extra keys): reading must not crash and must not drop a field object. Pinned in Task 1 / Task 6 tests.
4. Remote payload with `format: 3`: sync refused with the exact message, nothing uploaded, local data untouched. Pinned in Task 3 / Task 8 tests.
5. Equal `__updated` on both sides with different content: both languages pick the same winner. Pinned by a shared tie-break fixture in Task 2 / Task 7.

---

## Shared decisions referenced by many tasks

**Key generation** `make_key(label, existing_keys) -> key`: lowercase the label; replace every run of chars outside `[a-z0-9]` with `_`; trim leading/trailing `_`; empty -> `field`; if taken, append `1`, `2`, ... (first free). Accented letters are outside `[a-z0-9]` (no transliteration): `"Pässwort"` -> `p_sswort`.

**Label validation** `validate_label(label) -> error?`: trimmed label empty -> `"Label is required"`; starts with `__` -> `"Labels cannot start with __"`.

**Migrated label** from a v1 field name: replace `_` with space, then first letter upper-case and the rest lower-case (same as GetX `capitalize`). `imap_port` -> `Imap port`.

**v1 type conversion:** `text` + `sensitive: true` -> `password`; any non-`url` type with `url: true` -> `url`; otherwise unchanged. `sensitive` and `required` copied; `password` always ends with `sensitive: true`.

**v1 entry migration order:** template fields (template order) then `customFields` (their order); a field is copied only when `values[id]` is a non-empty string; a `section` field is copied only if at least one copied non-section field follows it before the next section; then orphans: every remaining non-empty value (key not consumed above, in `values` order) becomes `{label: "Field N", type: "text", sensitive: true, required: false}` with N = 1, 2, ... Keys are generated from the migrated label with `make_key`. If the entry has no `icon` / `iconColor`, take the template's. `__created = __updated = lastModified`. `workspaceIds` default `[]`. Unknown top-level v1 keys are dropped.

**v1 template migration:** keep `id`, `name`, `icon`, `iconColor`, `preferred`, `lastModified`, unknown keys; each field -> `{label, type, sensitive, required}` (migrated label + type conversion), field `id` dropped.

**Tie-break** (equal `__updated`, both present): compute `sha256_hex(canonical(entry))` for each side; the greater hex string wins. `canonical` is the UTF-8 string:
```
title + "\n" + (icon or "") + "\n" + (iconColor or "") + "\n" + sorted(workspaceIds).join(",") + "\n"
then for each key in __fields order: key "\t" label "\t" type "\t" value "\t" (sensitive?"1":"0") "\t" (required?"1":"0") "\n"
```

**Fixtures** (plain JSON, shared): `desktop-rs/fixtures/migration/`
- `v1_vault.json` (`{"entries":[...]}`), `v1_templates.json` (`{"templates":[...]}`): cover template entry, entry with customFields, empty values, missing template, unknown value ids, section with and without content, `url: true` text field, entry without icon.
- `v2_vault.json`, `v2_templates.json`: expected output, with `"format": 2` at the top level.
- `tiebreak.json`: `{"a": <v2 entry>, "b": <v2 entry same __id and __updated>, "winner": "a"|"b"}` (winner computed once by the Rust implementation, then asserted in both).

---

### Task 1: Rust models for self-describing entries and templates

**Files:**
- Modify: `desktop-rs/crates/paranoid-core/src/model/field.rs`, `entry.rs`, `template.rs`, `mod.rs`
- Test: `desktop-rs/crates/paranoid-core/tests/entry_format.rs` (new)

**Interfaces:**
- Produces:
  - `FieldType` consts gain `PASSWORD = "password"`; `ALL` lists all 7 types (UI names: Section Title, Text, Password, URL, Date, Number, File).
  - `pub struct EntryField { pub label: String, pub field_type: String, pub value: String, pub sensitive: bool, pub required: bool, pub extra: Extra }` (serde: `type` rename, `extra` flatten).
  - `pub struct TemplateField { pub label, pub field_type, pub sensitive, pub required, pub extra }` with `TemplateField::new(label, field_type) -> Self` (sensitive = type is password).
  - `FormTemplate.fields: Vec<TemplateField>`; `FieldDescription` is deleted.
  - `pub struct VaultEntry { pub id, pub title, pub icon: Option<String>, pub icon_color: Option<String>, pub workspace_ids: Vec<String>, pub created: i64, pub updated: i64, pub fields: IndexMap<String, EntryField>, pub meta: Extra }` with hand-written `Serialize`/`Deserialize` producing the spec JSON (`meta` = unknown `__` keys, preserved; `__fields` derived from `fields` order on write).
  - `pub fn make_key(label: &str, existing: &[&str]) -> String`, `pub fn validate_label(label: &str) -> Result<(), String>` in `model/field.rs`, re-exported.
  - `VaultEntry` methods: `new(title) -> Self`, `from_template(t: &FormTemplate, title: &str) -> Self` (copies fields with empty values, icon, icon color), `add_field(&mut self, label, field_type) -> Result<String, String>` (returns key), `rename_field(&mut self, key, label) -> Result<(), String>`, `set_field_type(&mut self, key, field_type)`, `remove_field(&mut self, key)`, `move_field(&mut self, key, new_index)`, `missing_required(&self) -> Vec<String>` (labels), `matches(&self, query) -> bool` (title, labels of non-empty fields, non-sensitive values), `touch(&mut self)` (sets `updated = now_ms()`).
  - `FormTemplate::from_entry(e: &VaultEntry, name: &str) -> Self`.

- [ ] **Step 1: Write failing tests** in `tests/entry_format.rs`:
  - `serializes_spec_shape`: entry with fields login/password/url -> JSON has `__id`, `__title`, `__fields == ["login","password","url"]`, `password.type == "password"`, `password.sensitive == true`, no `values`/`idTemplate`/`customFields` keys.
  - `roundtrip_preserves_unknown_meta_and_field_props`: input with `"__future": 1` and a field with `"hint": "x"` -> re-serialized JSON still contains both.
  - `fields_order_follows_dunder_fields`: input object keys in order b,a with `__fields ["a","b"]` -> `fields` keys `a,b`.
  - `tolerant_fields_list`: `__fields ["a","ghost"]` with objects a,b -> fields `a,b` (ghost ignored, b appended).
  - `make_key_cases`: `("Site URL",[])->"site_url"`, `("!!!",[])->"field"`, `("Pässwort",[])->"p_sswort"`, `("__x",[])->"x"`, `("Name",["name"])->"name1"`, `("Name",["name","name1"])->"name2"`.
  - `validate_label_cases`: `""`/`"  "` -> Err, `"__a"` -> Err, `"Login"` -> Ok.
  - `rename_keeps_key`, `set_type_password_sets_sensitive`, `set_type_from_password_keeps_sensitive`, `move_field_reorders`, `add_field_rejects_dunder`, `missing_required_lists_labels`, `from_template_copies_fields_and_icon`, `from_entry_drops_values`, `matches_skips_sensitive_values_but_matches_labels`.
- [ ] **Step 2: Run** `cd desktop-rs && cargo test -p paranoid-core --test entry_format` - expected: compile errors / FAIL.
- [ ] **Step 3: Implement the models** in the files above. `FormTemplate::defaults()` rewritten: website = Name(text), URL(url), Username(text), Password(password, required false); email = Email(text), Password(password), IMAP(text), SMTP(text), IMAP port(number), SMTP port(number). Keep `FormTemplate.duplicate()` (no field ids any more).
- [ ] **Step 4: Run** the new test file: PASS. The rest of the crate will not compile yet where it used the old API: fix only what is needed to compile in `store/vault.rs` (search uses `e.matches(query)`), leaving migration/sync/import for Tasks 2-4. Tests in `tests/` that rely on v1 JSON (`dart_roundtrip`, `vault_store`, `sync_engine`, `import_enpass`, `otp_backup`, `misc`) may be marked as failing only until Task 3/4; do not delete or `#[ignore]` them.
- [ ] **Step 5: Commit** `feat(core): self-describing entry and template models`.

### Task 2: Rust migration v1 -> v2 and shared fixtures

**Files:**
- Create: `desktop-rs/crates/paranoid-core/src/migrate.rs`, fixtures in `desktop-rs/fixtures/migration/`
- Modify: `desktop-rs/crates/paranoid-core/src/lib.rs`, `sync/merge.rs`
- Test: `desktop-rs/crates/paranoid-core/tests/migration.rs` (new)

**Interfaces:**
- Consumes: Task 1 models, `make_key`.
- Produces (in `paranoid_core::migrate`):
  - `pub const DATA_FORMAT: i64 = 2;`
  - `pub const FORMAT_TOO_NEW_MESSAGE: &str` = the exact refusal message.
  - `pub fn payload_format(v: &serde_json::Value) -> i64` (missing -> 1).
  - `pub fn migrate_v1(vault: &Value, templates: &Value) -> (Value, Value)` (pure, JSON in -> JSON out, outputs carry `"format": 2`).
  - `pub fn decode_payload(vault_json: &str, templates_json: &str) -> Result<Decoded>` with `pub struct Decoded { pub entries: Vec<VaultEntry>, pub templates: Vec<FormTemplate>, pub migrated: bool }`; returns `Error::Format(FORMAT_TOO_NEW_MESSAGE)` when either payload format > `DATA_FORMAT`; empty / missing templates JSON is allowed (treated as `{"templates":[]}`).
  - `pub fn tie_break_hash(e: &VaultEntry) -> String` (sha256 hex of the canonical string).
  - In `sync/merge.rs`: `pub fn merge_entries(local, remote, tombstones) -> Vec<VaultEntry>`: like `merge_by_timestamp` on `updated` but on equal timestamps the greater `tie_break_hash` wins.
- [ ] **Step 1: Write the fixtures** (v1 inputs per the Fixtures list above, v2 expected written by hand following the shared decisions).
- [ ] **Step 2: Write failing tests** in `tests/migration.rs`: `fixture_v1_migrates_to_v2` (`migrate_v1` output == parsed `v2_*.json`, structural `Value` equality), `decode_payload_marks_migrated`, `decode_payload_v2_not_migrated`, `decode_payload_refuses_format_3` (error string == `FORMAT_TOO_NEW_MESSAGE`), `orphans_become_sensitive_text_fields`, `merge_entries_tie_break_is_deterministic` (swap local/remote -> same winner), `tiebreak_fixture` (reads `tiebreak.json`; generate the fixture's `winner` from this implementation the first time, then keep it fixed).
- [ ] **Step 3: Run** `cargo test -p paranoid-core --test migration`: FAIL.
- [ ] **Step 4: Implement** `migrate.rs` and `merge_entries`.
- [ ] **Step 5: Run**: PASS.
- [ ] **Step 6: Commit** `feat(core): v1 to v2 data migration with shared fixtures`.

### Task 3: Rust persistence, backup and sync use format 2

**Files:**
- Modify: `desktop-rs/crates/paranoid-core/src/store/vault.rs`, `backup.rs`, `model/manifest.rs`, `sync/engine.rs`
- Modify tests: `tests/dart_roundtrip.rs`, `tests/vault_store.rs`, `tests/sync_engine.rs`, `tests/sync_runtime.rs`, `tests/otp_backup.rs`, `tests/misc.rs`, `desktop-rs/fixtures/flutter_vault/expected.json` (only the parts describing entries/templates)

**Interfaces:**
- Consumes: `decode_payload`, `DATA_FORMAT`, `merge_entries` (Task 2).
- Produces: `SyncManifest.format: i64` (serde default 1, written as `format`); `Vault::plain_files()` writes `{"format":2,"entries":[...]}` and `{"format":2,"templates":[...]}`; vault manifest written with `format: 2`.
- [ ] **Step 1: Write / adapt failing tests:**
  - `vault_store.rs`: `v1_vault_is_migrated_and_resaved_on_unlock` (write v1 fixture files encrypted, unlock, entries are v2, files on disk now have `"format":2`), `vault_refuses_local_format_3`.
  - `sync_engine.rs`: `remote_v1_is_migrated_and_uploaded_as_v2`, `remote_format_3_refused` (manifest or payload with `format: 3` -> `Err` with `FORMAT_TOO_NEW_MESSAGE`, backend received no upload, local entries unchanged), `entries_tie_break_on_equal_updated`.
  - backup (`otp_backup.rs` or new test): `restore_v1_backup_migrates`, backup export contains `"format":2`.
  - `dart_roundtrip.rs`: the Flutter fixture is v1, so it now asserts the migrated result; update `expected.json` accordingly.
- [ ] **Step 2: Run** `cargo test -p paranoid-core`: the new tests FAIL.
- [ ] **Step 3: Implement:** `load_all` reads `vault.enc` + `templates.enc` (or legacy `templates.json`) raw, calls `decode_payload`, sets `dirty = true` when migrated (unlock then re-saves, as for legacy files). `merge_remote`: check `remote.manifest.format > DATA_FORMAT` first, then `decode_payload(remote vault, remote templates)`, use `merge_entries` for entries; `same_as_remote` compares entries by `(id, updated)`; when the remote was migrated, never take the "pure pull" shortcut (it must be re-uploaded in v2). `check_for_updates` / `plan_sync`: a remote manifest with `format > DATA_FORMAT` returns the refusal error. `backup.rs` restore uses `decode_payload`; export writes the v2 shape. `template_in_use` removed.
- [ ] **Step 4: Run** `cargo test -p paranoid-core`: all PASS except `import_enpass` (Task 4).
- [ ] **Step 5: Commit** `feat(core): persist, back up and sync data format 2`.

### Task 4: Rust Enpass import without templates

**Files:**
- Modify: `desktop-rs/crates/paranoid-core/src/import/mod.rs`, `import/enpass.rs`
- Test: `desktop-rs/crates/paranoid-core/tests/import_enpass.rs`

**Interfaces:**
- Consumes: `VaultEntry::add_field`, `EntryField`.
- Produces: `apply_import` builds entries directly; `ImportSummary.templates_created` and `IMPORT_TEMPLATE_PREFIX` removed.
- [ ] **Step 1: Update tests:** imported entry fields follow source order, labels as in source, sensitive source fields -> type `password`, attachments appended as `file` fields, empty source values skipped, no template is created (`vault.templates` unchanged), duplicate-title policy tests still pass.
- [ ] **Step 2: Run** `cargo test -p paranoid-core --test import_enpass`: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test -p paranoid-core`: all PASS.
- [ ] **Step 5: Commit** `feat(core): enpass import writes self-describing entries`.

### Task 5: Desktop UI (egui)

**Files:**
- Modify: `desktop-rs/crates/paranoid-app/src/ui/entry.rs`, `ui/manage.rs`, `ui/import.rs`, `app.rs` (template icon fallback in the list goes away), any other compile fallout in `paranoid-app`.

**Interfaces:**
- Consumes: Task 1 entry/template API, `validate_label`, `FieldType::ALL`.
- [ ] **Step 1: Entry view:** iterate `entry.fields`; section -> heading; password / sensitive -> masked with existing eye/copy widgets; url clickable; file as today.
- [ ] **Step 2: Entry edit:** single field list; per row: value input (password type gets show/hide eye), label edit, type combo (`FieldType::ALL`), sensitive and required toggles, up/down buttons, remove with confirmation. "Add field" (label + type) uses `add_field`; show `validate_label` errors inline; Save blocked with a message listing `missing_required()`. Save calls `touch()`.
- [ ] **Step 3: New entry** from template uses `VaultEntry::from_template`. Remove any "change template" control. Add a "Save as template" action (asks name, `FormTemplate::from_entry`, `vault.add_template`).
- [ ] **Step 4: Template manager:** edit `TemplateField` (label, type incl. password, sensitive, required; no url checkbox); delete no longer checks usage.
- [ ] **Step 5: Verify** `cd desktop-rs && cargo build && cargo test` pass, then run the app (`cargo run -p paranoid-app`) against a copy of a v1 vault (fixture) and check: entries visible, edit/add/reorder/rename/type-change/remove work, save as template works. Run `desktop-rs/tests/e2e/smoke.sh` if it runs headless.
- [ ] **Step 6: Commit** `feat(desktop-rs): edit self-describing entries, save as template`.

### Task 6: Dart models for self-describing entries and templates

**Files:**
- Create: `lib/models/entry_field.dart` (`EntryField`, `TemplateField`, `makeKey`, `validateLabel`)
- Modify: `lib/models/vault_entry.dart`, `lib/models/form_template.dart`, `lib/config/template_field_types.dart`; delete `lib/models/field_description.dart`
- Test: `test/models/entry_format_test.dart` (new)

**Interfaces:**
- Produces (mirroring Task 1):
  - `FIELD_TYPE_PASSWORD = "password"`; `templateFieldTypes` lists 7 types with the same UI names as Rust.
  - `class EntryField { String label; String type; String value; bool sensitive; bool required; Map<String, dynamic> extra; toJson(); EntryField.fromJson(Map) }`, `class TemplateField { label, type, sensitive, required, extra }`.
  - `String makeKey(String label, Iterable<String> existing)`, `String? validateLabel(String label)` (null = valid, else the same messages as Rust).
  - `VaultEntry`: `id`, `title`, `icon`, `iconColor`, `workspaceIds` (RxList, unchanged), `created`, `updated`, `LinkedHashMap<String, EntryField> fields`, `Map<String, dynamic> meta`; `VaultEntry({required String title})`, `VaultEntry.fromTemplate(FormTemplate t, String title)`, `String addField(String label, String type)` (throws `ArgumentError` with the validation message), `renameField`, `setFieldType`, `removeField`, `moveField(String key, int newIndex)`, `List<String> missingRequired()`, `bool match(String query)`, `void touch()`, `toJson()`, `VaultEntry.fromJson()`. `idTemplate`, `values`, `customFields`, `form` removed. `lastModified` removed (callers use `updated`).
  - `FormTemplate.fields` is `RxList<TemplateField>`; `FormTemplate.fromEntry(VaultEntry e, String name)`; `add({required String label, String type})`.
- [ ] **Step 1: Write failing tests** with the same names and assertions as Task 1 Step 1 (Dart naming: `serializes spec shape`, ...).
- [ ] **Step 2: Run** `flutter test test/models/entry_format_test.dart`: FAIL.
- [ ] **Step 3: Implement** models; default templates in `TemplateManager` / `AppStore.createTemplates` match Task 1's defaults.
- [ ] **Step 4: Run** the test: PASS. Fix compile fallout minimally (screens will be reworked in Task 10; it is acceptable that `flutter analyze` reports errors only in files owned by Tasks 8-10 until then, but `flutter test` for model tests must run).
- [ ] **Step 5: Commit** `feat(flutter): self-describing entry and template models`.

### Task 7: Dart migration v1 -> v2 against shared fixtures

**Files:**
- Create: `lib/models/data_migration.dart`
- Test: `test/models/data_migration_test.dart`

**Interfaces:**
- Produces: `const DATA_FORMAT = 2;`, `const FORMAT_TOO_NEW_MESSAGE` (exact copy), `class DataFormatTooNewException implements Exception`, `int payloadFormat(Map<String, dynamic>)`, `({Map<String, dynamic> vault, Map<String, dynamic> templates}) migrateV1(Map vault, Map templates)`, `DecodedPayload decodePayload(String vaultJson, String? templatesJson)` with `entries`, `templates`, `migrated`; `String tieBreakHash(VaultEntry e)`; `List<VaultEntry> mergeEntries(List<VaultEntry> local, List<VaultEntry> remote, List<Tombstone> tombstones)`.
- [ ] **Step 1: Write failing tests** reading `desktop-rs/fixtures/migration/*.json` (path relative to the project root): `fixture v1 migrates to v2` (deep equality with `v2_*.json`), `refuses format 3`, `orphans become sensitive text fields`, `tiebreak fixture picks the same winner as Rust`, `mergeEntries tie-break symmetric`.
- [ ] **Step 2: Run** `flutter test test/models/data_migration_test.dart`: FAIL.
- [ ] **Step 3: Implement** (sha256 via the `crypto` package already in `pubspec.yaml`).
- [ ] **Step 4: Run**: PASS.
- [ ] **Step 5: Commit** `feat(flutter): v1 to v2 data migration`.

### Task 8: Flutter persistence, backup and sync use format 2

**Files:**
- Modify: `lib/models/vault.dart`, `lib/models/template_manager.dart`, `lib/models/sync_manifest.dart`, `lib/sync/sync_engine.dart`
- Test: `test/sync/` (existing tests) plus `test/models/vault_format_test.dart` (new, pure functions only)

**Interfaces:**
- Consumes: `decodePayload`, `mergeEntries`, `DATA_FORMAT`, `DataFormatTooNewException`.
- Produces: `SyncManifest.format` (default 1 when missing, written as `DATA_FORMAT`); `Vault.entriesToJSON()` and `TemplateManager.save` write `"format": 2`; `TemplateManager.fromJSONAppend` accepts v2 templates only (v1 goes through `decodePayload`).
- [ ] **Step 1: Write failing tests** for the pure parts: `SyncManifest` round-trips `format`, missing -> 1; a helper `bool isFormatTooNew(SyncManifest m)`; sync-engine-level parse helpers (`_parseEntries` / `_parseTemplates` replaced by a testable `decodeRemote(String vaultJson, String templatesJson)` that throws `SyncException(FORMAT_TOO_NEW_MESSAGE)` on format 3).
- [ ] **Step 2: Run**: FAIL.
- [ ] **Step 3: Implement:** `loadVault` reads raw entries JSON and raw templates JSON, calls `decodePayload`, fills both, and calls `saveVault(force: true)` when `migrated`. `performSync` / `checkForUpdates`: refuse when the remote manifest format > `DATA_FORMAT` (throw `SyncException(FORMAT_TOO_NEW_MESSAGE)`, no upload); decode remote with `decodePayload`; merge entries with `mergeEntries` using `updated`; force upload when the remote was migrated. `backupImport` decodes `vault.json` + `templates.json` with `decodePayload` (templates still merged by id as today); export writes v2. `templateInUse` removed.
- [ ] **Step 4: Run** `flutter test`: PASS (existing tests adapted to the new model where they built entries).
- [ ] **Step 5: Commit** `feat(flutter): persist, back up and sync data format 2`.

### Task 9: Flutter import without templates

**Files:**
- Modify: `lib/import/import_service.dart`, `lib/import/import_models.dart` (summary)
- Test: `test/import/enpass_importer_test.dart` (+ service test if feasible without GetX store; otherwise extract a pure `VaultEntry buildEntry(ImportItem item)` and test it)

- [ ] **Step 1: Write failing tests** mirroring Task 4 Step 1.
- [ ] **Step 2: Run**: FAIL. **Step 3: Implement. Step 4: Run** `flutter test`: PASS.
- [ ] **Step 5: Commit** `feat(flutter): enpass import writes self-describing entries`.

### Task 10: Flutter UI

**Files:**
- Modify: `lib/screens/entry_view.dart`, `entry_edit.dart`, `template_choose.dart`, `template_edit.dart`, `template_field_edit.dart`, `template_manager.dart`, `home.dart` (if it uses template icons), `lib/controllers/entry_edit_controller.dart`, `lib/components/text_edit.dart` (eye toggle for password type if not already present).

- [ ] **Step 1:** Entry view renders `entry.fields` in order (section heading, masked sensitive with eye, url link, file). Labels shown as stored (no more `capitalize`).
- [ ] **Step 2:** Entry edit: single list with value, label rename, type dropdown, sensitive / required switches, reorder (`ReorderableListView`), remove with confirmation dialog, "Add field" dialog (label + type) with `validateLabel` errors; Save blocked with a snackbar listing `missingRequired()`; Save calls `touch()`. Follow `TEMPLATE.md` styles and `AppColors`.
- [ ] **Step 3:** New entry via `VaultEntry.fromTemplate`. "Save as template" action in entry view (name dialog, `FormTemplate.fromEntry`, add + save templates).
- [ ] **Step 4:** Template editor screens use `TemplateField` (label, type incl. password, sensitive, required; url checkbox removed); delete without usage check.
- [ ] **Step 5: Verify** `flutter analyze` (no errors, no new warnings) and `flutter test` pass; `flutter build linux` succeeds.
- [ ] **Step 6: Commit** `feat(flutter): edit self-describing entries, save as template`.

### Task 11: Wrap-up

- [ ] **Step 1:** Add a `CHANGES.md` entry (follow the existing style at the top of the file) describing the new entry format, migration, format refusal, UI changes.
- [ ] **Step 2:** Full verification: `cd desktop-rs && cargo test && cargo build --release -p paranoid-app`; `flutter analyze && flutter test`.
- [ ] **Step 3: Commit** `docs: changelog for self-describing entries`.
