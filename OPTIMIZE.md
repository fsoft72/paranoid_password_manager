# Optimization TODO

> Generated on 2026-05-29. Items sorted by importance.

## Critical

- [x] **Master-password change never re-derives the key** - `savePassword()` calls `setMasterPassword()` (which only stores the new password string), then `saveMeta()` + `entriesSave()`. Both still use the *old* `derivedKeyBytes` and old `vaultSalt`, so the vault is re-saved with the previous key. The password change is silently a no-op: on next login the user must still use the old password. Must generate a fresh salt and call `deriveAndCacheKey()` (and `updateBiometricKey()` / `persistFastUnlock()`) before saving. **(Fixed 2026-05-29 via `AppStore.changeMasterPassword`; covered by `test/models/master_password_change_test.dart`.)**
  - File(s): `lib/screens/config_screen.dart` (`ConfigurationController.savePassword`), `lib/config/store.dart` (`setMasterPassword`)

- [x] **`createVaultDir()` not awaited inside `saveVault()`** - the directory-creation future is fired-and-forgotten at the top of `saveVault`, then `entriesSave`/`tombstonesSave`/etc. immediately write files into that directory. On a fresh install this is a race that can throw "directory does not exist". Add `await`. **(Fixed 2026-05-29; covered by `test/models/master_password_change_test.dart`.)**
  - File(s): `lib/models/vault.dart` (`saveVault`, line ~612)

## High

- [ ] **`Vault` is a god class (1015 lines)** - it mixes crypto primitives, multi-format migration logic, file persistence, ZIP backup/restore, tombstone management, and template delegation. Split into focused collaborators (e.g. `VaultCrypto`, `VaultMigrator`, `VaultBackup`, `VaultStore`) so each has a single responsibility and can be unit-tested in isolation.
  - File(s): `lib/models/vault.dart`

- [x] **`_migrateKdf()` duplicates the re-encrypt block four times** - the exact same read → `dec3(old)` → `enc3(new)` → `.tmp` → rename sequence is copy-pasted for `vault.enc`, `tombstones.enc`, `otp.enc`, and `workspaces.enc`. Extract a single `_reEncryptFile(relPath, oldKey, newKey)` helper and loop over the list of files. **(Fixed 2026-05-29: extracted `_reEncryptFile` + `_ENCRYPTED_VAULT_FILES` loop; also fixed a latent bug where `templates.enc` was never migrated. Covered by `test/models/migrate_kdf_test.dart`.)**
  - File(s): `lib/models/vault.dart` (`_migrateKdf`, lines ~271-326)

- [x] **Repeated secure-storage read boilerplate in `init()`** - ~15 near-identical `try { x = await secureStorage.read(...) } catch (e) { zprint(...) }` blocks. Extract a private `_readSetting(key, {default})` helper to collapse the noise and centralize error handling. A `SettingsStore` was recently introduced - route these reads through it. **(Fixed 2026-05-29: added `_readSetting`/`_writeSetting`; `init()` reads are now one-liners, shrank ~117→~60 lines.)**
  - File(s): `lib/config/store.dart` (`AppStore.init`, lines ~202-303)

- [x] **`MyApp.build()` performs side effects and recreates the init future** - `appStore.createTemplates()` and `appStore.getVault()` run on every build, and `future: appStore.init()` is rebuilt each time `build` runs (an anti-pattern that can re-trigger init on rebuild). Cache the future in a `late final Future` field in `initState` and move template creation out of `build`. **(Fixed 2026-05-29: cached `_initFuture`, moved `createTemplates`/`vaultExists` out of build.)**
  - File(s): `lib/main.dart` (`_MyAppState.build`)

- [x] **FTP sync is dead, non-functional UI (~110 lines)** - the entire `_ftpSync` card renders fields and a "Sync Now" button that only shows a "not yet implemented" snackbar; `ftpEnabled` is never persisted and no FTP backend exists. Either implement it or remove the card to cut maintenance weight and stop misleading users. **(Removed 2026-05-29: `_ftpSync` card, the five `ftp*Controller` fields, and `ftpEnabled`.)**
  - File(s): `lib/screens/config_screen.dart` (`_ftpSync`)

## Medium

- [x] **`_ParticlePainter` recomputes everything every animation frame** - it reseeds `Random(42)` and recomputes each particle's base position, speed, and radius on every repaint of a 20s continuous loop, and `shouldRepaint` always returns true. Precompute the static per-particle data once (in the painter constructor / state) and only animate the offset, to cut CPU on the always-on lock screen. **(Fixed 2026-05-29: `_Particle` constants cached once per count via `_particlesFor`; paint() does only per-frame trig.)**
  - File(s): `lib/screens/master_password_screen.dart` (`_ParticlePainter`)

