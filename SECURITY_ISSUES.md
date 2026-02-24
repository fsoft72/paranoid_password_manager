# Security Audit Report — Paranoid Password Manager

**Audit date:** 2026-02-24
**App version:** 1.8.0
**Auditor:** Security Code Review (static analysis)

---

## Executive Summary

This audit identified **25 security issues** across the Paranoid Password Manager codebase. The application uses AES encryption with the `encrypt` and `crypto` Dart packages, but the implementation suffers from fundamental cryptographic weaknesses — most critically the use of MD5 for key derivation, deterministic initialization vectors, and a master password verification mechanism that only checks the first 4 characters of the password. Additionally, a hardcoded `DEBUG_MODE = true` flag causes the entire vault to be written to disk in plain text on every save.

---

## Issues

### ISSUE-01: MD5 used for encryption key derivation

| | |
|---|---|
| **Severity** | CRITICAL |
| **File** | `lib/utils.dart:15-24` |
| **Threat** | The `buildKey()` function derives AES encryption keys from the master password using MD5. MD5 has been cryptographically broken since 2004 (RFC 6151). It provides no resistance to brute-force or preimage attacks due to its speed (~billions of hashes/sec on modern GPUs). The key is further weakened by the construction: the 16-byte MD5 output is concatenated with its own reversed copy to fill 32 bytes, providing zero additional entropy. |
| **Risk** | An attacker with access to the encrypted vault file can mount an offline brute-force attack against the master password at extremely high speeds. The effective key strength is 128 bits of MD5 output regardless of password length. |
| **Mitigation** | Replace MD5 with a proper Key Derivation Function: Argon2id (preferred), scrypt, or PBKDF2 with at minimum 600,000 iterations for SHA-256. Use a random salt stored alongside the ciphertext. |

---

### ISSUE-02: Deterministic Initialization Vector (IV)

| | |
|---|---|
| **Severity** | CRITICAL |
| **File** | `lib/utils.dart:26-32` |
| **Threat** | The `buildIV()` function derives the AES IV deterministically from the master password via MD5. This means every encryption operation with the same password produces the same IV. AES-CBC with a static IV is semantically insecure: identical plaintexts produce identical ciphertexts, enabling pattern analysis and known-plaintext attacks. |
| **Risk** | An attacker observing multiple versions of the encrypted vault (e.g., from cloud sync history) can detect which entries changed and which did not, and potentially recover plaintext through CPA (Chosen Plaintext Attack) techniques. |
| **Mitigation** | Generate a cryptographically random IV for each encryption operation using `SecureRandom`. Prepend the IV to the ciphertext — it does not need to be secret, only unique. |

---

### ISSUE-03: Master password verification uses only first 4 characters

| | |
|---|---|
| **Severity** | CRITICAL |
| **File** | `lib/models/vault.dart:182-193` |
| **Threat** | The `getPartialPassword()` method truncates the master password to its first 4 characters before hashing: `appStore.getPassword().substring(0, min(4, ...))`. The `vault.meta` verification check is based entirely on this 4-character prefix. This means any password sharing the same first 4 characters will pass the check. |
| **Risk** | The brute-force search space for password verification is reduced to at most ~14.7 million combinations (alphanumeric, 4 chars), trivially crackable in seconds. While the actual vault decryption still uses the full password, a wrong password that passes verification will produce garbage decryption — crashing the app or corrupting data rather than providing a clear "wrong password" error. |
| **Mitigation** | Use the full master password for verification. Store a salted hash (using the same KDF as key derivation) and compare against it. Alternatively, use authenticated encryption — a failed AEAD decryption inherently serves as password verification. |

---

### ISSUE-04: DEBUG_MODE hardcoded to `true` — vault saved in plain text

