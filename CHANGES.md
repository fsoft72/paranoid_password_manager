# Changes

## 2026-12-25 - version 2.3.0 (Flutter app and desktop-rs)

- Version bumped from 2.1.1 to 2.3.0 in `pubspec.yaml`, `lib/config/version.dart` and `desktop-rs/Cargo.toml` (`Cargo.lock`); Android versionCode 101 (100 is already on Google Play).

## 2026-12-25 - Android: versionCode 100

- Bumped from 99 so the sync fixes can be uploaded to Google Play (version name still 2.1.1).

## 2026-12-25 - Flutter app: reliable sync, same rules as desktop-rs

- Root cause of "sync does nothing": going to background called `SyncScheduler.stop()`, and nothing started it again on resume, so polling, auto-push and "Sync Now" were silently ignored until the next unlock. The app now calls `pause()`; `onAppResumed()` resumes everything. A change still waiting for its debounce is pushed when the app goes to background.
- Errors stay visible until a sync succeeds (they disappeared after 8 seconds). A missing network is reported as offline and retried after 30 seconds; an expired Google sign-in, a full Drive and a missing sign-in have their own message.
- Interrupted uploads are completed after a restart: marker file `Paranoid/sync_upload.pending`, same as desktop-rs.
- Every upload is verified (SHA-256 and trash state of each file on Drive); a Drive folder moved to the trash is noticed.
- Locking the vault during a sync cancels it. Before, the sync key was wiped while in use and data could be uploaded encrypted with an all-zero key.
- Every Drive request has a time limit: a dead connection no longer blocks all later syncs. On mobile the silent Google sign-in is retried when it failed at startup, and a rejected token is renewed.
- "Sync Now" always shows a result, also when there is nothing to transfer.
- New tests: `test/sync/sync_robustness_test.dart` and more cases in `google_drive_requests_test.dart`.

## 2026-12-25 - desktop-rs: sync never reports a false success

- Root cause: 8 seconds after a failed sync (e.g. expired Google sign-in) the status went back to idle, shown as "Up to date". Errors now stay (red dot, message, suggested fix) until a sync really succeeds.
- Interrupted uploads: when an upload stopped after `vault.enc` but before `sync_manifest.json` and the app restarted, the merge found identical data and adopted the old manifest, so the other devices never saw the changes. A marker file (`sync_upload.pending` in the vault folder) now survives restarts and forces a full merge and upload.
- Every upload is verified: Drive is asked for the SHA-256 and the trash state of each file; a mismatch (damaged upload, another device writing at the same time, trashed folder) is an error and the data is uploaded again.
- The Drive folder is listed at every check, so a folder moved to the trash or recreated by another device is noticed.
- Sync enabled but not running (not signed in, keyring locked, no sync password) is shown with a red dot and an error at unlock instead of silently hiding the indicator.
- "Sync now" saves pending edits first and always ends with a visible result. Settings > Sync shows the last successful sync and the full error.
- Quit pushes pending changes before closing; the "Syncing..." window has a "Quit without syncing" button (the sync is completed at the next start).
- Network: 15 s connection timeout, upload timeout proportional to the size, no reuse of idle connections (they could hang after a suspend; this also fixes a flaky Drive test).

## 2026-12-15 - desktop-rs: window "x" now works on Wayland

- Root cause: winit's Wayland backend ignores `ViewportCommand::Visible(false)`, so hide-to-tray did nothing there (the tray "Quit" worked because it does not hide).
- `tray::hide_window` minimizes the window on Wayland (`WAYLAND_DISPLAY` set) and hides it elsewhere; `tray::show_window` restores it (visible, not minimized, focus). Used by the close button, tray hide/toggle and second-launch show.

## 2026-12-15 - desktop-rs: tray "Quit" no longer hangs with the window open

- Quit from the tray with the window hidden already exited at once (`process::exit`); with the window open it went through the normal eframe shutdown, which could freeze.
- A running sync is never cut short: `paranoid_core::sync::sync_busy()` (set while the worker is checking or transferring) makes Quit wait. With the window open it shows a modal "Syncing…" that blocks the whole window and closes the app as soon as the sync ends (also for the window close button when there is no tray); with the window hidden a background thread waits, then exits.
- `quit_now()` saves the vault and arms an 8 s watchdog that ends the process if shutdown stalls, but only once no sync is running; `on_exit` locks the vault and exits immediately instead of tearing down the tray and sync threads.

## 2026-12-15 - desktop-rs: created / updated dates in the entry detail

- The entry detail shows "Created: <date time>  -  Updated: <date time>" (local time, `YYYY-MM-DD HH:MM`) above the "Save as template" / "Edit" / "Delete" buttons, in a small dim grey (`theme::FAINT`). Missing timestamps show `-`.
- New dependency `chrono` (clock only) in `paranoid-app` for the local time conversion.

## 2026-12-15 - desktop-rs: sort order of the password list

- New sort menu next to the item count in the Passwords tab: "Alphabetical" (default, as before), "Newest first" (by creation time, newest on top) and "Recently updated" (by last modification, most recent on top). Ties fall back to the title.
- The choice is saved as `entry_sort` in the local settings (`EntrySort` in `paranoid-core/src/settings.rs`); it is not synced and older settings files load with the default.

## 2026-12-15 - desktop-rs: Google client embedded from .env by build.rs

- `paranoid-app/build.rs` now reads `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET` from the repository `.env` when `PARANOID_GOOGLE_CLIENT_*` are not set, so plain `cargo run` / `cargo build` embed the client too (before, only `scripts/build-paranoid.sh` did, and other builds reported "client ID / secret not configured").
- The Test Sync report explains how to embed the client when it is missing.

## 2026-12-15 - desktop-rs: "Test Sync" button

- Settings > Sync has a new "Test Sync" button. It runs `GoogleDriveBackend::diagnose()` on a worker thread and shows a step-by-step report: OAuth client, network reachability, stored sign-in (scopes, refresh token, expiry), forced token refresh, Drive account and storage quota, app folder, remote files and manifest, sync password.
- Each failed step shows the exact error (HTTP status and Google body, network cause chain) and, when recognised, a hint (`invalid_grant`, `invalid_client`, Drive API disabled, quota, DNS, timeout, TLS...). Steps that depend on a failed one are marked as skipped. "Copy report" puts the plain-text report in the clipboard.
- New `paranoid-gdrive/src/report.rs` (`DiagnosticReport`, `StepStatus`, `hint_for`) with unit tests; integration tests against the fake Drive server.

## 2026-12-10 - desktop-rs: release pipeline on the `publish` branch

- `.github/workflows/desktop-rs-release.yml` now runs on every push to `publish` (and manually), instead of on `desktop-v*` tags. It builds Linux (on ubuntu-22.04 for wider glibc compatibility), Windows and macOS and publishes the release `desktop-v<version>` with auto-generated notes; a new push with the same version overwrites the assets.
- New `desktop-rs/packaging/linux/build_deb.sh`: builds `dist/paranoid_<version>_amd64.deb` with `dpkg-deb` (binary in `/usr/bin`, desktop file, 256/512 hicolor icons; runtime GL/xkbcommon/Wayland/X11 libs declared because winit loads them with dlopen).
- All asset file names include the version (AppImage, deb, tar.gz, Windows zip, macOS zip and dmg).

## 2026-12-10 - desktop-rs: redesigned password generator

- New `ui/generator.rs` dialog (460 px wide): large monospace preview with digits and symbols tinted, strength meter and "Regenerate" button; "Length" section with the value, a custom slider (visible rail, accent fill, round knob, arrow keys), -/+ steppers and presets 12/16/20/24/32; "Characters" card with a short description of each set; "Cancel" / "Use password" footer, Escape closes.
- `generate_password` now limits symbols to one every 10 characters (at least one) and fills the rest with letters and digits, so passwords are easier to type; default length raised to 24 (`DEFAULT_GENERATED_LENGTH`).
- `strength_meter` moved from `ui/auth.rs` to `ui/widgets.rs` to be shared.

## 2026-12-06 - desktop-rs: version 2.1.1

- Workspace version bumped from 2.1.0 to 2.1.1 (`desktop-rs/Cargo.toml`, `Cargo.lock`) to match the Flutter app. The About page shows the new number.

## 2026-12-06 - desktop-rs: file fields keep the original file name

- Fixed: saving an attached file proposed the field label as file name. The name of the picked file is now stored in the field's `file_name` extra property (preserved on round-trip, ignored by the Flutter app) and used as the default name in the save dialog; it is removed when the file is cleared.
- Files attached before this change have no stored name and still fall back to the field label.

## 2026-12-06 - desktop-rs: fix CI clippy failures

- `tray.rs`: `TRAY_ID` is only used by the Linux backend, so it is now `cfg(target_os = "linux")` (dead-code error on Windows and macOS).
- `ui/manage.rs`: template field loop uses `iter_mut().enumerate()` (needless_range_loop on the newer clippy).
- `tests/sync_runtime.rs`: `startup_pull_does_not_upload...` was flaky (failed ~4 runs out of 5, always on CI). The default templates get a creation timestamp, so a vault created a millisecond after the remote one won the template merge and triggered an upload. The test now gives vault B the same templates as A.

## 2026-12-06 - desktop-rs: reliable field drag and drop in the entry editor

- Fixed: a dragged field sometimes landed above where it was dropped. The dashed drop zones that appeared on drag start shifted the whole list down, so the pointer ended up over a zone higher up. The layout no longer moves while dragging.
- The target slot now comes from the pointer height against the center of each field card; an accent insertion line shows where the field will land and the dragged card is tinted.
- On release the field goes exactly where the line was last shown (auto-scroll can no longer shift it by one slot); releasing away from the list, on the dragged card or with Escape cancels.
- Unit tests for the slot math and headless end-to-end tests that drive the real edit form with synthetic pointer events (every from/to pair, top/bottom, cancel, auto-scroll).

## 2026-11-15 - script/ moved to scripts/

- Moved `script/build-paranoid.sh` to `scripts/build-paranoid.sh`; `scripts/install.sh`, `.gitignore` and `desktop-rs/README.md` updated.

## 2026-11-15 - scripts/install.sh

- New `scripts/install.sh` (reports an existing install in the target and other copies in ~/.local/bin, /usr/local/bin, /usr/bin): builds the desktop-rs release (via `scripts/build-paranoid.sh`), generates a `.desktop` launcher named "Paranoid Password Manager" with the official app icon (256 and 512 px hicolor), and installs binary, icons and launcher. User install into `~/.local` by default, `--system` for `/usr/local` (sudo), `--uninstall` to remove.

## 2026-11-15 - desktop-rs: app logo on the login screen

- The generic lock tile on the login / create screen is replaced by the app logo (72 pt, rounded).

## 2026-11-15 - desktop-rs: app icon in the nav rail

- The "P" tile at the top of the nav rail is replaced by the app icon (same texture as the About page).

## 2026-11-15 - desktop-rs: new About page, flat menu

- About (`ui/about.rs`): app logo (rounded, with three breathing rings), name, tagline, version chip, three security tiles (zero knowledge, AES-256-GCM x3, PBKDF2 + HKDF), "Open on GitHub" and "Copy version info" (version, OS, arch for bug reports), licence and copyright. It uses the animated gradient / dust backdrop of the login screen over the whole detail pane (the 820 pt column cap does not apply to this page).
- The rail menu items are flat (tint on hover, no frames).

