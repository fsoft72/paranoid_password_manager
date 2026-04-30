# Optimization Tasks

> Generated on Thu Apr 30 2026. Tasks sorted by "easy win" (quickest to implement with good value).

## Easy Wins (Quick Implementation)

| Priority | Task | File(s) | Effort |
|----------|------|---------|--------|
| 1 | **[Magic numbers]** — Replace hardcoded values like timeouts, sizes, and iteration counts with named constants | Multiple files | ⭐ Very Easy |
| 2 | **[Search inefficiency]** — Cache search results in `HomeScreen.entries` instead of creating new lists on every access | `lib/screens/home.dart` | ⭐ Easy |
| 3 | **[Secure storage error handling]** — Add try/catch blocks to `secureStorage.read()` and `secureStorage.write()` calls | `lib/config/store.dart` | ⭐ Easy |
| 4 | **[Derived key material zeroing]** — Zero derived key bytes immediately after use in `lockSession()` | `lib/config/store.dart` | ⭐⭐ Easy-Medium |
| 6 | **[UI rebuild performance]** — Cache `groupedEntries` getter results in `HomeScreen` | `lib/screens/home.dart` | ⭐⭐⭐ Medium |
| 7 | **[Sequential vault saves]** — Parallelize template, entry, tombstone, OTP, and workspace saves | `lib/models/vault.dart` | ⭐⭐⭐ Medium |
| 8 | **[Dialog duplication]** — Extract common dialog patterns from `liwe3/components/dialog.dart` | Multiple files | ⭐⭐⭐ Medium |
| 9 | **[Inconsistent error handling]** — Standardize try/catch blocks across sync and storage operations | Throughout codebase | ⭐⭐⭐⭐ Medium-Hard |

---

## Excluded Tasks

- **[Long functions]** — Break down `saveVault()` and `deriveAndCacheKey()` into smaller methods
- **[Missing loading states]** — Add explicit loading states during async operations

These tasks were excluded as they require more significant refactoring and UI changes.