| | |
|---|---|
| **Severity** | CRITICAL |
| **File** | `lib/config/env.dart:7`, `lib/models/vault.dart:259-263` |
| **Threat** | The constant `DEBUG_MODE` is hardcoded to `true`. In `vault.dart:259`, the condition `if (appStore.saveJSON.value == true \|\| DEBUG_MODE)` causes the entire vault to be written as a plain JSON file (`vault.json`) on every save — regardless of user settings. All passwords, usernames, URLs, and other secrets are exposed in clear text on the filesystem. |
| **Risk** | Any process or attacker with filesystem access (rooted device, backup extraction, malware, forensic analysis) can read all vault contents without knowing the master password. This completely negates all encryption. |
| **Mitigation** | Set `DEBUG_MODE = false` for production builds. Remove the debug JSON save path entirely or gate it behind a compile-time flag that is never `true` in release builds (e.g., `kDebugMode` from Flutter foundation). |

---

### ISSUE-05: Google OAuth credentials bundled in app binary

| | |
|---|---|
| **Severity** | CRITICAL |
| **File** | `.env` (lines 1-5), `pubspec.yaml` (asset line 84) |
| **Threat** | The `.env` file contains Google OAuth Client ID and Client Secret (including a production Client ID). While `.env` is correctly in `.gitignore`, it is listed as a Flutter asset in `pubspec.yaml`, meaning it is bundled into every release binary. Anyone can extract it from the APK/IPA/app bundle. |
| **Risk** | An attacker can extract the OAuth credentials from the compiled app and use them to impersonate the application, potentially gaining access to users' Google Drive data through phishing or consent screen abuse. |
| **Mitigation** | For mobile apps, use OAuth without a client secret (public clients per RFC 8252). For desktop, use a secure backend proxy or the installed-app OAuth flow without embedding the secret. Revoke the currently exposed credentials and rotate them. Remove `.env` from Flutter assets; inject configuration at build time through `--dart-define` or a platform-specific secure configuration mechanism. |

---

### ISSUE-06: No authenticated encryption (AES-CBC without HMAC)

| | |
|---|---|
| **Severity** | HIGH |
| **File** | `lib/utils.dart:34-43` |
| **Threat** | Encryption uses AES in CBC mode (the default for the `encrypt` package) without any message authentication code. There is no HMAC, no GCM tag, and no integrity check on the ciphertext. |
| **Risk** | An attacker can modify the encrypted vault file without detection. CBC mode is vulnerable to padding oracle attacks if decryption errors are observable (which they are — the app shows error dialogs). Bit-flipping attacks can surgically modify specific ciphertext blocks to alter the decrypted plaintext in predictable ways. |
| **Mitigation** | Switch to AES-GCM (authenticated encryption) or add HMAC-SHA256 over the ciphertext in an Encrypt-then-MAC scheme. Verify the MAC before attempting decryption. |

---

### ISSUE-07: Triple encryption provides false security

| | |
|---|---|
| **Severity** | HIGH |
| **File** | `lib/utils.dart:88-101`, `lib/models/vault.dart:225-237` |
| **Threat** | The `enc3()` / `encBytes3()` functions split an MD5 hash (32 hex chars) into three parts of 8, 8, and 16 characters, then encrypt sequentially with each part as a separate key. Each part is passed through `buildKey()`, which MD5-hashes it again. The first two sub-keys are derived from only 8 hex characters (32 bits of entropy), and due to MD5 collisions the overall scheme does not multiply security. Applying AES three times with related, weak keys derived from the same source password does not provide 3x security — it adds computational cost while the weakest sub-key determines overall strength. |
| **Risk** | The encryption is effectively no stronger than single-pass AES with a weak key. The complexity creates a false sense of security while the actual key space remains small. |
| **Mitigation** | Use a single AES-256-GCM pass with a properly derived 256-bit key (from Argon2id/PBKDF2). Remove the triple encryption scheme entirely. |

---

### ISSUE-08: Master password stored in plain text in secure storage