- [x] **`groupedEntries` is rebuilt on every `Obx` rebuild** - while `entries` is cached via the `_entriesDirty` flag, `groupedEntries` re-iterates the full list and allocates a new map each time the body rebuilds (search input, sync-status banner ticks, etc.). Cache it alongside `_cachedEntries` and invalidate with the same workers. **(Fixed 2026-05-29: `_cachedGrouped` built in `_recomputeEntriesIfDirty` alongside `_cachedEntries`.)**
  - File(s): `lib/screens/home.dart` (`groupedEntries`)

- [~] **Fragile manual cache invalidation in HomeScreen** - ~~four `ever()` workers plus a `_entriesDirty` boolean reimplement what a memoized/computed Rx could do; derive the filtered list reactively instead.~~ **Skipped for good (2026-05-29, by decision):** the manual `_entriesDirty` cache works and was just reinforced (grouping now cached too); a reactive rewrite carries regression risk for no meaningful gain.
  - File(s): `lib/screens/home.dart` (`initState`, `entries`)

- [x] **`Vault.search()` allocates a reactive `RxList` per call** - it returns `<VaultEntry>[].obs` even though callers (e.g. `HomeScreen.entries`) only iterate it. Return a plain `List<VaultEntry>` to avoid creating throwaway reactive containers on every search keystroke. **(Fixed 2026-05-29: returns `List<VaultEntry>`.)**
  - File(s): `lib/models/vault.dart` (`search`), `lib/screens/home.dart`

- [x] **Duplicated status-pill UI in the Sync tab** - the green/orange "is set / signed in / not signed in" pill (icon + colored container + text) is hand-built three times. Extract a `_statusPill({required bool ok, ...})` helper widget. **(Fixed 2026-05-29: `_statusPill({ok, message})` helper; two call sites collapsed.)**
  - File(s): `lib/screens/config_screen.dart` (`_syncPasswordCard`, `_googleDriveSync`)

- [x] **`utils.dart` mixes five concerns in one 615-line file** - PBKDF2/HKDF KDF, AES-SIC primitives, AES-GCM primitives, sync-password hashing, and deprecated MD5 legacy helpers all live together. Split into `crypto/kdf.dart`, `crypto/aes.dart`, `crypto/legacy.dart` so the deprecated migration code can be deleted cleanly at the 3.0.0 sunset. **(Fixed 2026-05-29: split into `crypto/{constants,kdf,aes,legacy}.dart`; `utils.dart` is now a re-export barrel.)**
  - File(s): `lib/utils.dart`

- [x] **`colorFromHex(entry.iconColor)` parsed twice per list row** - the home list computes the icon background color and its shadow color from the same hex string in two separate calls inside `itemBuilder`. Parse once into a local and reuse. **(Fixed 2026-05-29: parsed once into `entryColor`.)**
  - File(s): `lib/screens/home.dart` (list `itemBuilder`, leading container)

## Low / Nice to have

- [x] **Dead `dynamic dtInt` parameter** - `mkEncCheck(dynamic dtInt)` ignores its argument entirely (GCM uses a random nonce), and `saveMeta` passes a timestamp that is unused. Drop the parameter for a clearer signature. **(Fixed 2026-05-29: `mkEncCheck()` now takes no args. `_mkEncCheckLegacy` keeps its `dtInt` - it genuinely uses it for the legacy SIC check.)**
  - File(s): `lib/models/vault.dart` (`mkEncCheck`, `_mkEncCheckLegacy`)

- [x] **Unused leftover `counter` Rx** - `RxInt counter = 0.obs;` is scaffolding from the project template and is never used. Remove it. **(Removed 2026-05-29.)**
  - File(s): `lib/config/store.dart`

- [x] **`backupImport` doesn't await `saveVault`** - `saveVault(force: true)` is fired without `await` before the success dialog is shown and the zip is deleted, so the dialog can appear before persistence completes. Await it for correct ordering. **(Fixed 2026-05-29.)**
  - File(s): `lib/models/vault.dart` (`backupImport`)

- [ ] **Direct global `appStore` coupling hurts testability** - `Vault` and most screens reach into the `appStore` singleton (`appStore.appDirectory`, `appStore.getDerivedKeyBytes()`) directly. Injecting the directory + key material (or a small `VaultContext`) would make `Vault` testable without booting the whole app store.
  - File(s): `lib/models/vault.dart`, `lib/config/store.dart`

- [ ] **`saveVault` always rewrites every sub-vault even when nothing changed** - each debounced save re-encrypts and rewrites entries, tombstones, OTP, workspaces, templates, and meta unconditionally. For large vaults this is wasteful on rapid edit bursts; dirty-track per sub-vault so only changed files are rewritten.
  - File(s): `lib/models/vault.dart` (`saveVault`)