## 2026-11-15 - desktop-rs: login screen texts

- Title is "Paranoid Password Manager"; the Unlock / Create vault label is centred in the button; white copyright line centred at the bottom of the screen.

## 2026-11-15 - desktop-rs: crisper button labels

- Dark text on the light accent rendered fuzzy (egui's text blending is tuned for light-on-dark). The accent is now a deeper blue (`#3F6BDB`) with white labels (4.8:1), and the primary / danger buttons use the widget visuals for hover and press instead of repainting the label on top (it was drawn twice on hover). Removed the global `override_text_color`, so per-widget colours (e.g. the red "Delete") apply.
- `tests/e2e/smoke.sh` looks for the new accent colour.

## 2026-11-15 - desktop-rs: drag and drop to reorder fields

- Entry edit form: the up / down arrows are replaced by a grip handle on each field. While dragging, dashed drop targets appear between the fields (accent colour and "Drop here" under the pointer), a label follows the pointer, and the form auto-scrolls near its top / bottom edge. The two slots that would not move the field are hidden.

## 2026-11-15 - desktop-rs: animated login backdrop

- Login / create screen: diagonal dark-grey to dark-blue gradient (`ui/backdrop.rs`) with 90 drifting, twinkling dust particles of different sizes (bigger ones move faster). Repaints at about 30 fps only while the auth screen is shown.

## 2026-11-15 - desktop-rs: "Obsidian" UI redesign

- New design system in `theme.rs`: near-black neutral surfaces, one electric-blue accent, sharp corners (3 px controls, 4 px cards, 6 px windows) instead of the 10-18 px rounding. Text contrast checked: body 15:1, muted 5.3:1.
- Typography: IBM Plex Sans (regular / medium / semi-bold) and Plex Mono bundled in `assets/fonts` (SIL OFL); secrets and 2FA codes are monospace.
- Layout: the top bar is gone. A 64 px nav rail (Passwords, 2FA, Settings, Menu, Lock, sync dot) sits left of the list; the list header holds title, "+ New", search with magnifier and workspace filter. Detail column is capped at 820 pt.
- New `glyphs.rs`: vector line icons drawn with the painter (eye, copy, external link, key, token, lock, ...) replace emoji at the old call sites (`icon_button` maps the legacy strings).
- Buttons: solid accent primary with dark text, outlined danger, hairline default. Badges are rounded squares, chips are square-ish, toasts have a left status bar, the strength meter is segmented, 2FA rows show a time-left bar.
- `tests/e2e/smoke.sh` looks for the new accent colour.

## 2026-11-05 - desktop-rs + flutter: multi-line text fields (text area)

- New field type `textarea` ("Text Area" in the type pickers), identical in desktop-rs (`FieldType::TEXTAREA`) and Flutter (`FIELD_TYPE_TEXTAREA`).
- desktop-rs: the edit form shows a multi-line `TextEdit` (4 rows, scrolls beyond that); the entry view already wraps, so every line is shown. The Enpass importer maps `multiline` fields to `textarea` instead of `text`.
- Flutter: `TextEdit` gets a `multiline` flag (min 4 lines, grows with the text); the entry view no longer ellipsizes text areas.

## 2026-11-02 - desktop-rs: 2FAS import / export reachable from the 2FA tab

- The 2FAS JSON import / export already existed, but only in the ☰ menu. The 2FA tab now has an "Import / export" button next to "+ New token".

## 2026-11-02 - flutter: brighter footer icons

- The footer icons of the main list and of the 2FA list use `AppColors.FOOTER_ICON`, brighter than before but dimmer than the labels (`FIELD_LABEL`).

## 2026-11-02 - flutter: brighter alphabetic separators in the main list

- The letters of the section headers now use `AppColors.FIELD_LABEL`, same as the labels in the entry view.

## 2026-11-02 - flutter: brighter labels and icons in the entry view

- Field labels, section titles, tags caption, copy/show/favorite icons and the metadata lines were dark blue or dark grey on a dark background. They now use `FIELD_LABEL`, `FIELD_ICON` and `FIELD_META` from `AppColors`.

## 2026-10-30 - flutter: faster sync, same rules as desktop-rs

- The sync key is derived once per session and wiped on lock, instead of running PBKDF2 (about 5 s on a desktop) on every sync.
- `planSync` (same as desktop-rs `plan_sync`) decides from the manifests alone: nothing to do, push without downloading, or merge.
- Pure pull: when the merge result equals the remote data, nothing is uploaded and the remote manifest is adopted. Two devices no longer re-upload the same data to each other on every check.
- Uploads encrypt the in-memory data once, instead of decrypting `vault.enc` and encrypting it again. The uploaded manifest is a copy taken before reading the data, so a save during the upload is pushed by the next sync.
- Google Drive: one listing per sync cycle instead of one request per file, and each upload reuses the file ids.

## 2026-10-30 - flutter: update check works again in Android release builds

- `shared_preferences_android` 2.5.1 and `jni` 1.1.0 failed in release builds with `NoSuchMethodError: SharedPreferencesApiRegistrar.getAll`, because R8 renamed `kotlin.coroutines.Continuation`. `upgrader` reads its preferences first, so it stopped there and never checked for updates.
- Updated to `shared_preferences_android` 2.5.4 and `jni` 1.1.1 (via `pubspec.lock`, which is not versioned), which ship the R8 rules. Users on an older version see the update dialog again.

## 2026-10-30 - flutter: biometric login no longer asks for the password afterwards

- Creating a vault now stores the unlock key: biometric login enabled during creation stored nothing, because the key did not exist yet, so the next launch showed the fingerprint prompt and then the password.
- The fingerprint prompt at launch is shown only when there is a stored key to unlock with.
- A successful unlock also stores the key used by the fingerprint button of the lock screen, and the button now appears and disappears without restarting the app.

## 2026-10-30 - flutter: large vaults no longer freeze the app

- AES-256-GCM now uses `DartAesGcm` from the `cryptography` package instead of `encrypt` (PointyCastle), whose bit-by-bit GHASH made a triple encryption of 1000 entries take about 2 s on a desktop and many more on a phone. It is now about 12x faster and writes the same bytes, so the on-disk format and desktop-rs compatibility do not change (interop tests against `encrypt`, a NIST vector and the desktop-rs fixtures).
- Vault encryption and decryption (load, save, sync) run in a background isolate with `enc3Async` / `dec3Async`, so the UI stays responsive and Android no longer reports "isn't responding". The key is copied at the call: `lockSession` zeroes the live buffer in place, which could encrypt data under a wiped key.
- `saveVault` runs and encrypted file writes are queued: concurrent saves used to collide on the `.tmp` files and fail.
- Sync: every decryption happens before the merge, which stays free of `await`, so an entry added during a sync is not lost.
- Templates: the dirty flag is cleared before the write, so an edit made during a save is not forgotten.
- Unlock: after 100% the screen shows "Opening vault..." instead of a stuck bar.

## 2026-10-30 - flutter: entry tags

- Same `__tags` format and tie-break rule as desktop-rs: optional metadata, always lower case, trimmed and unique, also when read from disk.
- Entry view: tags are small buttons below the fields; tapping one goes back to the list filtered by that tag (search and workspace are cleared, the filter shows as a chip with a delete button). The search box also matches tags.
- Entry editor: real tag editor with suggestions, in place of the `TagInput` placeholder from `liwe3` that was never connected to the entry.

## 2026-10-30 - flutter: removed the Enpass import

- The Enpass import now lives only in desktop-rs. Removed `lib/import/`, `lib/screens/import_others_screen.dart`, the "Import from others..." menu item and their tests.

## 2026-10-30 - desktop-rs: entry tags, Enpass tags are no longer workspaces

- Entries have free-form tags (optional `__tags` metadata, written only when present; data format stays 2). Tags are always lower case, trimmed and unique, also when read from disk.
- The Enpass import stores Enpass tags (the export's `folders`) as entry tags and no longer creates or assigns workspaces. Overwriting a duplicate keeps the workspaces of the existing entry. Workspaces created by earlier imports are not converted. The import still creates no templates.
- Entry view: tags are shown as small buttons below the fields; clicking one lists every entry with that tag (search and workspace are cleared, the filter shows as a chip with an "x" above the list). The search box also matches tags. The entry editor adds and removes tags, with suggestions from the tags already in use.
- The sync tie-break hash includes the sorted tags on their own line, only when the entry has tags, so hashes of entries without tags do not change.
- Removed the legacy `work/scripts/enpass_import.py`, which still produced templates in the old format.

## 2026-10-21 - android: upgrade plugins that applied KGP

- Upgraded `no_screenshot` to ^2.0.1 and `shared_preferences_android` to 2.5.1 (via `pubspec.lock`), which no longer apply the Kotlin Gradle Plugin.
- `share_plus` and `package_info_plus` still apply KGP. Fixing them needs `share_plus` 13.x, which requires upgrading `flutter_secure_storage` to 11.x (win32 conflict), so it was left out.

## 2026-10-21 - android: migrate to built-in Kotlin

- Removed the `kotlin-android` plugin and `kotlinOptions` from `android/app/build.gradle`, and the `org.jetbrains.kotlin.android` plugin and `android.builtInKotlin=false` flag from the Gradle config. The JVM target is now set with a top-level `kotlin { compilerOptions }` block.
- Pinned the Kotlin Gradle Plugin to 2.3.20 through a `buildscript` classpath in `android/settings.gradle`, because the KGP bundled with AGP 9.0.1 (2.2.10) is below Flutter's minimum (2.2.20).
- Remaining KGP warning comes from third-party plugins (no_screenshot, package_info_plus, share_plus, shared_preferences_android).

## 2026-10-21 - desktop-rs: workspaces as tags

- Entry and token editors show only the assigned workspaces as tags, each with a small "x" to remove it, plus an input that suggests the other workspaces by name (click a suggestion or press Enter to add the first one). Replaces the checkbox list of every workspace. New widget `workspace_tags` / `tag_suggestions` in `ui/widgets.rs`.

## 2026-10-21 - Version 2.1.0

- desktop-rs workspace version bumped from 2.0.1 to 2.1.0, aligned with the Flutter app (already 2.1.0).

## 2026-10-21 - Self-describing vault entries, data format 2 (Rust + Flutter)

Entries no longer link to a template. Each entry stores its own fields: `__id`, `__title`, `__icon`, `__iconColor`, `__workspaceIds`, `__created` / `__updated` (ms UTC, `__updated` replaces `lastModified`), the ordered key list `__fields`, then one object per field (`label`, `type`, `value`, `sensitive`, `required`). Field types: `text`, `password` (new, eye toggle, always sensitive), `url`, `date`, `number`, `section`, `file`; the `url` checkbox is gone. Templates only suggest the fields of a new entry: editing or deleting a template never touches existing entries. `idTemplate`, `values` and `customFields` are gone.

- **Data format 2.** The sync manifest and the `vault` / `templates` payloads (local files, Drive, backups) carry `"format": 2`; a missing `format` means 1. File names are unchanged. Every device must be updated: an old app cannot read format 2 data.
- **Migration.** Format 1 data (local vault, remote sync data, backup zip) is migrated on read with the templates of the same payload, and the local vault is re-saved in format 2 at once. Template fields come first, then `customFields`; empty values are not copied; a section is kept only if a filled field follows it. Labels come from the old field names (`imap_port` -> `Imap port`); `text` + sensitive becomes `password`, `url: true` becomes type `url`. A value whose field definition is unknown (missing template, unknown field id) becomes a sensitive text field `Field 1`, `Field 2`, ..., so no value is lost. The default templates do not mark fields as required. Rust and Dart share the fixtures in `desktop-rs/fixtures/migration/`.
- **Format refusal.** Data in a format newer than 2 (manifest, payload, local files, backup) is refused with "Synced data was written by a newer version of Paranoid: update the app."; nothing is uploaded and local data is left untouched.
- **Sync.** On equal `__updated` both apps keep the same version (greater SHA-256 of a canonical string), and a local copy that wins the tie is uploaded so every device converges. The vault is written and uploaded before the templates (Drive: vault alone first, manifest last), so an interrupted save or upload can only leave a format 2 vault next to format 1 templates, which decodes fine.
- **Search.** Title, labels of filled fields and non-sensitive values. A `password` field is never matched by value, even with "sensitive" unticked.
- **UI (both apps).** The entry view renders the entry's own fields. The editor is a single field list: edit value, rename, change type, toggle sensitive / required, remove (with confirmation), reorder, "Add field" (label and type; a label cannot be empty or start with `__`). The editor works on a copy that is stored only on Save; leaving with unsaved changes asks "Discard changes?" (Discard / Keep editing). New entries still start from the template chooser; a new "Save as template" action turns an entry into a template. The Enpass importer creates self-describing entries instead of `Enpass - <category>` templates.

## 2026-10-16 - desktop-rs: auto-lock options up to 8 hours

The "Auto-lock after inactivity" setting now also offers 2, 3, 4, 5, 6, 7 and 8 hours.

## 2026-10-15 - desktop-rs: explicit Wayland + X11 support

`eframe` now lists the `wayland` and `x11` features explicitly (both were already pulled in by the defaults), so both backends are guaranteed; winit selects at runtime and `WINIT_UNIX_BACKEND=x11|wayland` forces one. The window sets `app_id` `paranoid` (matches `paranoid.desktop`, needed by Wayland compositors for the icon and grouping; X11 `WM_CLASS` unchanged) and a window icon. README documents runtime libraries and the override. Known limit: on Wayland, focusing a window from the tray may need xdg-activation and can be refused by the compositor.

## 2026-10-15 - desktop-rs: single instance, relaunching shows the running window

A second launch of `paranoid` no longer starts a new app. The first process binds `127.0.0.1:47615` (new `instance.rs`); a later launch finds the port taken, sends a "show window" request, gets an acknowledgement and exits. The running instance (visible or hidden in the tray) shows and focuses its window. If the port is held by something that does not answer, the guard is skipped. The guard is also skipped with `--data-dir` / `--config-dir` so test setups do not collide with the real app. `Tray::show_handle` exposes the show callback and keeps the tray hidden flag in sync.

## 2026-10-14 - android: fix release build with AGP 9 / Kotlin 2.3

Removed the legacy `buildscript` block from `android/build.gradle`: it still pinned Kotlin 2.1.0 and AGP 8.9.1, overriding the versions declared in `settings.gradle` (AGP 9.0.1, Kotlin 2.3.20) and failing Flutter's minimum Kotlin check (2.2.20). Upgraded the transitive `package_info_plus` from 4.2.0 to 9.0.1 (lockfile only), since 4.2.0 compiled against android-33 while its dependencies require compileSdk 34+. `versionCode` bumped to 89 by `do_publish.sh`.

## 2026-10-14 - desktop-rs: closing the window keeps the vault unlocked within the auto-lock period

Closing the window (hide to tray) no longer always locks the vault. When "Auto-lock after inactivity" is set, pending edits are saved and the vault stays unlocked: reopening from the tray within that period shows the vault without asking for the password. With "Never" the vault is locked on close as before. "Lock" and the tray "Lock now" still lock immediately. The inactivity check now runs before new input is recorded, so the events that come with reopening the window cannot restart an expired period (`app.rs`, `tray.rs`).

## 2026-10-14 - desktop-rs: refocus the master password field after a failed unlock

The password field is disabled while the key is derived, so it lost focus and a wrong password forced a click before retrying. `auth_screen` now requests focus again when the unlock job fails (`ui/auth.rs`).

## 2026-10-14 - Sync: an empty vault never replaces the data on Drive (Rust + Flutter)

After a sync password change the remote is replaced with local data. If the remote cannot be decrypted with the new key and the local vault is empty (no entries, no OTP), the replacement is now refused with an explicit error (`EMPTY_VAULT_REPLACE_REFUSED` / `EMPTY_VAULT_REPLACE_REFUSED_MESSAGE`) and the replace flag stays set.

Flutter had the same first-sync data loss as desktop-rs: `AppStore.setSyncPassword` marked the remote for replacement on the first password (`'' != hash`). It now does so only when a different password was already set. As in desktop-rs, the replace path downloads the remote first and merges it when it already decrypts with the current key; the decision lives in `decideReplaceRemote` (`lib/sync/sync_engine.dart`).

Tests: `replacing_remote_refuses_to_overwrite_it_with_an_empty_vault` (Rust), `test/sync/sync_password_test.dart` (`setSyncPassword`, `decideReplaceRemote`).

## 2026-10-14 - desktop-rs: first sync no longer wipes the data on Drive

Data loss: setting the sync password for the first time on a device (no previous hash stored) was treated as a password change, so `SECRET_SYNC_REPLACE_REMOTE` was set and the first sync uploaded the local, empty vault over the remote, overwriting every entry on Drive.

- `Session::set_sync_password` marks the remote for replacement only when a different, non-empty password was already stored.
- Defense in depth: `SyncRuntime` in replace mode first downloads the remote; if it decrypts with the current sync key it is not stale, so it is merged by the normal cycle instead of being overwritten.

Tests: `set_sync_password_marks_the_remote_only_when_it_changes` (updated), `replacing_remote_merges_when_it_is_already_under_the_new_password` (new).

## 2026-10-11 - desktop-rs: "Quit" in the main menu

The ☰ menu has a "Quit" entry (`Nav::Quit`). It shares `ParanoidApp::quit` with the tray "Quit": it closes the window for real instead of hiding it to the tray, and the vault is locked in `on_exit`.

## 2026-10-11 - desktop-rs: stale secrets.enc no longer shows "Wrong current password"

A `secrets.enc` left under an older vault key (password changed before the previous fix) made `FileSecrets::rekey` fail with `Error::AuthFailed` (from `dec3`), so the master password change was rolled back and reported as "Wrong current password". `FileSecrets` now reports an undecryptable file as `Error::Format` with the file path, and `rekey` moves such a file to `secrets.enc.stale` instead of failing (the sync password and Drive sign-in must then be entered again). Test: `file_secrets_rekey_moves_an_undecryptable_file_aside`.

## 2026-10-11 - desktop-rs: master password change no longer breaks sync

`secrets.enc` (file secret store used when the OS keyring is unavailable: sync password hash, Drive tokens) is encrypted with the vault key, but `change_password` did not re-encrypt it: after the next unlock the secrets were unreadable and sync could not start. New `SecretStore::rekey` (no-op by default; `FileSecrets` rewrites the file under the new key, `FallbackSecrets` delegates to both stores). `Session::change_master_password` calls it and restores the old password if rekeying fails. Tests: `file_secrets_rekey_rewrites_the_file_under_the_new_key`, `change_master_password_keeps_file_secrets_readable`.

## 2026-10-11 - desktop-rs: change master password, min length 5

New menu entry "Change master password" (`ui/password.rs`). `Vault::change_password(old, new)` checks the old password, picks a new salt, re-derives the key and re-saves every file (rolls back the in-memory key if the write fails). `Session::change_master_password` then notifies the sync worker; the remote is unaffected (it uses the independent sync key). Test: `change_password_reencrypts_and_rejects_wrong_old_password`.

Minimum master password length lowered from 12 to 5 in both desktop-rs (`MIN_PASSWORD_LENGTH`) and Flutter (`_MIN_PASSWORD_LENGTH`); upper, lower, digit and symbol are still required.

## 2026-10-11 - desktop-rs search matches field labels

`VaultEntry::matches` also matches the label (name) of every template or custom field that holds a non-empty value. Labels of sensitive fields match too (a label is not secret); sensitive values still never match. Labels of empty fields are ignored, so a query like "notes" does not return every entry of a template. Test: `search_matches_labels_of_filled_fields_only`.

## 2026-10-11 - build-paranoid.sh embeds the Google OAuth client

`script/build-paranoid.sh` now exports `PARANOID_GOOGLE_CLIENT_ID` / `PARANOID_GOOGLE_CLIENT_SECRET` from `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET` in the project `.env` (read without sourcing, never printed; variables already in the environment win). Fixes "Google client ID / secret not configured" when signing in from a binary built without them. Warns when the values are missing.

## 2026-10-11 - Mandatory sync password in desktop-rs

Same behaviour as the Flutter app: the vault key is never used for the remote any more (`sync_key_for(None)` returns `Error::SyncPasswordRequired`).

- Without a sync password `Session::start_sync` does not start sync (paused). Settings shows "Sync is paused: set a sync password to resume." and "Sign in with Google" is disabled until a password is set. The "Clear" button was removed.
- `Session::set_sync_password` stores the hash and, when it differs from the stored one, sets the secret `syncReplaceRemote`. `SyncRuntime::start_replacing_remote` then replaces the remote with local data on its first sync and deletes the flag only after the upload succeeded (retried otherwise, survives restarts).
- Tests: `sync_key_requires_a_sync_password_and_never_uses_the_vault_key`, `replacing_remote_overwrites_data_under_an_old_sync_password`, and session tests for the flag.
- Known: `wrong_sync_password_shows_error_without_losing_local_data` is flaky (fails on the previous commit too): the Error status is often replaced by Checking/Syncing before the test polls it. Not changed here.

## 2026-10-11 - Mandatory sync password for Google Drive sync (Flutter)

Sync used to fall back to the master-derived key when no sync password was set. That key changes on every master password change and KDF migration (new salt) and differs between devices, so the remote became undecryptable and multi-device sync could not work. The sync password is now required.

- `performSync` never uses the master key: without a sync password it throws `SyncException(SYNC_PASSWORD_REQUIRED_MESSAGE)`. The scheduler pauses sync and shows "Set a sync password in Config to resume sync" (persistent, no retry backoff).
- Connecting to Google Drive in Config requires a sync password. The "Remove" button was dropped, a password can only be replaced.
- Setting a different sync password sets the persisted flag `syncReplaceRemote`. The next sync replaces the remote with local data under the new key, then clears the flag (`AppStore.markRemoteReplaced`). The flag survives restarts, so an offline change still re-syncs later. Saving the same password again does nothing.
- Removed `canOverwriteStaleRemote` (the per-device workaround) and its test. Tests in `test/sync/sync_password_test.dart`.
- Existing installs without a sync password stay paused until one is set. Other devices must use the same password. desktop-rs is not changed yet.

## 2026-10-11 - Fix Google Drive sync issues (Flutter)

- Remote folder name field now saves on submit or focus loss, not on every keystroke. Before, each typed character reset the backend, restarted sync and created a Drive folder per prefix (`x`, `xp`, ...). Saving is skipped when the name is empty or unchanged.
- `performSync` now throws `SyncException` with a clear message when the remote vault cannot be decrypted (the sync password differs from the one used to write it). It used to return false and show a bare "Sync failed".
- "Last sync" in Config showed the last local edit (`manifest.lastModified`). New `AppStore.lastSyncAt` (persisted as `lastSyncAt`) is set by `markSynced()` on every successful sync or up-to-date check, and shown instead.

## 2026-10-11 - Import from others (Enpass JSON)

New "Import from others..." menu item in the Flutter app (`lib/import/`, `lib/screens/import_others_screen.dart`) and in desktop-rs (`paranoid-core/src/import/`, `ui/import.rs`). Imports an unencrypted Enpass JSON export. One template per Enpass category (named "Enpass - <category>", reused on re-import, missing fields are added), folders become workspaces (reused by name), attachments become file fields, trashed and archived items are skipped. Before importing the user picks what to do with entries that have the same title as one in the vault: overwrite (keeps the existing entry id), skip, or ask for each one (with "all" shortcuts). Parser tests in `test/import/` and `paranoid-core/tests/import_enpass.rs`.

## 2026-10-11 - Android toolchain upgrade (Flutter deprecation warnings)

Gradle wrapper 8.14 -> 9.1.0, AGP 8.11.1 -> 9.0.1, Kotlin plugin 2.2.20 -> 2.3.20. Bumped `upgrader` to ^13.7.0, `share_plus` to ^12.0.0 (moved to `SharePlus.instance.share(ShareParams(...))`), `mobile_scanner` to ^7.4.2 and refreshed `package_info_plus` (they pinned old compileSdk / Java 8). `no_screenshot` stays on 0.10.0: 1.x and 2.x do not compile with this setup. Remaining warning: Flutter asks to migrate to Built-in Kotlin (blocked by plugins that still apply KGP).

## 2026-10-11 - Fix Android release build

`do_publish.sh --force` failed on Flutter's minimum toolchain checks. Gradle wrapper 8.12 -> 8.14, AGP 8.9.1 -> 8.11.1, Kotlin plugin 2.1.0 -> 2.2.20. Kept the Flutter migrator opt-outs (`android.newDsl=false`, `android.builtInKotlin=false`). versionCode bumped to 85 by the publish script.

## 2026-10-11 - Hide empty fields in desktop-rs entry view

The read-only entry view now shows only fields that have a value. Section headers are shown only when followed by at least one visible field.

## 2026-10-09 - System tray for desktop-rs

New `tray.rs`: tray icon with Show / Hide, Lock now, Sync now, Quit. Closing the window hides it to the tray and locks the vault; left click on the icon toggles the window. Linux uses `ksni` (StatusNotifierItem, no native libs), Windows/macOS use `tray-icon` (not tested on those platforms). Without a tray host the app quits on close. `--no-tray` disables it.

## 2026-10-09 - Taller text inputs everywhere in desktop-rs

Added `widgets::input()` (single-line `TextEdit` with a larger inner margin) and replaced every direct `TextEdit::singleline` call with it, so all input fields share the same taller size.

## 2026-10-09 - Clearer field labels on desktop-rs

`field_label` now uses the lighter `theme::LABEL` color and 12pt size for better contrast.

## 2026-10-09 - Taller password fields on desktop-rs login

The master password (and repeat password) inputs in `ui/auth.rs` now use a larger vertical margin.

## 2026-10-09 - Build script for desktop-rs

Added `script/build-paranoid.sh`: builds the release version of `desktop-rs`
(`paranoid-app`) and installs the binary into `bin/paranoid`. `/bin/` is git-ignored.
## 2026-10-09 - Fix: Linux build on current Flutter beta

### Fixed
- `flutter build linux` failed because `material_design_icons_flutter`
  extends `IconData`, which is a final class in recent Flutter.
- Vendored a patched copy in `third_party/material_design_icons_flutter`
  (the icon map now uses plain `IconData` constants) and wired it through
  `dependency_overrides` in `pubspec.yaml`.

## 2026-10-09 - Docs: Google Drive sync audit checklist

### Added
- `VAULT-FIX.md`: checklist of robustness and security issues found while
  auditing the Google Drive sync (scheduler lifecycle, startup race,
  plaintext templates/tombstones on Drive, sync password KDF salt, merge and
  upload concurrency, missing tests).

## 2026-05-29 - Fix: sync only worked after closing/reopening the app

### Fixed
- Enabling or connecting sync mid-session (Settings -> Google Drive) left the
  background `SyncScheduler` in its initial `_stopped = true` state, because
  the scheduler is only started once per launch from `loading_screen` (and
  that early-returns when sync is not yet enabled at unlock time). As a result
  the "Sync Now" button/menu, autosync-on-change, and periodic polling all
  no-opped (`forceSyncNow` -> `_runSync` returns on `_stopped`;
  `notifyLocalChange` returns on `_stopped`) until the app was closed and
  reopened.
- `AppStore.setSyncConfig` now starts the scheduler when sync is enabled and
  stops it when sync is disabled, so manual and automatic sync work
  immediately within the same session (`store.dart`).

## 2026-05-29 - Feat: show/hide toggle and insecure-password switch on master password creation

### Added
- Eye (show/hide) toggle on both the new and confirm master password fields in
  `create_master_password.dart`. A single reactive `obscurePassword` state drives
  both fields so toggling one reveals both.
- "Allow insecure password" switch that bypasses the strength requirement when
  enabled. The Create Vault validation now skips the strength check when the
  switch is on (in addition to the existing `DEBUG_MODE` bypass), and the
  strength meter shows an "insecure passwords allowed" hint in that state.

## 2026-05-29 - Fix: yellow underline on the global sync indicator

### Fixed
- The top-right "Sync" pill showed Flutter's yellow "missing Material"
  double underline under its text. The indicator is mounted in
  `GetMaterialApp.builder` above the navigator, so it has no Material ancestor.
  Wrapped the pill in a transparent `Material` (`sync_activity_indicator.dart`).

## 2026-05-29 - Fix: Template Manager froze the app (setState-during-build loop)

### Fixed
- Opening the Template Manager froze the app on release builds (and threw
  `setState()/markNeedsBuild() called during build` on an `Obx`/`SliverList`
  in debug).
- Root cause: the `templates` getter in `template_manager.dart` sorted
  `vault.templates` - an `RxList` - **in place**. The getter runs inside the
  `Obx`/`ListView` build, so `.sort()` mutated the observable mid-build and
  fired a change notification, marking the `Obx` dirty during its own build.
  In release that became an infinite build->notify->build loop = frozen UI.
- The getter now sorts a `toList()` copy and returns a plain `List`; reading
  `vault.templates` via `toList()` still subscribes the `Obx`, so reactivity is
  preserved without mutating the list during build.
- The two post-`duplicateTemplate` refreshes now call `vault.templates.refresh()`
  (in event handlers - a safe context), not the (now non-Rx) getter result.
- The 2FA list was confirmed safe (its `search()` returns a copy); its earlier
  freeze was collateral from the already-locked UI.

## 2026-05-29 - Feature: global sync-activity indicator

### Added
- A small, non-interactive "Sync" pill in the top-right corner, shown while a
  sync is actively in progress (`SyncStatus.checking` / `SyncStatus.syncing`)
  and hidden otherwise (`lib/components/sync_activity_indicator.dart`).
- Mounted once via `GetMaterialApp.builder` in `lib/main.dart` (wrapped in
  `IgnorePointer` + `SafeArea`) so it appears on every screen without per-screen
  wiring and never intercepts touches.
- Startup sync already runs via `SyncScheduler.start()` after unlock - no change
  needed for that requirement.
- The existing `SyncStatusBanner` on the home and OTP-list screens is kept as-is
  (it still surfaces synced / error / offline states).
- Design: `docs/superpowers/specs/2026-05-29-global-sync-activity-indicator-design.md`.

## 2026-05-29 - Fix (real root cause): secure storage not surviving cold start

### Fixed
- Biometric and fast-unlock settings (and in fact ALL secure-storage values:
  settings, cached derived key, sync config/tokens) did not survive an app
  restart on Android. On-device logging proved writes succeeded and read back
  correctly in-session, but after a cold start every key read back `null` -
  with the hardware KeyStore healthy and auto-backup already disabled.
- Root cause: the default-options secure-storage file (`FlutterSecureStorage`)
  had been poisoned. A previous version wrote to that same default Android file
  with two incompatible backends (the RSA/KeyStore default vs. a second instance
  using `encryptedSharedPreferences: true`). Mixing backends on one file makes
  it readable in-session (in-memory cache) but unrecoverable on the next cold
  start. The earlier `sharedPreferencesName` isolation (below) stopped further
  contamination but could not repair the already-poisoned file.
- Moved all general-purpose secure storage to a fresh, dedicated file with a
  single consistent backend via `kSecureAndroidOptions`
  (`lib/config/secure_storage_options.dart`): `AppStore.secureStorage` and
  `GoogleDriveBackend._secureStorage`.
- Added a one-time migration (`AppStore._migrateLegacySecureStorage`) that copies
  any still-readable data from the old file into the new one on first launch,
  so installs with working storage keep their cached key and sync config while
  poisoned installs simply start clean. Vault entries are unaffected either way
  (they are decrypted from the typed master password, not from secure storage).
- Removed the temporary `BIODIAG` diagnostic logging.

## 2026-05-29 - Fix: biometric / fast-unlock settings not persisting (Android)

### Fixed
- "Enable biometric auth" and "Enable fast unlock" toggles were not saved
  across launches on Android.
- Root cause: the fast-unlock feature (commit a7fdc1c) added a second
  `FlutterSecureStorage` instance using `encryptedSharedPreferences: true`
  (Jetpack EncryptedSharedPreferences) while the default `secureStorage` -
  which stores those two boolean preferences - uses the RSA/AES KeyStore
  backend. Both defaulted to the same Android SharedPreferences file, and
  the two backends cannot read each other's entries. The resulting
  `InvalidKeyException`s were swallowed by the storage helpers, so writes
  silently no-op'd and reads fell back to defaults.
- Gave `_fastUnlockStorage` its own `sharedPreferencesName`
  (`paranoid_fast_unlock`) so the two backends no longer share a file
  (`lib/config/store.dart`).

## 2026-05-29 - Bump version to 2.1.0 + update About website

### Changed
- Version 2.0.1 -> 2.1.0 (`pubspec.yaml`, `lib/config/version.dart`).
- About dialog "Visit Website" link now points to
  https://www.paranoidpasswordmanager.com (`lib/screens/home.dart`).

## 2026-05-29 - Split utils.dart into focused crypto/ files

`utils.dart` (615 lines) mixed five concerns: KDF, AES-SIC, AES-GCM, sync
hashing, and deprecated MD5 helpers. Split by concern under `lib/crypto/`,
keeping `utils.dart` as a re-export barrel so no call sites changed.

### Added
- `lib/crypto/constants.dart` - shared sizes and scheme identifiers.
- `lib/crypto/kdf.dart` - PBKDF2 / HKDF derivation, isolate progress, salt
  generation, `hashSyncPassword`.
- `lib/crypto/aes.dart` - AES-SIC + AES-256-GCM primitives, nonce/IV/key
  wrappers, `encBytes3`/`decBytes3`.
- `lib/crypto/legacy.dart` - deprecated MD5 helpers + `toMD5`, isolated for a
  clean delete at the 3.0.0 legacy-decrypt sunset.

### Changed
- `lib/utils.dart` is now a barrel that re-exports the above and keeps the
  non-crypto `generateID()` (UUID v4).

### Notes
- Behavior-preserving (code moved verbatim); verified by the existing
  `utils_test.dart`, which imports through the barrel.

## 2026-05-29 - Drop dead dtInt parameter from Vault.mkEncCheck

`mkEncCheck(dynamic dtInt)` ignored its argument (format-4 GCM uses a random
nonce), and `saveMeta` passed a timestamp purely out of habit. Removed the
parameter; `_mkEncCheckLegacy` keeps its `dtInt` (it genuinely derives the
legacy SIC check from it).

## 2026-05-29 - Cleanups: status-pill helper, await backup save, drop dead field

### Changed
- `ConfigurationScreen`: extracted the duplicated green/orange status pill
  (sync-password status + Google sign-in status) into a `_statusPill({ok,
  message})` helper, removing two copies of the same container/icon/text block.
- `Vault.backupImport()` now `await`s `saveVault(force: true)` so the "Backup
  imported successfully" dialog only appears once the vault is persisted.

### Removed
- `AppStore.counter` - unused `RxInt` left over from the project template.

## 2026-05-29 - Perf: cache home list grouping + lighter search

Three related home-list optimizations:

### Changed
- `HomeScreen`: `groupedEntries` was re-iterating the full entry list and
  allocating a new map on every `Obx` rebuild (search keystrokes, sync-banner
  ticks). Folded the grouping into `_recomputeEntriesIfDirty`, cached as
  `_cachedGrouped` and invalidated by the same workers as `_cachedEntries`.
- `Vault.search()` now returns a plain `List<VaultEntry>` instead of an
  `RxList` (`.obs`); the only caller just iterates it, so the reactive wrapper
  was wasted allocation per keystroke.
- `HomeScreen` list rows now parse `colorFromHex(entry.iconColor)` once into a
  local (`entryColor`) instead of twice (icon background + shadow).

## 2026-05-29 - Perf: precompute particle layout on the lock screen

`_ParticlePainter` (the animated branding particles on `MasterPasswordScreen`)
reseeded `Random(42)` and rolled six `nextDouble()` values per particle on
every repaint of a continuously-running animation. Since the seed is fixed, all
that work produced identical values each frame.

### Changed
- Extracted a `_Particle` value type holding the size-independent constants
  (base position as canvas fractions, speed, radius, orbit amplitudes, phase).
- `_ParticlePainter` now generates these once per `particleCount` into a static
  cache (`_particlesFor`) and `paint()` only does the cheap per-frame trig.
- Hoisted the `Paint` allocation out of the draw loop (reused, color updated
  per particle).

### Notes
- Visually identical: same fixed seed, same RNG draw order, same math.

## 2026-05-29 - Dedupe secure-storage read boilerplate in AppStore.init()

`init()` had ~15 near-identical `try { x = await secureStorage.read(...) }
catch (e) { zprint(...) }` blocks. Collapsed them behind two helpers.

### Changed
- Added `AppStore._readSetting(key)` (read + log-and-swallow, returns null on
  error/absent) and `AppStore._writeSetting(key, value)` (write + log-and-
  swallow). `init()` settings reads are now one-liners with the default applied
  at the call site via `?? ...`.
- `inactivityTimeout` parse now uses `int.tryParse(...) ?? 0` so a corrupt
  value can't throw (previously guarded by the surrounding try/catch).
- Dropped the redundant try/catch around `checkIsMasterPasswordSaved()` (it
  already swallows its own errors).
- `deviceId` generate-and-persist now uses `_readSetting` / `_writeSetting`.

### Notes
- Behavior is preserved: each setting keeps its prior default on a missing or
  unreadable key (e.g. fast unlock stays ON, sync stays off).
- `init()` shrank from ~117 to ~60 lines.

## 2026-05-29 - Fix MyApp.build() side effects

`MyApp.build()` recreated the init future (`future: appStore.init()`) and ran
`appStore.createTemplates()` + `appStore.getVault()` on every build, with
`vault.vaultExists()` firing in the success branch each rebuild. Recreating the
future is a FutureBuilder anti-pattern that can re-trigger init on any rebuild.

### Changed
- Added a `late final Future<bool> _initFuture` cached in `initState`;
  `build()` now consumes it instead of calling `appStore.init()` inline.
- Moved `appStore.createTemplates()` into `initState` (runs once; in-memory
  only, no I/O).
- `vaultExists()` now runs in a `.then()` on the init future (once, after the
  app directory is set) instead of in the build body.
- Removed the now-unused `models/vault.dart` import.

## 2026-05-29 - Remove dead FTP sync UI

The Sync tab rendered a full "FTP Server" card (host / port / user / password /
path fields plus a "Sync Now" button) that only ever showed a "FTP sync not yet
implemented" snackbar. `ftpEnabled` was never persisted and no FTP backend
exists. Removed the misleading, non-functional UI.

### Removed
- `ConfigurationController`: the five `ftp*Controller` fields and `ftpEnabled`.
- `ConfigurationScreen._ftpSync()` and its call in `_syncTab()`.

### Changed
- Sync-password card help text no longer mentions FTP backups.

### Notes
- The abstract `SyncBackend` interface still lists FTP/WebDAV as possible
  *future* backends in its doc comments; that pluggable design is unchanged.

## 2026-05-29 - Refactor + fix: dedupe _migrateKdf re-encrypt block

`Vault._migrateKdf()` re-encrypted each vault file with four copy-pasted
read → dec3(old) → enc3(new) → `.tmp` → rename blocks. Collapsed them into a
single `_reEncryptFile(relPath, oldKey, newKey)` helper driven by a
`_ENCRYPTED_VAULT_FILES` list.

This also fixed a latent bug: the old block re-encrypted `vault.enc`,
`tombstones.enc`, `otp.enc`, and `workspaces.enc` but **not** `templates.enc`
(added later). After a KDF migration, `templates.enc` was left encrypted under
the old key, so the next `TemplateManager.load()` (which decrypts with the new
key) would fail. `templates.enc` is now part of the migrated set.

### Changed
- Added `Vault._reEncryptFile()` and the `_ENCRYPTED_VAULT_FILES` list;
  `_migrateKdf()` now loops over them.
- `templates.enc` is now re-encrypted during KDF migration.

### Tests
- `test/models/migrate_kdf_test.dart`: fakes a legacy (non-HKDF) vault on disk,
  opens it to trigger migration, and asserts every file - including
  `templates.enc` - is re-encrypted and decryptable with the new key. Verified
  to fail if `templates.enc` is dropped from the migrated set.

## 2026-05-29 - Fix: await createVaultDir() in saveVault()

`Vault.saveVault()` fired `createVaultDir()` without awaiting it, then
immediately wrote the templates / entries / tombstone / OTP / workspace
files into `Paranoid/`. On a fresh install (directory absent) this was a
race that could throw `PathNotFoundException` on the first save. The
master-password-change test reproduced it deterministically.

### Changed
- `Vault.saveVault()` now `await`s `createVaultDir()` before the first write.

## 2026-05-29 - Fix: master-password change was a silent no-op

Changing the master password from Settings did not actually change the
encryption key. `ConfigurationController.savePassword()` called
`setMasterPassword()` (which only stores the new password string in memory),
then re-saved `vault.meta` and `vault.enc` using the *old* `derivedKeyBytes`
and old `vaultSalt`. The vault stayed encrypted under the previous key, so the
new password never took effect and the old password still unlocked the vault.

### Changed
- Added `AppStore.changeMasterPassword(newPassword)`: generates a fresh salt,
  re-derives key material (current `PBKDF2_ITERATIONS` + HKDF) via
  `deriveAndCacheKey`, re-encrypts the entire vault from in-memory state with
  `Vault.saveVault(force: true)`, then refreshes the biometric
  (`updateBiometricKey`) and fast-unlock (`persistFastUnlock`) caches and
  clears the plaintext password.
- `ConfigurationController.savePassword()` now calls `changeMasterPassword`
  (awaited) and clears both password fields on success.

### Notes
- The in-memory vault data loaded at login is the source of truth, so the
  re-encryption does not require the old key.
- All sub-vault saves (templates, OTP, workspaces, tombstones) already pull
  `appStore.getDerivedKeyBytes()`, so they are transparently re-encrypted with
  the new key by the single `saveVault` call.

## 2026-04-27 — Fast unlock: gate cached-key unwrap behind biometric prompt

Fast unlock was bypassing biometric login entirely: when the user had
biometric enabled, the cached derived key was unwrapped silently on launch
(the wrap key only requires `first_unlock_this_device`), and the
`MasterPasswordScreen` — the only place the biometric button is rendered —
never appeared. Anyone able to unlock the device with the PIN could open
the vault.

### Changed
- `AppStore.tryFastUnlock()` now calls `LocalAuthentication.authenticate`
  with `biometricOnly: true` and `stickyAuth: true` before reading the
  cached blob, **only when** `enableBiometric` and `supportsBiometric` are
  both true. On decline / error / cancel it returns `false`, leaving
  `derivedKeyBytes == null` so `main.dart` routes to the regular
  `MasterPasswordScreen` (where the password field and biometric button
  are both available).

### Unchanged
- Users without biometric login keep the silent fast-unlock path.
- Wrap-key storage (`EncryptedSharedPreferences` / Keychain
  `first_unlock_this_device`) is unchanged; the gate is enforced at the
  application layer because `flutter_secure_storage` does not expose the
  Keystore `setUserAuthenticationRequired` / iOS `biometryAny` flags.

## 2026-04-21 — Fast unlock: silent vault opening via Keystore-cached key

Cold startup is dominated by PBKDF2-HMAC-SHA256 at the OWASP-2023 floor
(210,000 iterations) — 1.5–3.0 s on a mid-range phone. Users now opt in (by
default) to caching the PBKDF2-derived key in the platform secure enclave,
so subsequent launches skip PBKDF2 entirely and open in well under a second.

### Threat model
- Attacker with a sandbox dump / device backup but **not** device unlock:
  only ciphertext is visible. The wrapping key is held in
  `EncryptedSharedPreferences` (Android, Keystore-backed AES-256-GCM) or
  Keychain with `first_unlock_this_device` (iOS), and is hardware-bound —
  it never leaves the secure enclave.
- Attacker with only `vault.enc`: PBKDF2 brute-force surface is unchanged.
- Biometric enrollment change / passcode removal: Keystore/Keychain rotates
  the master key, unwrap fails, the stale blob is cleared, the user is
  routed back to the master-password screen.

### Added
- `AppStore.fastUnlockEnabled` (RxBool, default `true`) — user-controlled
  toggle exposed in the Security tab of ConfigurationScreen
- `AppStore.tryFastUnlock()` — unwraps the cached derived key on launch;
  populates `derivedKeyBytes` + `vaultSalt` so
  `Vault.checkMasterPassword()` skips PBKDF2 via the existing guard
- `AppStore.persistFastUnlock()` — wraps the current derived key under a
  per-install 256-bit AES-GCM wrap key held in the secure enclave; called
  from `LoadingScreen.fetchData()` on every successful unlock
- `AppStore.clearFastUnlock()` / `setFastUnlockEnabled(false)` — drop the
  blob and the wrap key on user opt-out or on stale-cache detection
- Dedicated `_fastUnlockStorage` `FlutterSecureStorage` instance with
  `AndroidOptions(encryptedSharedPreferences: true)` and
  `IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device)`
- `SETTING_FAST_UNLOCK_ENABLED`, `SETTING_FAST_UNLOCK_WRAP_KEY`,
  `SETTING_FAST_UNLOCK_BLOB` secure-storage keys

### Changed
- `main.dart` routing: cold launches go straight to `LoadingScreen` when
  `derivedKeyBytes` was restored during `AppStore.init()`, skipping the
  master-password screen entirely
- `AppStore.init()` now calls `tryFastUnlock()` when the setting is enabled
- `Vault.checkMasterPassword()` verify-failure branch now zeroes
  `derivedKeyBytes` / `vaultSalt` in memory and calls `clearFastUnlock()`,
  so a stale cached key cannot trap the user in an infinite retry loop
- `LoadingScreen.fetchData()` persists the freshly-validated key before
  clearing the password, seeding the fast-unlock blob

## 2026-04-21 — User-controlled screenshot policy

### Added
- `SETTING_ALLOW_SCREENSHOTS` secure-storage key and `AppStore.allowScreenshots`
  RxBool (default: `false`) — exposes the screenshot policy to the UI
- `AppStore.setAllowScreenshots(bool)` — persists the toggle and immediately
  applies FLAG_SECURE / app-switcher blur via `NoScreenshot.instance`
- `_applyScreenshotPolicy()` called at the end of `AppStore.init()` so the
  native flag matches the stored preference on every app start
- "Allow screenshots" switch in the Misc tab of ConfigurationScreen, with
  a descriptive hint and a red warning banner shown only when enabled

### Changed
- `main()` no longer calls `NoScreenshot.instance.screenshotOff()` at startup;
  the setting is now driven entirely by `AppStore.init()` based on the
  user's saved preference (defaults to OFF on first launch, matching the
  prior secure-by-default behaviour)

### Removed
- Hard-coded `no_screenshot` import from `lib/main.dart`

## 2026-03-16 — Seamless background Google Drive sync

### Added
- **SyncScheduler** (`lib/sync/sync_scheduler.dart`) — central coordinator for automatic
  background sync with debounced auto-push (5s after last local change), periodic polling
  (60s), app-resume immediate check, concurrency guard, and exponential backoff on failures
- **SyncStatus enum** — replaces boolean `syncAvailable`/`syncInProgress` with a richer
  state machine: `idle`, `checking`, `syncing`, `synced`, `error`, `offline`, `pendingPush`
- **SyncStatusBanner** (`lib/components/sync_status_banner.dart`) — thin, non-blocking,
  animated banner showing sync state at the top of HomeScreen and OtpListScreen
- **SyncCheckResult enum** on SyncEngine — `checkForUpdates()` now returns a typed result
  (`upToDate`, `remoteNewer`, `localNewer`, `firstSync`, `error`) instead of setting global state
- "Sync Now" item in HomeScreen overflow menu for manual trigger

### Changed
- **Vault mutations are no longer blocked**: removed `_syncGuard()` dialog from `addEntry()`,
  `delEntry()`, `duplicateTemplate()`, `templateRemove()` — remote changes are auto-pulled
  and merged in the background via entry-level last-write-wins
- **SyncEngine.performSync()**: no longer manages `syncInProgress` state or shows snackbar
  notifications — all UI feedback handled by SyncScheduler + SyncStatusBanner
- **SyncEngine.checkForUpdates()**: returns `SyncCheckResult` instead of setting reactive booleans
- **Vault.saveVault()**: gains `notifySync` parameter; notifies SyncScheduler after save
  (skipped when called from sync engine to avoid recursion)
- **OtpVault.save()**: gains `notifySync` parameter; notifies SyncScheduler so OTP changes
  trigger auto-push
- **App lifecycle** (main.dart): `resumed` calls `syncScheduler.onAppResumed()` for immediate
  check; `paused` calls `syncScheduler.stop()` to save battery
- **LoadingScreen**: replaced `syncEngine.checkForUpdates()` with `syncScheduler.start()`
- **AppStore.lockSession()**: stops the sync scheduler and resets status to idle
- **ConfigScreen**: "Sync Now" button calls `syncScheduler.forceSyncNow()` instead of
  `syncEngine.performSync()` directly; spinner reacts to `SyncStatus.syncing`

### Removed
- `syncAvailable` and `syncInProgress` reactive booleans from AppStore
- `_SyncButton` pulsing yellow widget from HomeScreen bottom bar
- `_syncGuard()` blocking dialog from Vault
- `_showSuccess()` and `_showError()` snackbar methods from SyncEngine

### Files Changed
- `lib/config/store.dart` — SyncStatus enum, syncScheduler field, replaced sync booleans
- `lib/sync/sync_scheduler.dart` — new
- `lib/sync/sync_engine.dart` — SyncCheckResult enum, refactored checkForUpdates/performSync
- `lib/models/vault.dart` — removed _syncGuard, notifySync param on saveVault
- `lib/otp/otp_vault.dart` — notifySync param on save
- `lib/components/sync_status_banner.dart` — new
- `lib/screens/home.dart` — SyncStatusBanner, removed _SyncButton, Sync Now menu item
- `lib/screens/otp_list_screen.dart` — SyncStatusBanner
- `lib/screens/loading_screen.dart` — syncScheduler.start()
- `lib/screens/config_screen.dart` — syncScheduler.forceSyncNow(), SyncStatus.syncing check
- `lib/main.dart` — lifecycle hooks for syncScheduler

## 2026-03-15 — Code quality and performance cleanup

### Fixed
- **BUG**: "Remove all tokens" now creates tombstones so deletions propagate via sync
- **LEAK**: `TextEditingController` in OTP list search bar was re-created every second
- **PERF**: `_sanitizeBase32` O(N²) → O(N) via RegExp instead of per-char `contains`
- **PERF**: OTP edit preview no longer allocates a UUID every second
- **PERF**: Google Drive sync fetches/uploads files in parallel instead of sequentially

### Refactored
- Extracted `colorFromHex()` utility replacing 7 duplicate hex-color parsing expressions
- Added tombstone type constants (`TOMBSTONE_TYPE_ENTRY/TEMPLATE/OTP`) replacing raw strings
- Unified three near-identical merge functions into generic `_mergeByTimestamp<T>()`
- Added `OtpVault.clearAll()` and `replaceAll()` for safe bulk mutation with tombstones
- Replaced inline `_showError` in OTP edit screen with shared `showSafeSnackbar`

## 2026-03-15 — 2FA/OTP Token Management

### Added
- **OTP token vault** — full TOTP token management alongside passwords
- **Data layer** (`lib/otp/`):
  - `otp_entry.dart` — OtpEntry model with id, serviceName, username, secret,
    algorithm (SHA1/SHA256/SHA512), digits, period, icon, iconColor, order, lastModified
  - `totp.dart` — TOTP code generation wrapper using RFC 6238 (`otp` package)
  - `otp_parser.dart` — `otpauth://totp/...` URI parser and builder
  - `otp_vault.dart` — encrypted persistence to `otp.enc` using triple AES-256-GCM
  - `otp_import_export.dart` — 2FAS JSON format import/export with duplicate detection
- **UI screens**:
  - `otp_list_screen.dart` — main 2FA screen with live TOTP codes, 1-second timer,
    search, swipe-to-delete, long-press menu (edit/copy/delete), tap-to-copy with
    30s auto-clear
  - `otp_edit_screen.dart` — create/edit token with live preview card, icon picker,
    algorithm/digits/period dropdowns, otpauth:// URI auto-parse in secret field
  - `otp_scan_screen.dart` — QR scanner (mobile only) using `mobile_scanner`,
    "Enter manually" fallback button
- **Countdown widget** (`totp_countdown.dart`) — circular progress with seconds text,
  turns red when ≤5s remaining
- **2FA button** in HomeScreen bottom toolbar (security icon, between Browse and Sync)

### Integration
- **AppStore** — added `otpVault` field, cleared in `lockSession()`
- **Vault lifecycle** — OTP vault loaded in `loadVault()`, saved in `saveVault()`
- **KDF migration** — `_migrateKdf()` now re-encrypts `otp.enc` alongside vault/tombstones
- **Sync** — `SyncPayload` gains optional `encryptedOtp` field;
  `SyncEngine.performSync()` merges OTP entries with tombstone-aware logic;
  `GoogleDriveBackend` uploads/downloads `otp.enc`; backward-compatible (missing
  `otp.enc` on remote is not an error)
- **ZIP backup** — OTP entries included as `otp.json` in export, restored on import
  (older backups without `otp.json` import gracefully)

### Platform
- Android: added `CAMERA` permission in AndroidManifest.xml
- iOS: added `NSCameraUsageDescription` in Info.plist

### Dependencies
- Added `otp: ^3.1.4` (RFC 6238 TOTP generation)
- Added `mobile_scanner: ^6.0.0` (QR code scanning)

### Files Changed
- `pubspec.yaml` — new dependencies
- `lib/otp/otp_entry.dart` — new
- `lib/otp/totp.dart` — new
- `lib/otp/otp_parser.dart` — new
- `lib/otp/otp_vault.dart` — new
- `lib/otp/otp_import_export.dart` — new
- `lib/components/totp_countdown.dart` — new
- `lib/screens/otp_list_screen.dart` — new
- `lib/screens/otp_edit_screen.dart` — new
- `lib/screens/otp_scan_screen.dart` — new
- `lib/config/store.dart` — added `otpVault`, clear in `lockSession()`
- `lib/models/vault.dart` — OTP load/save in lifecycle, KDF migration, ZIP backup
- `lib/screens/home.dart` — 2FA button in bottom toolbar
- `lib/sync/sync_backend.dart` — `encryptedOtp` in `SyncPayload`
- `lib/sync/sync_engine.dart` — OTP merge logic, OTP in push
- `lib/sync/google_drive_backend.dart` — `otp.enc` upload/download
- `android/app/src/main/AndroidManifest.xml` — CAMERA permission
- `ios/Runner/Info.plist` — NSCameraUsageDescription

## 2026-03-15 — 3x faster vault unlock: PBKDF2 + HKDF-Expand key derivation

### Performance Fix
- Vault unlock took ~6 seconds because PBKDF2 derived 96 bytes (3 independent
  32-byte blocks), each running the full 210,000 iteration count — effectively
  630,000 HMAC-SHA256 iterations total.
- New v2 KDF scheme: derive only 32 bytes via PBKDF2 (1 block, 210,000 iterations),
  then expand to 96 bytes using HKDF-Expand (RFC 5869 §2.3) with HMAC-SHA256.
  HKDF-Expand is 3 HMAC calls — negligible cost.
- Security is unchanged: same PBKDF2 iteration count, same triple-AES-256-GCM
  encryption with 3 independent 32-byte keys.
- `vault.meta` gains a `"kdf": "pbkdf2_hkdf"` field. Vaults without this field
  are auto-migrated on first unlock (one-time cost).
- Fixed pre-existing bug: KDF migration now also re-encrypts `tombstones.enc`
  (previously only `vault.enc` was re-encrypted, leaving tombstones with a stale key).

### Files Changed
- `lib/utils.dart` — added `hkdfExpand()`, `KDF_PBKDF2_HKDF`, `HKDF_INFO` constants
- `lib/config/store.dart` — `deriveAndCacheKey()` gains `useHkdf` parameter;
  when true (default), derives 32-byte PBKDF2 + HKDF-Expand instead of 96-byte PBKDF2
- `lib/models/vault.dart` — `checkMasterPassword()` reads `kdf` field from vault.meta;
  `_migrateIterations()` replaced by `_migrateKdf()` (handles both KDF scheme and
  iteration migration, plus tombstones re-encryption); `saveMeta()` writes `kdf` field

## 2026-02-24 — ISSUE-06: Switch from AES-SIC to AES-256-GCM

### Security Fix
- Encryption used AES in SIC mode without any message authentication. An attacker
  could modify the encrypted vault without detection (no HMAC, no integrity tag).
- All encryption now uses AES-256-GCM, which provides both confidentiality and
  integrity via a 16-byte authentication tag. Tampered ciphertext or wrong keys
  are detected and rejected at decryption time.
- GCM nonces are 12 bytes (96-bit, per NIST SP 800-38D), generated fresh per
  encryption layer via `Random.secure()`.
- Vault format bumped from 3 to 4; automatic migration on first unlock.
- Byte-level (`encBytes3`/`decBytes3`): `[GCM_MAGIC(4) | n1(12) | n2(12) | n3(12) | ciphertext]`
- String-level (`enc3`/`dec3`): `gcm:base64(nonces):ciphertext`
- Password verification (`mkEncCheck`): encrypts a known constant with GCM; the
  auth tag serves as both integrity and password check — no more deterministic
  comparison.
- `dec3()` and `decBytes3()` auto-detect format via magic bytes / prefix for
  backward compatibility with format 2/3 vault data.

### Files Changed
- `lib/utils.dart` — GCM primitives (`encryptStringGcm`, `decryptStringGcm`,
  `encryptBytesGcm`, `decryptBytesGcm`, `generateNonce`, `nonceFromBytes`),
  GCM constants, refactored `encBytes3`/`decBytes3` with format detection
- `lib/models/vault.dart` — `SAVE_FORMAT=4`, GCM in `enc3`/`dec3`/`mkEncCheck`,
  `_verifyEncCheckGcm`, `_mkEncCheckLegacy`, `_migrateToFormat4`,
  3-way format detection in `checkMasterPassword`
- `test/utils_test.dart` — 18 new/updated tests: GCM round-trip (string + bytes),
  wrong-key rejection, tamper detection, magic bytes, backward compat with SIC

## 2026-02-24 — Move PBKDF2 key derivation to background isolate

### Performance Fix
- PBKDF2 with 600,000 iterations was running synchronously on the main/UI thread,
  freezing the UI for several seconds after entering the master password.
- Added `deriveKeyMaterialAsync()` in `utils.dart` that uses Flutter `compute()` to
  run PBKDF2 in a background isolate.
- Made `AppStore.deriveAndCacheKey()` async — all callers now `await` it.
- The loading spinner stays responsive while key derivation runs in the background.

### Files Changed
- `lib/utils.dart` — added `deriveKeyMaterialAsync()` and `_deriveKeyMaterialIsolate()`
- `lib/config/store.dart` — `deriveAndCacheKey()` is now `Future<void>`
- `lib/models/vault.dart` — `await` on `deriveAndCacheKey()` and `deriveKeyMaterialAsync()`
  in checkMasterPassword, migration, export/import
- `lib/screens/create_master_password.dart` — `await` on `deriveAndCacheKey()`
- `lib/sync/sync_engine.dart` — `await` on `deriveKeyMaterialAsync()`

## 2026-02-24 — ISSUE-03: Fix 4-character password verification

### Security Fix
- The `getPartialPassword()` method truncated the master password to its first 4
  characters before hashing, meaning any password sharing the same prefix would pass
  the verification check (brute-force search space reduced to ~14.7 million combos).
- This vulnerability was already neutralized for format >= 2 vaults by the ISSUE-01
  PBKDF2 migration: `mkEncCheck()` now derives from the **full** password via PBKDF2.
- Removed the dead `getPartialPassword()` method from `vault.dart`.
- Legacy format-1 migration in `_checkAndMigrateLegacy()` retains the 4-char check
  for backward compatibility only — it migrates the vault to format 3 on first unlock.

### Files Changed
- `lib/models/vault.dart` — removed unused `getPartialPassword()` method

## 2026-02-24 — ISSUE-02: Fix Deterministic Initialization Vector

### Security Fix
- Encryption IVs were derived deterministically from the PBKDF2 key material,
  causing identical plaintext + password to produce identical ciphertext.
  This enabled pattern analysis and known-plaintext attacks via cloud sync history.
- All encryption now generates a cryptographically random 16-byte IV per layer
  (3 IVs per triple-encryption operation).
- Byte-level (`encBytes3`/`decBytes3`): IVs prepended as `[iv1|iv2|iv3|ciphertext]`
- String-level (`enc3`/`dec3`): IVs prepended as `base64(ivs):ciphertext`
- Vault format bumped from 2 to 3; automatic migration on first unlock
- `dec3()` auto-detects format via `:` separator for backward compatibility
  with format-2 vault data

### Files Changed
- `lib/utils.dart` — `generateIV()`, random IVs in `encBytes3()`/`decBytes3()`
- `lib/models/vault.dart` — `SAVE_FORMAT=3`, random IVs in `enc3()`/`dec3()`,
  `_migrateToFormat3()`, updated `checkMasterPassword()`
- `test/utils_test.dart` — 3 new tests for non-deterministic IV behavior

## 2026-02-24 — ISSUE-01: Replace MD5 Key Derivation with PBKDF2

### Security Fix
- Replaced broken MD5 key derivation (`buildKey()`) with PBKDF2-HMAC-SHA256
  using 600,000 iterations and a random 16-byte salt per vault
- Key material derived once at login and cached, instead of re-derived per operation
- Vault format bumped from 1 to 2; salt stored in `vault.meta`
- Automatic migration: old format-1 vaults are decrypted with legacy MD5 keys,
  then re-encrypted with PBKDF2 on first successful unlock
- Export/import now uses PBKDF2 with a random salt prepended to the encrypted file
- Sync engine updated to derive key material from sync password via PBKDF2

### Files Changed
- `lib/utils.dart` — new PBKDF2 functions, legacy MD5 kept for migration
- `lib/config/store.dart` — key material caching in AppStore
- `lib/models/vault.dart` — updated enc/dec, migration logic, format 2
- `lib/screens/create_master_password.dart` — salt generation on vault creation
- `lib/sync/sync_engine.dart` — PBKDF2 key material for sync
- `test/utils_test.dart` — 16 unit tests for key derivation and encryption

## 2026-02-24 - Restyle remaining screens with dark-blue theme

### Changed
- **create_master_password.dart**: full gradient body, styled password inputs with `AppColors.INPUT_FILL`, glowing icon container, primary-colored vault creation button
- **template_edit.dart**: navy AppBar, gradient body, dark icon selector card (`FIELD_ROW_BG`), styled reorderable field list with dark row containers, primary-colored FAB, themed confirmation dialog
- **config_screen.dart**: navy AppBar with styled TabBar, gradient body per tab, replaced `Card` with dark `FIELD_ROW_BG` containers, all TextFields use styled `InputDecoration` with `INPUT_FILL` fill and primary borders, styled dropdowns with `dropdownColor`, consistent `borderRadius(12/16)` on all buttons
- **loading_screen.dart**: `AppColors.DEEP_DARK` background, primary progress indicator, styled retry button
- **template_field_edit.dart**: navy AppBar, gradient body, styled dropdown and checkboxes in rounded containers
- **template_choose.dart**: navy AppBar, gradient body, styled section headers, template icons in rounded containers
- **export_data_screen.dart**: navy AppBar, gradient body, styled password input with blue glow, primary-colored export button

## 2026-02-24 - Extract color constants and restyle entry_view, entry_edit, template_manager

### Added
- **lib/config/app_colors.dart**: centralized color constants for the dark-blue theme (backgrounds, inputs, field rows, theme-level colors). All hardcoded hex values now live in one file.

### Changed
- **entry_view.dart**: navy AppBar, gradient body, blue-tinted field rows (`FIELD_ROW_BG` / `FIELD_ROW_BORDER`), glowing icon avatar with drop shadow, primary-accented labels and action icons
- **entry_edit.dart**: navy AppBar, gradient body, primary-tinted section headers, styled Template button, glowing FAB with blue shadow, blue field labels
- **template_manager.dart**: navy AppBar, gradient body, custom dark card styling (replaces default Card), blue-tinted icon avatars, primary-accented field count pills, glowing extended FAB
- **home.dart**: replaced all hardcoded hex colors with `AppColors.*` constants
- **master_password_screen.dart**: replaced all hardcoded hex colors with `AppColors.*` constants
- **main.dart**: theme `ColorScheme` and `InputDecorationTheme` now use `AppColors.*` constants

## 2026-02-24 - Restyle home screen with dark blue theme

### Changed
- **Search bar**: dark blue fill (`#1A1A3E`), primary-colored search icon, subtle blue glow shadow, rounded 16px corners, blue focused border
- **AppBar**: dark navy background (`#0D1030`) matching the master password screen gradient
- **Body**: top-to-bottom gradient from dark navy to deep dark (`#0D1030` -> `#161620`)
- **Bottom bar**: dark blue gradient background with a subtle primary-colored top border, blueish icon tints
- **Section headers**: translucent primary-tinted background with subtle bottom border and letter spacing
- **Entry icons**: rounded to 12px with a subtle colored drop shadow
- **FAB**: primary blue background with a glowing blue shadow ring
- **Delete swipe**: gradient fade from transparent to red instead of solid red

## 2026-02-23 - Fix prod build: missing Google OAuth env vars

### Fixed
- Added `ENV_GOOGLE_CLIENT_ID` and `ENV_GOOGLE_CLIENT_SECRET` to `env.dart.prod` (were only defined in `env.dart.dev`)
- This caused the release build via `do_publish.sh` to fail with undefined getter errors in `store.dart` and `config_screen.dart`

## 2026-02-23 - Fix Scaffold.geometryOf crash on back navigation

### Fixed
- Removed `CircularNotchedRectangle` shape and `notchMargin` from `BottomAppBar` in HomeScreen
- This shape accesses `Scaffold.geometryOf()` during route transitions, which is only valid in the paint phase, causing an assertion error when navigating back from ConfigurationScreen

## 2026-02-23 - Add Sync Password for encrypted backups

### Added
- **Sync Password** field in the Sync tab (top, separated from Google Drive / FTP sections)
- Sync password is hashed with SHA-256 to produce a 64-character hex key
- The hashed password is used to encrypt/decrypt vault backups on Google Drive and FTP
- Sync password is stored securely using `flutter_secure_storage`
- Visual status indicator showing whether a sync password is set
- Save and Remove buttons with confirmation snackbars
- Falls back to master password when no sync password is configured
- `_pushLocalData` re-encrypts vault data with sync key when it differs from master password

### Changed
- `SyncEngine.performSync()` now uses the sync password hash (if set) for remote vault encryption/decryption
- `SyncEngine._pushLocalData()` accepts a separate sync encryption key to re-encrypt before upload
- `AppStore` gained `syncPasswordHash`, `setSyncPassword()`, `getSyncPasswordHash()` for persistence
- `utils.dart` gained `hashSyncPassword()` using SHA-256

## 2026-02-22 - Fix Android Google Drive sync "Wrong password" error

### Fixed
- **Stale auth tokens on Android**: `_GoogleAuthClient` now fetches fresh auth headers on every request instead of caching them once at init. Tokens expire after ~1h and the old cached approach caused silent failures.
- **Dangerous error handling in `performSync`**: Previously ALL exceptions from `fetchRemoteData()` were silently treated as "no remote data", potentially overwriting remote vault. Now only explicit "no data" exceptions are treated as first-sync; other errors (network, auth) are surfaced to the user.
- **Biometric race condition**: `getMasterPassword()` was `void` (fire-and-forget async) — the password could be empty when the loading screen attempted vault decryption. Now returns `Future<String>` and is properly awaited.
- **Better error logging**: The decrypt/parse catch block now logs the actual exception type and details instead of swallowing the error.
- **Defensive content trimming**: Downloaded file content from Google Drive is now trimmed to remove any extraneous whitespace or BOM artifacts.

## 2026-02-22 - Mobile portrait unlock screen redesign

### Changed
- Mobile unlock screen now uses a vertical hero layout: gradient branding panel (top ~42%) + form section (bottom)
- Top hero: animated floating particles, pulsing shield icon with glow, "Paranoid / Password Manager" title, tagline pill
- Bottom form: subtitle, password field, full-width unlock button, biometric button (fingerprint), version
- Extracted shared form controls into `_buildFormControls()` reused by both desktop and mobile layouts
- `_ParticlePainter` now accepts configurable `particleCount` (25 on mobile, 40 on desktop)

## 2026-02-22 - Desktop-awesome unlock screen

### Changed
- Redesigned `MasterPasswordScreen` with a split-panel layout on desktop
- Left panel: animated branding with pulsing shield icon, floating particles, gradient background, tagline
- Right panel: clean form with greeting text, styled password field, full-width unlock button
- Mobile layout preserved with single-panel view and animated shield icon
- Removed deprecated `withOpacity()` and `onBackground` usage
- Converted from `StatelessWidget` to `StatefulWidget` with `TickerProviderStateMixin` for animations
- Auto-focuses password field on desktop

## 2026-02-22 - Fix all analyzer warnings and deprecations

### Fixed
- Removed unused imports in `entry_view.dart` and `sync_engine.dart`
- Replaced deprecated `Color.value` with `toARGB32()` in `icon_dialog.dart`
- Replaced deprecated `surfaceVariant` with `surfaceContainerHighest`
- Replaced deprecated `onBackground` with `onSurface`
- Replaced all deprecated `withOpacity()` calls with `withValues(alpha:)`
- Added `const` to constructors and literals where applicable

## 2026-02-22 - Desktop OAuth credentials: .env hidden, user overrides supported

### Changed
- Config screen **never exposes** `.env` Client ID / Secret values — fields are always empty by default
- User can optionally enter their own GCP credentials to **override** the built-in `.env` ones
- `appStore.effectiveClientId` / `effectiveClientSecret` resolve user override > .env fallback
- Only user-entered overrides are persisted to secure storage (not .env values)
- Updated UI labels and hints to explain the override behavior

## 2026-02-22 - Fix desktop Google Sign-In missing refresh token

### Fixed
- Added `prompt=consent` to desktop OAuth URL to force Google to always return a refresh token
- Desktop sign-in now properly populates `lastSignInError` for UI error display
- Added verbose logging and stack traces to `_signInDesktop()`

## 2026-02-22 - .env support for Google OAuth credentials

### Added
- **`flutter_dotenv`** dependency for loading `.env` files at runtime
- **`.env`** file (git-ignored) with `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` keys
- **`.env.example`** template committed to repo for reference
- **`ENV_GOOGLE_CLIENT_ID` / `ENV_GOOGLE_CLIENT_SECRET`** constants in `env.dart` loaded from `.env`
- **`store.dart`** falls back to `.env` values when secure storage is empty, and persists them
- Desktop Google Sign-In now works out of the box when `.env` is populated — no manual entry needed

## 2026-02-22 - Improved Google Sign-In Error Logging

### Added
- **Verbose logging** in `GoogleDriveBackend.initialize()`, `_signInMobile()` with error type, message, and stack trace
- **`lastSignInError`** field on `GoogleDriveBackend` so the UI can display the actual error
- **Config screen** now shows the real error message in the snackbar instead of a generic "failed or was cancelled"
- Logging around `signInSilently()` with try/catch to capture silent auth failures

## 2026-02-22 - Android Build Fix

### Fixed
- **Android Gradle Plugin** upgraded from 8.7.3 to 8.9.1 (required by `androidx.browser:browser:1.9.0`, `androidx.core:core-ktx:1.17.0`)
- **Gradle wrapper** upgraded from 8.11.1 to 8.12 (required by AGP 8.9.1)
- **Kotlin Android plugin** added to `settings.gradle` to fix metadata version mismatch with `shared_preferences_android`
- **JVM heap size** increased from 1536M to 4096M to fix `Java heap space` errors during build

## 2026-02-22 - Desktop Google Drive OAuth Fix

### Fixed
- **Google Sign-In crash on Linux/desktop** — `google_sign_in` only supports mobile/web, causing "No Overlay widget found" error on Linux
- Platform-aware auth: mobile uses `google_sign_in`, desktop uses `googleapis_auth` with browser-based OAuth2 consent flow (`clientViaUserConsent`)
- Desktop OAuth credentials are persisted in secure storage and auto-restored on app restart

### Added
- **OAuth Client ID / Client Secret fields** in ConfigScreen Sync tab (shown only on desktop)
- `googleapis_auth: ^1.6.0` dependency for desktop OAuth2 flow
- `SETTING_GOOGLE_CLIENT_ID` and `SETTING_GOOGLE_CLIENT_SECRET` constants and reactive fields in `AppStore`

## 2026-02-22 - Sync System Implementation

### Added
- **Pluggable sync backend architecture** with abstract `SyncBackend` interface (`lib/sync/sync_backend.dart`)
- **Google Drive backend** (`lib/sync/google_drive_backend.dart`) — first concrete sync implementation using OAuth2 via `google_sign_in` and `googleapis` Drive v3 API
- **Sync engine** (`lib/sync/sync_engine.dart`) — orchestrates check-for-updates, entry-level merge, and upload/download flows
- **Sync manifest** (`lib/models/sync_manifest.dart`) — tracks version counter + last-modified timestamp + device ID for "who's newer" detection
- **Tombstone model** (`lib/models/tombstone.dart`) — tracks deleted entries/templates with timestamps so deletions propagate across devices
- **`lastModified` field** added to `VaultEntry` and `FormTemplate` for entry-level merge conflict resolution
- **Yellow sync button** in HomeScreen bottom toolbar — appears (with pulse animation) when a newer remote version is detected
- **Sync guard** on mutations — `addEntry()`, `delEntry()`, `duplicateTemplate()`, `templateRemove()` are blocked with a dialog when a sync is pending
- **Background sync check** triggered on app load (after successful password verification in `LoadingScreen`)
- **Sync state** in `AppStore` — reactive booleans for `syncEnabled`, `syncAvailable`, `syncInProgress` plus `deviceId` generation/persistence
- **Real Google Drive configuration UI** in ConfigScreen Sync tab — sign-in/sign-out, remote folder path, test connection, sync now, last sync status display
- **Tombstone persistence** — saved as `tombstones.json` alongside vault, loaded on vault load
- **`clearAndReplace()` method** on `TemplateManager` for sync engine to apply merged templates

### Dependencies
- Added `google_sign_in: ^6.2.2`, `googleapis: ^13.2.0`, `http: ^1.2.0` to pubspec.yaml

## 2026-02-22 - Settings Screen Tabbed Layout

### Updated
- **Tabbed Configuration Screen**: Restructured the Settings/Configuration screen with three tabs:
  - **Security**: Biometric enable, inactivity timeout, and master password change
  - **Sync**: New Google Drive and FTP server sync settings (UI scaffolding)
  - **Misc**: Save vault as JSON toggle (moved from main settings view)
- Added `ConfigurationController` fields for sync settings (Google Drive path, FTP host/port/user/password/path)
- Sync features show placeholder "not yet implemented" snackbar on Sync Now buttons

## 2025-12-05 - Search Filter Persistence and UX Improvements

### Fixed
- **Search filter persistence**: Search text now persists when navigating back from editing an item
  - Moved `searchQuery` from HomeScreen instance variable to AppStore global state
  - Updated TextField to use TextEditingController that syncs with AppStore
  - Search filter is now preserved across navigation throughout the app session

### Added
- **Clear search button**: Added X icon button in search field to quickly clear the search text
  - Button appears only when search field has text
  - Icon positioned on the right side (suffixIcon) of the search field
  - Clears both the TextField controller and the global search state

## 2025-12-05 - Icon Color Parsing Fix

### Fixed
- **Icon color parsing error**: Fixed `FormatException` when parsing icon colors
  - Updated `entry_edit_controller.dart` to handle '#' prefix in hex colors
  - Updated `home.dart` to properly parse hex colors with radix 16
  - Updated `entry_view.dart` to use consistent color parsing
  - All color parsing now uses `replaceFirst('#', '')` and `radix: 16`
  - Fixed icon color in home list: changed from '#FFFFFF' to 'FFFFFF' for AppIcons.getColoredIcon()

## 2025-12-05 - Home Screen Layout Redesign

### Updated
- **Bottom Navigation Bar**: Redesigned with modern Material Design 3 layout
  - Added `CircularNotchedRectangle` shape for FAB integration
  - Updated icon set to match reference design (key, grid_view, search, settings)
  - Changed color scheme to use theme-aware colors instead of hardcoded grey
  - Added tooltips for better accessibility

- **Floating Action Button**: Made more prominent
  - Positioned at center-docked location (centerDocked)
  - Increased icon size to 32 for better visibility
  - Elevated with shadow for better depth perception
  - Integrated with bottom bar notch for seamless design

- **Password List Layout**: Completely redesigned for better organization
  - Added alphabetical section headers (A, B, C, etc.)
  - Implemented grouped entries by first letter
  - Removed card borders and elevation for cleaner look
  - Simplified list item design with direct ListTile
  - Increased icon size to 56x56 for better visibility
  - Icon background color now uses entry's iconColor
  - Icons displayed in white color for consistency
  - Subtitle now shows first field value instead of field count
  - Reduced vertical padding for more compact layout

### Visual Improvements
- Bottom bar now respects dark mode theme colors
- Icons have proper alpha blending for inactive states
- Larger touch targets (28px icons) for better usability
- Space allocation for FAB in bottom navigation layout
- Section headers with primary color for visual hierarchy
- More compact and organized password list
- Better use of screen space with grouped layout
