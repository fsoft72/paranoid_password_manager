# Workspaces — Design Spec

**Date:** 2026-04-27
**Status:** Approved (pending implementation plan)
**Project:** Paranoid Password Manager (Flutter)

## 1. Summary

Add a "workspace" concept to the app. A workspace is a user-defined named group (e.g., "Personal", "Work", "Websites") that can be assigned to passwords (`VaultEntry`) and 2FA tokens (`OtpEntry`). The same entry can belong to multiple workspaces. The user can switch the app to view a single workspace at a time, or "All" for the unfiltered view. Workspaces can be created, renamed, and deleted; deleting a workspace removes its tag from entries but keeps the entries themselves intact.

## 2. Goals

- Let the user organize passwords and 2FA tokens into named groups.
- Support many-to-many entry ↔ workspace assignments.
- Persist workspaces in the same triple-AES-256-GCM encrypted format as the rest of the vault.
- Sync workspaces and assignments across devices via the existing Google Drive sync engine.
- Match the look and feel of the existing app (GetX reactive state, `TemplateManagerScreen` patterns, hardcoded English).

## 3. Non-Goals

- Workspace icons or colors. Workspaces are name-only in this iteration.
- Manual workspace ordering (drag-to-reorder). Sort is alphabetical, case-insensitive, with "All" pinned first.
- A synthetic "Unassigned" pseudo-workspace. Entries with empty `workspaceIds` appear only under "All".
- Default-seeded workspaces on first launch. The list starts empty.
- Per-workspace locks, sharing, or multi-user features.
- Localization. The app is English-only today; workspace strings are English-only.

## 4. Decisions Recap

| # | Decision | Choice |
|---|----------|--------|
| 1 | Workspace data model | Name only (no icon, no color) |
| 2 | Persistence & sync location | New encrypted `workspaces.enc`, synced like other vault files |
| 3 | Selection persistence across launches | Persist; fall back to "All" if the persisted workspace was deleted |
| 4 | Workspace ordering | Alphabetical, case-insensitive; "All" pinned first |
| 5 | Search behavior with workspace filter | Search scoped to the current workspace |
| 6 | Name uniqueness | Block duplicates (case-insensitive) and empty/whitespace names with snackbar error |
| 7 | Multi-workspace entries when filtering | Filter by "Work" shows every entry whose `workspaceIds` includes Work |
| 8 | Empty workspace UX / unassigned entries | Empty-state message; entries with `workspaceIds == []` appear only under "All" |
| 9 | Migration / backup format | No migration prompt (default to unassigned); backup adds optional `workspaces` section (forward-compatible) |
| 10 | Sync conflict on deleted workspace | Tombstone wins; deleted workspace IDs are silently stripped from entries |
| 11 | Workspace gestures | Long-press → Rename / Delete context menu, AND trailing `⋮` icon with same menu; tap-on-row selects |

## 5. Architecture

### 5.1 Layered structure

A new standalone `WorkspaceVault` mirrors the existing `Vault` and `OtpVault` classes. Each is responsible for one entity type, loads/saves its own encrypted file, and exposes Rx state. `AppStore` continues to be the composition root that holds references to all three vaults and the global selection state.

```
AppStore
 ├── Vault            (vault.enc        — passwords)
 ├── OtpVault         (otp.enc          — 2FA tokens)
 ├── WorkspaceVault   (workspaces.enc   — NEW)
 ├── tombstones       (tombstones.enc   — extended with workspace type)
 └── currentWorkspaceId : RxString      (NEW, '' = All, persisted locally per-device)
```

### 5.2 Data flow

- **Selection**: tapping a workspace in `WorkspaceSelectionScreen` writes `currentWorkspaceId` in `AppStore`. Both `HomeScreen` and `OtpListScreen` observe it via `Obx` and re-filter their lists reactively.
- **Assignment**: editing an entry adds/removes workspace IDs in the entry's `workspaceIds` list, saved on the next vault save.
- **Auto-assign on create**: when the user creates a new entry while a workspace is active, the new entry is initialized with `workspaceIds: [currentWorkspaceId]`. The user can uncheck it before saving.
- **Cross-vault deletion**: deleting a workspace removes it from `WorkspaceVault`, writes a tombstone, and strips the ID from every entry in both `Vault` and `OtpVault`. Each vault save remains atomic individually; if a partial failure occurs, the tombstone is the source of truth on next load/sync.

