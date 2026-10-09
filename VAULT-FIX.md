# VAULT-FIX - Google Drive sync audit

Checklist of issues found while auditing the Google Drive sync system
(robustness and security). Ordered by priority.

## High priority

- [ ] **#1 Sync stops after the app goes to background and never restarts**
  - `lib/main.dart`: `paused` / `inactive` call `syncScheduler.stop()` (sets `_stopped = true`).
  - `lib/sync/sync_scheduler.dart`: `onAppResumed()` returns early on `if (_stopped) return;`; `forceSyncNow()` -> `_runSync()` also returns silently.
  - `start()` is only called after unlock (`loading_screen.dart`), so if the user resumes before the inactivity lock, sync stays dead for the whole session. On desktop `inactive` can fire on simple focus loss.
  - Fix: on resume, call `start()` when the session is unlocked (key material present).

- [ ] **#2 Startup race: sync can run before the vault is loaded (data loss)**
  - `Vault.loadVault()` is `void async` and is not awaited in `loading_screen.dart` before `syncScheduler.start()`.
  - If the merge runs before loading completes, local entries look empty and the manifest is version 0; `saveVault(force: true)` in `sync_engine.dart` then writes only remote data, losing unsynced local entries.
  - Fix: make `loadVault()` return `Future<void>` and await it before starting the scheduler.

- [ ] **#3 Templates and tombstones uploaded to Drive in plaintext and unauthenticated**
  - `lib/sync/google_drive_backend.dart` uploads `templates.json` and `tombstones.json` as plain JSON, while locally they are encrypted (`tombstones.enc`, ISSUE-13).
  - Anyone with access to the Google account can read template structure / deletion history, inject tombstones with a future `deletedAt` (permanently deletes templates on all devices), tamper templates with a high `lastModified`, or strip tombstones to resurrect deleted items.
  - Fix: encrypt both with `enc3(..., syncKeyMaterial)` like the vault (keep backward-compatible read of the plain format during migration).

- [ ] **#4 Sync password KDF uses a fixed, global salt**
  - `lib/crypto/kdf.dart`: `_SYNC_KDF_SALT = 'paranoid_sync_v1_kdf_salt'`; the second "salt" in `sync_engine.dart` (`syncPasswordHash.substring(0, SALT_LENGTH)`) is derived from the hash itself and adds nothing.
  - Same password -> same key for every user: enables precomputed dictionary attacks across all users.
  - No strength check on the sync password (only non-empty, `config_screen.dart`).
  - Fix: random per-sync-group salt stored in plaintext in the remote manifest, stronger KDF (Argon2id or higher PBKDF2 cost), KDF version in the manifest for migration, minimum password strength check.

## Medium priority

- [ ] **#5 Sync without a sync password does not work across independent devices**
  - Without a sync password the key is `getDerivedKeyBytes()`, which depends on the local vault salt; `vault.meta` is not synced, so two independently created vaults cannot decrypt each other. Fails forever with a generic "Sync failed".
  - Fix: require a sync password to enable sync, or show a clear, specific error.

- [ ] **#6 No re-key flow when the sync password changes**
  - Changing the sync password on one device makes remote decryption fail forever (safe, no data loss, but no recovery path and an unclear error).
  - Fix: detect "wrong sync key" explicitly, show a dedicated message, offer an explicit "re-encrypt remote with new password" action.

- [ ] **#7 "Non-fatal" decode errors overwrite remote data**
  - `sync_engine.dart`: if remote OTP decrypt/parse fails ("OTP merge failed (non-fatal)") the device still uploads its local OTP set over the remote one; same for workspaces.
  - Tombstones parse failure falls back to `remoteTombstones = []`, then uploads without the remote tombstones (resurrection risk).
  - Fix: on any remote decode failure abort the sync (or skip uploading that file) instead of overwriting.

- [ ] **#8 Endless ping-pong between devices**
  - Every merge always calls `saveVault` (bumps the manifest) and uploads everything, even when nothing changed. With two active devices each sees a different manifest every poll and re-syncs forever.
  - Fix: compare merged data with local and remote; skip save/bump/upload when unchanged.

- [ ] **#9 Non-atomic uploads with no concurrency control**
  - Files are uploaded in parallel, manifest last, with no optimistic locking (ETag / `headRevisionId`). Concurrent uploads from two devices can leave mixed-version files on Drive.
  - Fix: conditional updates (check the remote manifest revision before uploading, retry merge on conflict), or a single bundled payload file.

- [ ] **#10 Duplicate folders/files and non-deterministic file selection**
  - `_ensureFolder` and `_uploadFile` do find-then-create: concurrent first syncs create duplicates; `files.first` without `orderBy` may pick different files on different devices (split brain).
  - Folder query has no `'root' in parents` constraint.
  - `drive.file` scope is per OAuth project: a custom desktop Client ID from another GCP project will not see the mobile folder and silently creates a new one.
  - Fix: deterministic `orderBy` (e.g. `createdTime`), detect and warn about duplicates, document/validate the same-project requirement for custom Client IDs.

- [ ] **#11 Merge relies on device wall clocks**
  - Last-writer-wins on local `lastModified`: a skewed clock makes one device always win; a future-dated tombstone blocks re-creation forever.
  - Fix: clamp timestamps far in the future, or move to a hybrid logical clock / per-entry version counter.

## Low priority

- [ ] **#12** `SyncScheduler.stop()` does not cancel an in-flight sync (currently safe because `lockSession` nulls the key synchronously, but fragile).
- [ ] **#13** Desktop: refreshed OAuth tokens are not persisted (no listener on `credentialUpdates`).
- [ ] **#14** Triple decryption of the remote vault runs on the main isolate: UI jank with large vaults; move to `compute`.
- [ ] **#15** Outdated comment in `lib/config/store.dart` ("stored as SHA-256 hash, 64 chars"): the stored value is effectively the sync key.
- [ ] **#16** `syncKeyMaterial` is never zeroed after use in `performSync`.
- [ ] **#17** `google_sign_in` still uses the v6 API (`signInSilently`, `authHeaders`), deprecated by Google on Android: plan the migration to v7.
- [ ] **#18** "No remote data" detection relies on exception message string matching (`msg.contains(...)`): use typed exceptions.
- [ ] **#19** No tests for `SyncEngine` merge logic, `SyncScheduler` lifecycle or `GoogleDriveBackend`: add unit tests (merge, tombstones, lifecycle, decode failures).
