# Self-describing vault entries - Design Spec

**Date:** 2026-10-21
**Status:** Approved
**Project:** Paranoid Password Manager (Flutter app in `lib/` and Rust desktop app in `desktop-rs/`)

## 1. Summary

Today every vault entry is linked to a template (`idTemplate`). The entry only stores
values keyed by the template's field ids, and the form and the detail view read the
template to know labels, types and order. Extra fields live in `customFields`.

More than 80% of the entries end up being "custom" anyway, so the link brings complexity
and no value. The new model:

- **Templates only suggest the default fields** when the user creates an entry.
- **Each entry stores the full definition of its fields together with the values.**
  Once created, an entry lives on its own: editing or deleting a template never touches
  existing entries.

## 2. Goals

- An entry is self-describing: label, type, properties and value of every field are in
  the entry itself.
- When editing an entry the user can add, remove, rename, reorder fields and change
  their type.
- New field type `password` with an eye toggle to show / hide the value.
- Templates are still managed from the template manager, plus a new
  "Save as template" action on an entry.
- Existing vaults, remote sync data and backups are migrated automatically, copying the
  field definitions from the linked template.
- Flutter and desktop-rs read and write the same new format (they sync with each other).

## 3. Non-goals

- No link at all between entry and template after creation. No `__template` metadata.
- No propagation of template changes to entries.
- No per-field sync merge: sync stays per record (whole entry), last `__updated` wins.
- No support for mixed old / new versions syncing together. The user base is small,
  everybody updates.
- OTP entries, workspaces, tombstones, crypto and file names are unchanged.

## 4. Anti-goals (failure even if it "works")