## 6. Data Model

### 6.1 New: `Workspace` (`lib/models/workspace.dart`)

```dart
class Workspace {
  final String id;            // uuid v4
  final RxString name;        // user-editable, unique case-insensitive
  final DateTime lastModified;
}
```

JSON-serializable (`toJson` / `fromJson`), matching the conventions in `FormTemplate`.

### 6.2 Modified: `VaultEntry` (`lib/models/vault_entry.dart`)

New field:

```dart
final RxList<String> workspaceIds;   // empty list = unassigned
```

`fromJson` defaults this to `[]` if the key is missing — that is the migration path for existing vaults (no migration prompt).

### 6.3 Modified: `OtpEntry` (`lib/otp/otp_entry.dart`)

Same new field as `VaultEntry`:

```dart
final RxList<String> workspaceIds;
```

### 6.4 New file: `workspaces.enc`

Same triple-AES-256-GCM format used by `vault.enc`. Initial content (or absent file, treated identically as empty):

```json
{
  "version": 1,
  "workspaces": []
}
```

Atomic write (temp file → rename), same as the other encrypted files. The file is created lazily on first `save()` after the user creates the first workspace.

### 6.5 Tombstones (`tombstones.enc`)

Extended to support a workspace entity type:

```json
{ "type": "workspace", "id": "<uuid>", "deletedAt": "<iso8601>" }
```

The existing tombstone reader/writer learns the new `type` value. On load/sync, a workspace tombstone instructs the device to strip that ID from every local entry's `workspaceIds`.

## 7. Storage Layer

### 7.1 `WorkspaceVault` (`lib/models/workspace_vault.dart`)

Public API (mirrors `OtpVault`):

```dart
class WorkspaceVault {
  RxList<Workspace> workspaces;           // sorted alphabetically (case-insensitive)

  Future<void> load(Uint8List derivedKey);
  Future<void> save(Uint8List derivedKey);

  Future<Workspace> create(String name);
  Future<void>      rename(String id, String newName);
  Future<void>      delete(String id);    // cross-vault: writes tombstone + strips ID from entries

  Workspace? byId(String id);
  bool nameExists(String name, {String? excludeId});  // case-insensitive
}
```

Validation rules (used by `create` and `rename`):
- Trim input.
- Reject empty / whitespace-only names → throws `WorkspaceNameInvalidException`.
- Reject names that collide with an existing workspace (case-insensitive), excluding the workspace being renamed → throws `WorkspaceNameDuplicateException`.

### 7.2 Cross-vault delete

`delete(workspaceId)` performs, in order:

1. Remove the workspace from `WorkspaceVault.workspaces`.
2. Append `{type: "workspace", id, deletedAt}` to `tombstones.enc`.
3. Iterate `Vault.entries`; strip `workspaceId` from each `workspaceIds`.
4. Iterate `OtpVault.entries`; strip `workspaceId` from each `workspaceIds`.
5. Save `workspaces.enc`, `vault.enc`, `otp.enc`, `tombstones.enc`.

References to the other two vaults are passed in by the call site (e.g., `AppStore`), keeping `WorkspaceVault` decoupled from concrete vault classes for testability.

If `currentWorkspaceId` matches the deleted ID, reset it to `''`.

### 7.3 Sync integration

The sync engine in `lib/sync/` already replicates files generically. Required changes:

- Register `workspaces.enc` as another synced file (one-line addition to the sync file list).
- Tombstone replay learns the `workspace` type: when applying a remote workspace tombstone, strip the ID from every local entry in both vaults and remove the workspace from `WorkspaceVault` if still present locally.
- After tombstone replay, if `currentWorkspaceId` no longer exists, reset it to `''`.

## 8. UI

### 8.1 Entry point — folder icon in AppBar

On both `HomeScreen` and `OtpListScreen`, a new `IconButton` is added to the AppBar `actions:` list, **immediately to the left** of the existing `more_vert` (gears) menu.