| | |
|---|---|
| **Severity** | HIGH |
| **File** | `lib/config/store.dart:217-221` |
| **Threat** | When biometric authentication is enabled, the master password is written verbatim to `flutter_secure_storage`: `secureStorage.write(key: SETTING_MASTER_PASSWORD, value: value)`. While `flutter_secure_storage` uses platform-level secure enclaves (Android Keystore / iOS Keychain), the password is stored as retrievable plain text — not as a non-reversible hash. |
| **Risk** | If the device's secure storage is compromised (rooting, jailbreak, backup extraction on older Android versions, forensic tools), the master password is immediately available. The biometric flow retrieves it directly (`getMasterPassword()` at `store.dart:212-214`) and uses it for decryption. |
| **Mitigation** | Instead of storing the master password, store a randomly generated encryption key in the secure enclave. Use biometric auth to unlock access to this key. The master password should never be persisted — only used transiently for key derivation. |

---

### ISSUE-09: Master password held in memory for entire session

| | |
|---|---|
| **Severity** | HIGH |
| **File** | `lib/config/store.dart:34, 236-242` |
| **Threat** | The master password is stored in an `RxString` reactive variable (`password`) throughout the entire app session. Dart strings are immutable and managed by the garbage collector, so the password may persist in memory long after it is needed, with no way to securely zero it out. |
| **Risk** | Memory dump attacks, cold boot attacks, or debugging tools can extract the master password from the process memory. On rooted/jailbroken devices this is trivial. |
| **Mitigation** | Derive the encryption key from the password immediately upon entry, then discard the password. Use `Uint8List` for key material (which can be zeroed). Minimize the window during which secrets exist in memory. |

---

### ISSUE-10: Password not cleared from memory on inactivity timeout

| | |
|---|---|
| **Severity** | HIGH |
| **File** | `lib/config/store.dart:286-290` |
| **Threat** | When the inactivity timer fires, the app navigates to the `MasterPasswordScreen` but does not clear `password.value`. The master password remains in memory even after the user is "locked out." |
| **Risk** | The timeout provides visual lock-out only. A memory inspection at any point after timeout still reveals the master password. |
| **Mitigation** | Clear `password.value` (set to empty string), and ideally zero out any derived key material, when the inactivity timer fires or the app goes to background. |

---

### ISSUE-11: No clipboard auto-clear after copying secrets

| | |
|---|---|
| **Severity** | HIGH |
| **File** | `lib/screens/entry_view.dart:191-203` |
| **Threat** | Passwords and other sensitive fields are copied to the system clipboard with no automatic cleanup. The clipboard is a shared resource — any app can read it (Android 12 and earlier without notification, all versions with background access on some OEMs). |
| **Risk** | Passwords remain in the clipboard indefinitely until overwritten. Clipboard-hijacking malware, clipboard managers, or cloud clipboard sync services (e.g., Samsung, Microsoft) can capture the secret. |
| **Mitigation** | Automatically clear the clipboard after 30-60 seconds using a `Timer` that writes an empty string to `Clipboard.setData()`. Show the user a countdown or notification. On Android 10+, consider using `ClipDescription.EXTRA_IS_SENSITIVE` to prevent clipboard content from appearing in keyboard suggestions. |

---

### ISSUE-12: Templates stored unencrypted on disk

| | |
|---|---|
| **Severity** | HIGH |
| **File** | `lib/models/template_manager.dart:130-133` |
| **Threat** | Templates (which define the structure and field names of vault entries) are saved as plain JSON to `Paranoid/templates.json`. While templates do not contain actual passwords, they reveal the types of accounts stored (e.g., "banking", "social media"), field names, and organizational structure. |
| **Risk** | An attacker with filesystem access can enumerate what types of accounts the user has, even without decrypting the vault. This is a metadata leak that aids targeted attacks. |
| **Mitigation** | Encrypt templates using the same mechanism as the vault (after the encryption is fixed per ISSUE-01/02/06/07). |

---