- Losing any value during migration (local vault, remote sync data or backup restore).
- An old client overwriting the new remote data. Verified: an old client that cannot parse
  the remote entries aborts the sync and uploads nothing (it shows a misleading "sync
  password differs" message, which is acceptable).

## 5. Entry format (decided)

Example of a login entry as stored inside `vault.enc` (decrypted):

```json
{
  "__id": "11111111-1111-4111-8111-111111111111",
  "__title": "Example",
  "__icon": "web",
  "__iconColor": "#3E6AE6",
  "__workspaceIds": ["22222222-2222-4222-8222-222222222222"],
  "__created": 1700000000000,
  "__updated": 1700000002000,
  "__fields": ["login", "password", "url"],
  "login":    { "label": "Login",    "type": "text",     "value": "info@example.com", "sensitive": false, "required": false },
  "password": { "label": "Password", "type": "password", "value": "abc123",           "sensitive": true,  "required": true },
  "url":      { "label": "Site URL", "type": "url",      "value": "https://www.example.com", "sensitive": false, "required": false }
}
```

Rules decided with the user:

- **Metadata keys start with `__`.** Every other key is a field. The user can never create
  a field whose key or label starts with `__` (validation error in the editor).
- **`__fields`** is the ordered list of field keys. It is the only source of field order.
- **Duplicate keys** get a numeric suffix: `name`, `name1`, `name2`, ...
- **Field object:** `label`, `type`, `value`, `sensitive`, `required`.
- **Field types:** `text`, `password`, `url`, `date`, `number`, `section`, `file`.
  - `password` defaults to `sensitive: true`; its input has a show / hide eye toggle.
  - The old boolean `url` property is removed: URLs are the `url` type.
  - `section` is a heading; its `value` is an empty string.
  - `file` stores the base64 content in `value` (as today).
- **`sensitive`:** value hidden by default and excluded from search.
- **`required`:** saving is blocked while the field is empty.
- `customFields` no longer exists.

Builder's calls (marked, the user can override):

- `__created` / `__updated` are integers, milliseconds since epoch UTC (same unit as
  today's `lastModified`, which `__updated` replaces for sync merge).
- **Key generation:** the key is derived from the label once, when the field is created:
  lowercase, every run of characters outside `[a-z0-9]` becomes `_`, leading / trailing
  `_` trimmed, empty result becomes `field`, then the duplicate suffix rule. Renaming the
  label later does **not** change the key (sync is per record, so the key only needs to be
  unique inside the entry). Keys are never shown to the user.
- **Changing type keeps the value.** Switching to `password` sets `sensitive: true`;
  switching away from `password` leaves `sensitive` as it was.
- Removing a field asks for confirmation and deletes its value.
- Readers are tolerant: a field key present in the entry but missing from `__fields` is
  appended at the end; a key in `__fields` without a field object is ignored. Unknown
  `__` metadata and unknown field properties are preserved on round-trip (desktop-rs
  already keeps unknown keys through `extra`).
- `sensitive` and `required` are always written, even when `false`.

## 6. Template format

Templates keep their own file (`templates.enc`), their sync merge by `lastModified` and
their tombstones. Only the field shape changes, aligned with entry fields minus `value`:

```json
{
  "id": "website",
  "name": "website",
  "icon": "web", "iconColor": "#3E6AE6", "preferred": true, "lastModified": 1700000000000,
  "fields": [
    { "label": "Name",     "type": "text",     "sensitive": false, "required": false },
    { "label": "URL",      "type": "url",      "sensitive": false, "required": false },
    { "label": "Username", "type": "text",     "sensitive": false, "required": false },
    { "label": "Password", "type": "password", "sensitive": true,  "required": true }
  ]
}
```

- Template fields have no id and no key: the key is generated when the field is copied
  into an entry.
- **Creating an entry from a template** copies the fields (with empty values), plus the
  template icon and icon color, into the new entry.
- **"Save as template"** (new, from an entry): asks for a name and creates a template with
  the entry's fields (label, type, sensitive, required), without values.
- Deleting a template no longer checks whether entries use it (`template_in_use` and the
  Flutter equivalent go away). The "change template" behaviour of the entry editor goes
  away too.
- Default templates (`website`, `email`) are rewritten in the new shape, the password
  fields with type `password`.

## 7. Format version and sync

- The sync manifest gets a `format` integer. New format = `2`. Missing = `1` (old).
- The decrypted `vault.enc` payload gets the same `"format": 2` at the top level, next to
  `entries`. Same for `templates.enc`.
- When the new app finds remote data with a `format` **higher** than the one it knows, it
  refuses the sync with a clear message: "Synced data was written by a newer version of
  Paranoid: update the app." Nothing is uploaded.
- When it finds remote data in format `1`, it migrates it in memory (section 8), merges and
  uploads in format `2`.
- Builder's call: the same `format` marker is written in backups (`vault.json` /
  `templates.json` inside the zip) and in the local files; a local file or backup in a
  format newer than the app knows is refused with the same message.
- File names (local and on Google Drive) stay the same. Renaming them would make an old
  client believe the remote is empty and push its old data.

## 8. Migration (format 1 to 2)

Applied on: local vault load, remote sync payload parse, backup (zip) restore. After a
local migration the vault is saved immediately in format `2`.

Builder's call: an entry is always migrated with the templates that travel **in the same
payload** (local files for the local vault, remote `templates` for remote data, the zip's
`templates.json` for a backup). The migration stays a plain parse-time step. Two devices
may then migrate the same entry slightly differently (e.g. an unsynced template edit) with
the same `__updated`: to make them converge, the entry merge gets a deterministic
tie-break on equal `__updated` (e.g. compare the canonical JSON of the two entries and keep
the greater one), identical in Dart and Rust. No value is ever lost either way.

**Templates:**
- `name` of each field becomes `label`. Builder's call: the label is the name as the UI
  displays it today (check the current rendering, e.g. capitalization, and replicate it).
- Builder's call: `text` + `sensitive: true` becomes `password` (so old passwords get the
  eye toggle). `url: true` on a non-url type becomes type `url`.
- `id` of template fields is dropped.

**Entries:**
- Builder's call: if the entry has no icon / icon color, the template's ones are copied
  (desktop-rs currently falls back to the template icon in the list, so the list keeps
  looking the same).