- Icon: `Icons.folder_outlined` when `currentWorkspaceId == ''`, `Icons.folder` (filled) when a workspace is active. The fill state is a subtle indicator that filtering is on.
- Tap → `Get.to(() => WorkspaceSelectionScreen())`.

When a non-"All" workspace is active, the AppBar **title** displays the workspace name instead of the default app title. When "All" is active, the title reverts to the default.

### 8.2 `WorkspaceSelectionScreen` (`lib/screens/workspace_selection.dart`)

Mirrors `TemplateManagerScreen`.

**AppBar**
- Title: `"Workspaces"`.
- Back arrow returns to caller.

**Body** — vertical scrollable list:
1. **"All"** row, pinned first. Always present, never editable, never deletable. Trailing checkmark when `currentWorkspaceId == ''`.
2. User workspaces, alphabetical, case-insensitive. Each row:
   - **Tap** → `currentWorkspaceId = workspace.id`, persist, pop back to caller.
   - **Trailing**: checkmark when this workspace is the current one. Otherwise a `⋮` (more) icon revealing a menu with **Rename** and **Delete**.
   - **Long-press** → same Rename / Delete menu (gesture parity with the `⋮` icon).

**Empty state** (no user workspaces yet)
- Below the "All" row, centered helper text: `"No workspaces yet. Tap + to create one."`.

**FAB**
- Icon: `Icons.add`. Bottom-right.
- Tap → opens the **Create workspace dialog**.

### 8.3 Dialogs

**Create workspace dialog**
- Single text field (name).
- Submit calls `WorkspaceVault.create(name)`. On `WorkspaceNameInvalidException` / `WorkspaceNameDuplicateException`, show a snackbar error and keep the dialog open.

**Rename workspace dialog**
- Same single-field dialog, pre-filled with the current name.
- Submit calls `WorkspaceVault.rename(id, newName)` with the same validation/error handling.

**Delete confirmation dialog**
- Title: `"Delete workspace '<name>'?"`.
- Body: `"Entries assigned to this workspace will not be deleted. Only the workspace tag is removed."`.
- Buttons: Cancel / Delete.
- Confirming calls `WorkspaceVault.delete(id)` (cross-vault op). If `currentWorkspaceId == id`, reset to `''`.

### 8.4 Entry edit screens — workspace checkboxes

Both `EntryEditScreen` (`lib/screens/entry_edit.dart`) and `OtpEditScreen` (`lib/screens/otp_edit_screen.dart`) gain a new section at the **bottom of the form**, after all template/custom fields, before the FAB area:

- Section header (matching the existing section-field rendering): `"Workspaces"`.
- Below the header: a vertical list of `CheckboxListTile`, one per workspace from `WorkspaceVault.workspaces` (alphabetical).
  - `value: editingEntry.workspaceIds.contains(workspace.id)`.
  - Toggling adds/removes the ID from `editingEntry.workspaceIds`.
- If `WorkspaceVault.workspaces` is empty, the entire section is hidden.

The edit screen body is already a `ListView`, so vertical scrolling extends naturally to fit the workspace section regardless of how many workspaces exist.

### 8.5 List filtering — `HomeScreen` and `OtpListScreen`

Both screens currently filter by search query only. They gain workspace filtering, applied **before** search:

```
visibleEntries = allEntries
    .where((e) => currentWorkspaceId.isEmpty || e.workspaceIds.contains(currentWorkspaceId))
    .where((e) => matchesSearch(e, query))
    .toList();
```

The filter is reactive via `Obx` on `currentWorkspaceId`.

**Empty workspace state**: when the post-filter list is empty AND `currentWorkspaceId != ''` AND search query is empty, show: `"No entries in this workspace yet."`. The existing empty-vault state is unchanged.

### 8.6 Auto-assign on new entry

When the user creates a new password or 2FA token while `currentWorkspaceId != ''`:

- The new entry is initialized with `workspaceIds: [currentWorkspaceId]`.
- The workspace section in the edit screen reflects this (the corresponding checkbox is pre-checked).
- The user can uncheck it before saving.

When `currentWorkspaceId == ''`, new entries start with an empty `workspaceIds` list (unassigned).