### ISSUE-13: Tombstones stored unencrypted on disk

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `lib/models/vault.dart:310-314` |
| **Threat** | Tombstone records (tracking deleted entries and templates) are stored in plain JSON at `Paranoid/tombstones.json`. They contain entry/template UUIDs and deletion timestamps. |
| **Risk** | Reveals deletion patterns and timing of credential changes to an attacker with filesystem access. |
| **Mitigation** | Encrypt the tombstones file alongside the vault and templates. |

---

### ISSUE-14: No password strength requirements on master password

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `lib/screens/create_master_password.dart:163-176` |
| **Threat** | The master password creation screen only checks that the two password fields match. There is no minimum length requirement, no complexity check, and no strength meter. A single-character password is accepted. |
| **Risk** | Users may choose weak passwords, making brute-force attacks against the encrypted vault trivially easy — especially given the weak key derivation (ISSUE-01). |
| **Mitigation** | Enforce a minimum of 12 characters. Display a password strength indicator. Optionally check against common password lists. |

---

### ISSUE-15: No rate limiting on master password attempts

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `lib/screens/master_password_screen.dart:122-125`, `lib/screens/loading_screen.dart` |
| **Threat** | There is no limit on the number of password attempts. The user can repeatedly enter wrong passwords with no delay, lockout, or progressive throttling. |
| **Risk** | Enables automated brute-force attacks against the master password on a stolen device. Combined with ISSUE-03 (4-char verification), this is especially dangerous. |
| **Mitigation** | Implement progressive delays after failed attempts (e.g., 1s, 2s, 4s, 8s...). After N failures, require a waiting period. Optionally implement a "wipe after N failures" option. |

---

### ISSUE-16: Inactivity timeout can be disabled (set to 0)

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `lib/config/store.dart:270-272` |
| **Threat** | The inactivity timeout can be set to 0, which disables the auto-lock feature entirely (`if (inactivityTimeout.value == 0) return;`). |
| **Risk** | The app remains unlocked indefinitely on an unattended or stolen device. |
| **Mitigation** | Enforce a minimum timeout (e.g., 1 or 5 minutes). Do not allow disabling auto-lock. |

---

### ISSUE-17: No FLAG_SECURE — app content visible in screenshots and task switcher

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `android/app/src/main/AndroidManifest.xml`, `lib/main.dart` |
| **Threat** | The app does not set `FLAG_SECURE` on Android or the equivalent screen capture prevention on iOS. Passwords and vault contents are visible in the recent apps switcher thumbnail and can be captured via screenshots/screen recording by other apps or the OS. |
| **Risk** | Screenshots taken (intentionally or by malware) while viewing vault entries will capture plain text passwords. |
| **Mitigation** | Set `FLAG_SECURE` on Android (via `FlutterWindowManager` plugin or a platform channel). On iOS, overlay a blur/blank view when the app enters background. |

---

### ISSUE-18: Android backup not disabled

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `android/app/src/main/AndroidManifest.xml` |
| **Threat** | The Android manifest does not set `android:allowBackup="false"` or configure `android:fullBackupContent` to exclude the vault directory. By default, Android includes all app data in ADB and cloud backups. |
| **Risk** | Plain text vault data (vault.json, templates.json, tombstones.json — see ISSUE-04, ISSUE-12, ISSUE-13) and possibly secure storage files can be extracted via `adb backup` or restored onto an attacker's device. |
| **Mitigation** | Add `android:allowBackup="false"` to the `<application>` tag, or define a `fullBackupContent` XML that excludes the `Paranoid/` directory. |

---

### ISSUE-19: No network security configuration (no certificate pinning)

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `android/app/src/main/AndroidManifest.xml` |
| **Threat** | There is no `android:networkSecurityConfig` defined. The app communicates with Google Drive APIs without certificate pinning. |
| **Risk** | On compromised networks (rogue WiFi, corporate proxies), a man-in-the-middle attacker with a trusted CA certificate could intercept sync traffic, capturing OAuth tokens and potentially encrypted vault data. |
| **Mitigation** | Add a `network_security_config.xml` that pins Google API certificates and disallows user-installed CAs for production builds. |

