# Optimization TODO

> Generated on 2026-04-27. Items sorted by importance.

## Critical

- [x] **Fix Google Drive query string injection** — `_remoteFolderName` and `fileName` are interpolated directly into Drive API query strings; an apostrophe in a user-chosen folder name breaks the query and could cause unexpected data access.
  - File(s): `lib/sync/google_drive_backend.dart` (lines 364, 383)

- [x] **Fix `firstWhere` without `orElse` in `FormTemplate.getByName`** — returns a nullable type but `firstWhere` throws `StateError` on no match instead of returning null; a synced entry referencing a deleted template will crash the app.
  - File(s): `lib/models/form_template.dart` (line 65)

- [x] **Fix force-unwrap in `VaultEntry.form`** — `getTemplate(idTemplate)!` throws if a synced entry references a deleted template; replace with a null-safe lookup returning a placeholder.
  - File(s): `lib/models/vault_entry.dart` (line 31)

- [x] **Fix fatal init error rendered outside MaterialApp** — when app init fails, `Text('Error: ...')` is returned with no `MaterialApp` wrapper, causing a red Directionality error screen instead of a readable message.
  - File(s): `lib/main.dart` (lines 64–66)

- [x] **Fix `Dismissible` keyed by entry title** — two entries with the same title cause a Flutter key collision crash; key should use `entry.id`.
  - File(s): `lib/screens/home.dart` (line 542)

## High

- [ ] **Split `AppStore` god object** — 786 LOC mixes settings, biometric auth, fast-unlock crypto, screenshot policy, lockout logic, sync wiring, OTP/workspace vaults, and navigation calls. Split into `SettingsStore`, `AuthStore`, and `SyncStore`.
  - File(s): `lib/config/store.dart`

- [ ] **Split `Vault` god class** — 943 LOC mixes entry storage, template management, tombstones, encryption/decryption, migrations, zip backup, file dialogs, and `Share` calls. Extract a `VaultRepository` for I/O and move backup/import UI into screen-level code.
  - File(s): `lib/models/vault.dart`

- [ ] **Move full-vault `dec3`/`enc3` to a `compute()` isolate** — triple-AES decrypt/encrypt of the entire vault JSON runs synchronously on the UI thread; on large vaults this causes visible jank and ANR risk.
  - File(s): `lib/models/vault.dart` (lines 414–454, 873–886), `lib/otp/otp_vault.dart` (line 144), `lib/models/workspace_vault.dart` (line 180)

- [x] **Fix `TextEditingController` created inside `build()`** — `_searchBar` and `promptForPassword` each create a new controller on every rebuild, leaking the previous one and registering duplicate listeners.
  - File(s): `lib/screens/home.dart` (lines 63–65, 387–388)

- [x] **Fix `TextEdit` component — mutable state in a `StatelessWidget`** — `TextEditingController` is created in the constructor of a `StatelessWidget` and never disposed; annotated with `// ignore: must_be_immutable`. Convert to `StatefulWidget`.
  - File(s): `lib/components/text_edit.dart` (line 23)

- [x] **Convert `MyApp` to `StatefulWidget`** — `WidgetsBindingObserver` is added inside the constructor of a `StatelessWidget`, causing multiple registrations on hot-reload and a permanent leak; requires `StatefulWidget` with `initState`/`dispose`.
  - File(s): `lib/main.dart` (lines 21–24)

- [x] **Fix OTP list 1-second full-list rebuild** — every second `_epochSecond.value` triggers a rebuild of the entire `OtpListScreen` `Obx`, re-generating TOTP for every entry including off-screen ones. Move the timer observable inside each row widget.
  - File(s): `lib/screens/otp_list_screen.dart` (lines 49–51, 298–301)

- [ ] **Remove `appStore` coupling from model layer** — `Vault`, `OtpVault`, `WorkspaceVault` all read/write `appStore` fields directly (derived key, directory, flags), making unit tests impossible without a full app boot. Pass dependencies via constructor.
  - File(s): `lib/models/vault.dart`, `lib/otp/otp_vault.dart`, `lib/models/workspace_vault.dart`

## Medium

- [x] **Extract `GradientBackground` widget** — an identical 8-line `Container(decoration: BoxDecoration(gradient: LinearGradient(...)))` block is copy-pasted into ~14 screens; extract once to a shared widget and remove ~400 LOC of duplication.
  - File(s): `lib/screens/home.dart`, `lib/screens/entry_view.dart`, `lib/screens/entry_edit.dart`, `lib/screens/otp_list_screen.dart`, `lib/screens/otp_edit_screen.dart`, and 9 others

- [x] **Extract `VaultSearchBar` widget** — search bar widget is duplicated nearly identically between `HomeScreen` and `OtpListScreen`; extract to a reusable `VaultSearchBar` component.
  - File(s): `lib/screens/home.dart` (lines 62–116), `lib/screens/otp_list_screen.dart` (lines 108–155)

- [ ] **Cache `AppIcons.getIconCategories()` result** — the category map is rebuilt from scratch on every icon dialog open; the source is static and should be computed once (lazy static or top-level `late final`).
  - File(s): `lib/icons.dart` (lines 22–38), `lib/components/icon_dialog.dart` (line 37)

