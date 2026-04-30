# Optimization TODO

> Generated on Thu Apr 30 2026. Items sorted by importance.

## Critical

- [ ] **[Derived key material zeroing]** — In `lockSession()`, derived key bytes are zeroed but references may persist until garbage collection, potentially leaving sensitive material in memory longer than necessary
  - File(s): `lib/config/store.dart`

- [ ] **[Triple encryption overhead]** — The `enc3()` and `dec3()` functions perform three separate encryption/decryption passes, which is computationally expensive for every vault save/load operation
  - File(s): `lib/models/vault.dart`

## High

- [ ] **[Secure storage error handling]** — Multiple calls to `secureStorage.read()` and `secureStorage.write()` lack proper error handling, which could lead to unhandled exceptions during critical operations like authentication
  - File(s): `lib/config/store.dart`

- [ ] **[UI rebuild performance]** — The `groupedEntries` getter in `HomeScreen` creates new maps and sorts lists on every rebuild, causing unnecessary computation during frequent UI updates
  - File(s): `lib/screens/home.dart`

- [ ] **[Sequential vault saves]** — The `saveVault()` method performs template, entry, tombstone, OTP, and workspace saves sequentially, slowing down save operations
  - File(s): `lib/models/vault.dart`

## Medium

- [ ] **[Dialog duplication]** — Multiple screens import and use similar dialog patterns from `liwe3/components/dialog.dart` but reimplement similar functionality, leading to code duplication
  - File(s): `lib/screens/home.dart`, `lib/screens/otp_list_screen.dart`, `lib/screens/entry_view.dart`, `lib/models/vault.dart`

- [ ] **[Inconsistent error handling]** — Some areas have try/catch blocks while others don't, leading to inconsistent error recovery behavior
  - File(s): Throughout codebase (particularly in sync and storage operations)

- [ ] **[Search inefficiency]** — The search functionality in `HomeScreen.entries` creates new lists on every access rather than caching results for the same query
  - File(s): `lib/screens/home.dart`

## Low / Nice to have

- [ ] **[Magic numbers]** — Replace hardcoded values like timeouts, sizes, and iteration counts with named constants for better maintainability
  - File(s): Multiple files

- [ ] **[Long functions]** — Break down overly long functions like `saveVault()` and `deriveAndCacheKey()` into smaller, more focused methods
  - File(s): `lib/models/vault.dart`, `lib/config/store.dart`

- [ ] **[Missing loading states]** — Some UI areas lack explicit loading states during async operations, potentially leaving users uncertain about app status
  - File(s): Various screens