- `id`, `title`, `icon`, `iconColor`, `workspaceIds` become `__id`, `__title`, `__icon`,
  `__iconColor`, `__workspaceIds`.
- `lastModified` becomes `__updated`; `__created` is set to the same value (the real
  creation time is unknown).
- Fields: first the fields of the linked template in template order, then the old
  `customFields` in their order (builder's call on the order). Each one gets key, label,
  type, sensitive, required from its definition (with the type conversions above) and the
  value from `values[fieldId]`. Template fields without a value (missing or empty
  string) are **not** copied (decided by the user). `section` fields are copied only if
  at least one non-empty field follows them before the next section.
- Builder's call for orphans (template missing, or a value whose field id is unknown):
  every remaining value becomes a `text` field with `sensitive: true` and label
  `Field 1`, `Field 2`, ... so nothing is lost and nothing secret is shown by accident.
- `idTemplate`, `values`, `customFields` are dropped.

The migration must be identical in Dart and Rust. A shared fixture (old vault in
`desktop-rs/fixtures/flutter_vault/` plus the expected migrated JSON) is checked by tests
on both sides.

## 9. UI changes (both apps)

- **Entry view:** renders the entry's own fields in `__fields` order. Sensitive values are
  masked with the eye toggle; `section` renders as a heading; `url` is clickable; `file`
  as today.
- **Entry edit:** single list of fields (no more template vs custom split). Per field:
  edit value, rename label, change type, toggle sensitive / required, remove (with
  confirmation), reorder (drag or up / down, follow each app's existing patterns). "Add
  field" asks label and type. Validation: label not empty, not starting with `__`,
  required fields filled.
- **New entry:** template chooser as today; the chosen template is copied into the entry.
- **Entry actions:** new "Save as template".
- **Template manager / template edit / template field edit:** same screens, new field
  shape and the new `password` type in the type list; the `url` checkbox goes away.
- **Search:** title, field labels and non-sensitive values (builder's call: align Flutter
  to the current desktop-rs behaviour, which already matches labels).

## 10. Import (Enpass)

Importers no longer create `Enpass - <category>` templates. Each imported item becomes a
self-describing entry: its fields in source order, attachments appended as `file` fields.
Sensitive source fields become `password`. The duplicate-title handling stays as it is.
The import summary drops `templates_created`.

## 11. Areas to touch (from recon, not exhaustive)

- Flutter: `lib/models/vault_entry.dart`, `field_description.dart`, `form_template.dart`,
  `template_manager.dart`, `vault.dart`, `sync_manifest.dart`, `lib/sync/sync_engine.dart`,
  `lib/config/template_field_types.dart`, `lib/import/import_service.dart`,
  `lib/screens/entry_edit.dart`, `entry_view.dart`, `template_choose.dart`,
  `template_edit.dart`, `template_field_edit.dart`, `template_manager.dart`,
  `lib/controllers/entry_edit_controller.dart`, backup export / import.
- desktop-rs core: `model/entry.rs`, `field.rs`, `template.rs`, `manifest.rs`,
  `store/vault.rs`, `sync/engine.rs`, `sync/merge.rs`, `backup.rs`, `import/mod.rs`,
  `import/enpass.rs`, fixtures and tests (`dart_roundtrip.rs`, `vault_store.rs`,
  `sync_engine.rs`, `import_enpass.rs`), `tools/dart_fixtures`.
- desktop-rs app: `ui/entry.rs`, `ui/manage.rs`, `ui/import.rs`.

## 12. Left to the builder

- Internal data structures (e.g. Rust custom serde over an ordered map, Dart model classes)
  as long as the JSON above is produced and read.
- Exact widgets and interactions for reorder / type change, following each app's existing
  UI conventions (`TEMPLATE.md` for Flutter).
- Order of the work and how to split Dart and Rust, keeping both apps buildable and tests
  green at each commit.