## 9. Local Persistence (Selection State)

`currentWorkspaceId` is stored locally per-device, **not synced**. Implementation reuses whatever settings persistence the app already uses (e.g., `SharedPreferences`).

On startup:
1. Load `WorkspaceVault`.
2. Read persisted `currentWorkspaceId`.
3. If non-empty and no workspace with that ID exists in `WorkspaceVault`, reset to `''` (the "fall back to All" guard from Decision 3).

## 10. Backup / Restore

Following Decision 9 (Option B — optional workspaces section, forward-compatible).

**Export**:
- Existing sections unchanged.
- New optional `"workspaces": [...]` top-level section containing the full workspace list.
- Each entry's `workspaceIds` is included in its serialization (additive).

**Import**:
- If `"workspaces"` is present → restore into `WorkspaceVault`, replacing current workspaces.
- If absent → leave existing `WorkspaceVault` untouched; entries' `workspaceIds` defaults to `[]` if absent in entry JSON.
- Workspace IDs in imported entries that don't match any restored workspace are silently dropped (orphan cleanup).

This means restoring a backup made with an old app version is safe (workspaces and assignments are simply not present), and restoring a new backup on an old app version is safe (the old app silently ignores the unknown `workspaces` section and unknown `workspaceIds` field per entry).

## 11. Error Handling

Aligned with the existing `Vault`/`OtpVault` patterns:

- **Validation errors** (`WorkspaceNameInvalidException`, `WorkspaceNameDuplicateException`) → caught by the UI layer, surfaced as a snackbar. The dialog stays open for retry.
- **Encryption / decryption errors** during `load`/`save` → propagate up the same way `Vault.load()` does today. No silent swallowing.
- **Cross-vault save failure** during `delete` (e.g., `workspaces.enc` saved but `vault.enc` save fails) → the tombstone written in step 2 is the source of truth on next load/sync. Document this in the `delete` method's comment.

## 12. Testing

Mirror the existing `test/` patterns. Minimum coverage:

- `WorkspaceVault.create` — success, duplicate name, empty name, whitespace-only name.
- `WorkspaceVault.rename` — success, duplicate (excluding self), empty/whitespace.
- `WorkspaceVault.delete` — workspace removed, tombstone written, IDs stripped from `Vault` and `OtpVault` entries.
- `load` / `save` round-trip — encryption/decryption of `workspaces.enc`.
- `nameExists` — case-insensitivity, `excludeId` for self-rename.
- Tombstone replay — applying a workspace tombstone strips the ID from local entries.
- Backup round-trip — export then import preserves workspaces and entry assignments.
- Migration — loading an old `vault.enc` (no `workspaceIds` field) defaults each entry to `[]`.
- `currentWorkspaceId` startup guard — persisted ID that no longer exists falls back to `''`.

## 13. File Changes Summary

**New files**
- `lib/models/workspace.dart`
- `lib/models/workspace_vault.dart`
- `lib/screens/workspace_selection.dart`

**Modified files**
- `lib/models/vault_entry.dart` — add `workspaceIds`, update `toJson` / `fromJson`.
- `lib/otp/otp_entry.dart` — add `workspaceIds`, update `toJson` / `fromJson`.
- `lib/models/vault.dart` — extend tombstone read/write for `type: "workspace"`.
- `lib/config/store.dart` — add `workspaceVault`, `currentWorkspaceId` (with persistence and startup guard).
- `lib/screens/home.dart` — folder icon in AppBar, dynamic title, workspace filter, auto-assign on create, empty-workspace state.
- `lib/screens/otp_list_screen.dart` — same as above for OTP entries.
- `lib/screens/entry_edit.dart` — workspace checkboxes section at the bottom.
- `lib/screens/otp_edit_screen.dart` — same as above for OTP entries.
- `lib/sync/sync_engine.dart` — register `workspaces.enc` in the synced-files list; handle the new `workspace` tombstone type during replay (strip ID from local `VaultEntry` and `OtpEntry`, reset `currentWorkspaceId` if it matches).
- Backup import/export logic — add optional `workspaces` section and per-entry `workspaceIds` field.