- [ ] **Fix `HomeScreen` O(n²) `ListView.builder` itemBuilder** — each item iterates `for (final letter in letters)` and indexes into the grouped map; pre-flatten entries into a `[(sectionHeader | entry)]` list once per rebuild and index in O(1).
  - File(s): `lib/screens/home.dart` (lines 499–607)

- [ ] **Debounce search and coalesce vault saves** — search fires on every keystroke with no debounce; `saveVault` writes and encrypts 6 files on every single entry change with no coalescing. Add a 300 ms search debounce and a save queue.
  - File(s): `lib/screens/home.dart` (lines 64–66), `lib/models/vault.dart` (lines 539–561)

- [ ] **Unify clipboard auto-clear logic** — clipboard wipe is implemented twice with diverging code: `entry_view.dart` uses a cancellable `Timer`; `otp_list_screen.dart` uses a non-cancellable `Future.delayed`. Consolidate into a single cancellable helper.
  - File(s): `lib/screens/entry_view.dart` (lines 25–50), `lib/screens/otp_list_screen.dart` (lines 71–84)

- [ ] **Fix `templates` getter creating new `RxList` on every call** — `_templates.values.toList().obs` in `TemplateManager.templates` returns a fresh non-broadcast `RxList` on every access, breaking reactivity and leaking workers.
  - File(s): `lib/models/template_manager.dart` (line 21)

- [ ] **Extract `_writeEncryptedFile` / `_readEncryptedFile` helpers** — the triple-encrypt-to-tmp-then-rename pattern is copy-pasted across `Vault`, `OtpVault`, and `WorkspaceVault` save/load methods; consolidate into a shared utility.
  - File(s): `lib/models/vault.dart` (line 578), `lib/otp/otp_vault.dart` (line 113), `lib/models/workspace_vault.dart` (line 148)

- [ ] **Migrate navigation to `go_router`** — all navigation uses imperative `Get.to/off/offAll`; no route table, deep links, or route guards exist. `go_router` would enable autofill app-links, process-kill restoration, and `otpauth://` URI handling.
  - File(s): `lib/main.dart`, all `lib/screens/*.dart`

- [ ] **Replace `Get.context!` force-unwraps** — using `Get.context!` outside a build phase crashes the app; replace with `Get.overlayContext` or proper `BuildContext` passing.
  - File(s): `lib/screens/home.dart` (lines 67, 119, 200, 389, 411)

- [ ] **Extract duplicate workspace checkbox section** — the workspace assignment UI is copy-pasted verbatim between `entry_edit.dart` and `otp_edit_screen.dart`; extract to a `WorkspaceCheckboxList` widget.
  - File(s): `lib/screens/entry_edit.dart` (lines 302–355), `lib/screens/otp_edit_screen.dart` (lines 437–477)

## Low / Nice to have

- [ ] **Encrypt `templates.json`** — template names, field names, and icons are persisted in plain JSON on disk while the vault itself is triple-encrypted; apply the same encryption to `templates.json` for consistency.
  - File(s): `lib/models/template_manager.dart` (lines 131–133)

- [ ] **Remove unused dependencies** — `rsa_encrypt` appears in `pubspec.yaml` but has no imports in any Dart file; `flutter_fgbg` and `web` also appear unused. Remove to reduce build size and attack surface.
  - File(s): `pubspec.yaml`

- [ ] **Bump `flutter_lints` to ^4.0.0** — the project uses `flutter_lints: ^2.0.0`; Flutter 3.16+ ships v4. Upgrading surfaces new lint warnings that flag several of the issues above at compile time.
  - File(s): `pubspec.yaml`

- [ ] **Replace `SyncEngine._mergeByTimestamp` linear tombstone scan** — `firstWhere` over the tombstones list is called per entry during merge, making it O(n × t); build a `Map<String, Tombstone>` keyed by `'$type:$id'` once per merge call.
  - File(s): `lib/sync/sync_engine.dart` (lines 274–277)

- [ ] **Unify `withAlpha` / `withValues(alpha:)` color calls** — `config_screen.dart` uses `withValues(alpha:)` while `otp_list_screen.dart` uses `withAlpha`; pick one API and apply consistently.
  - File(s): `lib/config/store.dart`, `lib/screens/otp_list_screen.dart`, `lib/screens/config_screen.dart`

- [ ] **Suppress `saveJSON` plaintext file on toggle-off** — when the debug "save plain JSON" toggle is disabled, the previously written `vault.json` stays on disk indefinitely; auto-delete it when the toggle goes off.
  - File(s): `lib/models/vault.dart` (lines 509–513)

- [ ] **Plan removal of legacy MD5 / CBC encryption paths** — `buildKeyLegacy`, `encryptStringLegacy`, and the AES-CBC/SIC fallback in `dec3` are marked `@Deprecated` but have no sunset mechanism; schedule a format-version gate to drop them after a migration grace period.
  - File(s): `lib/utils.dart` (lines 294–313, 511–574)