---

### ISSUE-20: iOS encryption declaration incorrect

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `ios/Runner/Info.plist:29-30` |
| **Threat** | `ITSAppUsesNonExemptEncryption` is set to `false`, yet the app uses AES encryption via the `encrypt` and `crypto` packages. This is an incorrect declaration for App Store compliance. |
| **Risk** | App Store rejection or legal/export compliance issues. Not a direct security vulnerability, but impacts ability to distribute the app. |
| **Mitigation** | Set `ITSAppUsesNonExemptEncryption` to `true` and include the required `ITSEncryptionExportComplianceCode`, or file the appropriate encryption registration with the U.S. BIS. |

---

### ISSUE-21: Sync uploads templates and tombstones as plain text to Google Drive

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `lib/sync/sync_engine.dart:378-379` |
| **Threat** | During sync, `templates.json` and `tombstones.json` are uploaded to Google Drive as plain text. Only the vault entries are encrypted. |
| **Risk** | Anyone with access to the Google Drive folder (compromised account, shared link, Google employee, legal subpoena) can see the user's template structure, field names, and deletion history. |
| **Mitigation** | Encrypt templates and tombstones with the same sync encryption key before uploading. |

---

### ISSUE-22: Temporary files not securely deleted

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `lib/models/vault.dart:356-368` |
| **Threat** | During export, a plain text ZIP file is created on disk before encryption. It is then deleted with `file.delete()`, which only removes the directory entry — the file contents remain on the storage medium until overwritten. |
| **Risk** | Forensic recovery tools can retrieve the deleted unencrypted backup file from device storage. |
| **Mitigation** | Encrypt directly in memory without writing an intermediate plain text file to disk. If intermediate files are unavoidable, overwrite them with random data before deletion (though this is not guaranteed on flash storage). |

---

### ISSUE-23: Sensitive data in debug logs

| | |
|---|---|
| **Severity** | MEDIUM |
| **File** | `lib/sync/google_drive_backend.dart`, `lib/sync/sync_engine.dart:128-130`, `lib/config/store.dart:275` |
| **Threat** | The app extensively logs via `zprint()`: user email addresses on Google sign-in, encryption key lengths, sync manifest versions, stack traces on errors, and app lifecycle events. On Android, these are written to logcat, readable by any app with `READ_LOGS` permission or via `adb logcat`. |
| **Risk** | Sensitive information disclosure through logs. Email addresses, error details revealing internal structure, and encryption key lengths (useful for fingerprinting the crypto implementation). |
| **Mitigation** | Remove or guard all `zprint()` calls behind a compile-time debug check (e.g., `kDebugMode`). Never log email addresses, key lengths, or stack traces in production. |

---

### ISSUE-24: Error messages leak internal details to the user

| | |
|---|---|
| **Severity** | LOW |
| **File** | `lib/models/vault.dart:378, 428-429`, `lib/sync/sync_engine.dart:109, 180-181` |
| **Threat** | Exception messages are displayed directly in alert dialogs: `alertDialog(title: 'Error', content: e.toString())` and `_showError('Sync failed: ${e.toString()}')`. Raw exception strings may include file paths, class names, stack frames, and internal state. |
| **Risk** | Information leakage that helps an attacker understand the app's internals. Minor in a local-only context, but relevant if screenshot-shared or if the app's error reporting grows. |
| **Mitigation** | Show user-friendly error messages. Log the full exception details only to a secure debug channel. |

---

### ISSUE-25: Sync password uses unsalted SHA-256

| | |
|---|---|
| **Severity** | LOW |
| **File** | `lib/utils.dart:84-86` |
| **Threat** | The sync password is hashed with a single pass of SHA-256 without a salt: `sha256.convert(utf8.encode(password)).toString()`. This hash is then used as the encryption key for sync data. |
| **Risk** | Vulnerable to rainbow table attacks and precomputed hash lookups. SHA-256 is fast (~billions/sec on GPU), making brute-force practical for weak passwords. |
| **Mitigation** | Use a proper KDF (Argon2id, PBKDF2) with a random salt for the sync password, consistent with the master password fix. |

---

## Summary Table

| # | Issue | Severity | Category |
|---|-------|----------|----------|
| 01 | MD5 key derivation | CRITICAL | Cryptography |
| 02 | Deterministic IV | CRITICAL | Cryptography |
| 03 | 4-char password verification | CRITICAL | Authentication |
| 04 | DEBUG_MODE=true, plain text vault | CRITICAL | Data Storage |
| 05 | OAuth secrets in app binary | CRITICAL | Secrets Management |
| 06 | No authenticated encryption | HIGH | Cryptography |
| 07 | Weak triple encryption scheme | HIGH | Cryptography |
| 08 | Master password in secure storage | HIGH | Authentication |
| 09 | Password in memory all session | HIGH | Memory Safety |
| 10 | Password not cleared on timeout | HIGH | Session Management |
| 11 | No clipboard auto-clear | HIGH | Data Leakage |
| 12 | Unencrypted templates on disk | HIGH | Data Storage |
| 13 | Unencrypted tombstones on disk | MEDIUM | Data Storage |
| 14 | No password strength requirements | MEDIUM | Authentication |
| 15 | No rate limiting on login | MEDIUM | Authentication |
| 16 | Inactivity timeout can be disabled | MEDIUM | Session Management |
| 17 | No FLAG_SECURE (screenshots) | MEDIUM | Platform Security |
| 18 | Android backup not disabled | MEDIUM | Platform Security |
| 19 | No certificate pinning | MEDIUM | Network Security |
| 20 | iOS encryption declaration wrong | MEDIUM | Compliance |
| 21 | Plain text sync of templates/tombstones | MEDIUM | Sync Security |
| 22 | Temp files not securely deleted | MEDIUM | Data Storage |
| 23 | Sensitive data in debug logs | MEDIUM | Information Disclosure |
| 24 | Error messages leak internals | LOW | Information Disclosure |
| 25 | Unsalted SHA-256 for sync password | LOW | Cryptography |

---

## Recommended Remediation Priority

### Immediate (blocks any production release)

1. **Set `DEBUG_MODE = false`** — this is a one-line fix that stops writing plain text vault to disk (ISSUE-04)
2. **Revoke and rotate the Google OAuth credentials** that are embedded in the app (ISSUE-05)
3. **Replace the entire encryption layer**: swap MD5 key derivation for Argon2id/PBKDF2, use random IVs, switch to AES-256-GCM, remove the triple encryption scheme (ISSUE-01, 02, 06, 07)
4. **Fix password verification** to use the full password with the new KDF (ISSUE-03)

### Short-term (before next release)

5. Fix biometric flow to not store the master password in plain text (ISSUE-08)
6. Clear password from memory on timeout and background (ISSUE-09, 10)
7. Add clipboard auto-clear timer (ISSUE-11)
8. Encrypt templates and tombstones on disk and in sync (ISSUE-12, 13, 21)
9. Add `android:allowBackup="false"` and `FLAG_SECURE` (ISSUE-17, 18)

### Medium-term

10. Add password strength requirements and rate limiting (ISSUE-14, 15)
11. Add network security config with certificate pinning (ISSUE-19)
12. Clean up debug logging for production (ISSUE-23, 24)
13. Fix iOS encryption compliance declaration (ISSUE-20)
14. Secure temp file handling during export (ISSUE-22)
15. Enforce minimum inactivity timeout (ISSUE-16)
16. Use proper KDF for sync password (ISSUE-25)
