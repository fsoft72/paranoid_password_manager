# Desktop Port to Rust + egui — Design Spec

**Date:** 2026-10-09
**Status:** Implemented in `desktop-rs/` (see `desktop-rs/README.md`); decisions of §14 applied
**Project:** Paranoid Password Manager
**Source app:** Flutter 2.0.1 (`lib/`, ~12k LOC Dart)

## 1. Sommario

Riscrivere l'app **desktop** (Linux, macOS, Windows) in **Rust** con **egui/eframe**, mantenendo **compatibilità binaria al 100%** con i file prodotti dall'app Flutter (`vault.meta`, `vault.enc`, `templates.enc`, `otp.enc`, `workspaces.enc`, `tombstones.enc`, `sync_manifest.json`, backup `.zip`/`.xzip`).
Flutter resta in uso per Android/iOS. Le due app devono poter coesistere sullo stesso vault e sullo stesso remote Google Drive.

## 2. Obiettivi

- Parità funzionale con la versione desktop Flutter per: vault, template, workspace, OTP/TOTP, sync Google Drive, backup/import.
- Apertura e scrittura di vault esistenti senza perdita di dati e senza rompere il client Flutter (round-trip in entrambe le direzioni).
- Un unico binario nativo per piattaforma, senza runtime Flutter.
- Crypto e logica di merge in un crate separato dalla UI, testabile senza GUI.
- Zeroizzazione delle chiavi in memoria al lock.

## 3. Non-Obiettivi (v1)

| Escluso | Motivo |
|---|---|
| Biometria (Windows Hello, Touch ID) e **fast unlock** | Non richiesto per la v1; `derivedKey` non viene mai persistito su disco. |
| Scansione QR da camera (`otp_scan_screen`) | Su desktop poco utile; l'import avviene via URI `otpauth://` incollato, file 2FAS, o immagine QR da file (opzionale, v1.1). |
| Nuovo formato di cifratura (Argon2, XChaCha20) | Si mantiene il formato 4 esistente. Eventuale format 5 è fuori scope. |
| Altri backend di sync (FTP, WebDAV) | L'astrazione `SyncBackend` viene mantenuta, ma solo Google Drive è implementato. |
| Localizzazione | UI solo in inglese, come l'app attuale. |
| Migrazione dei formati legacy 1–3 | Vedi §5.6: leggere solo format 4; per format ≤3 l'app mostra "apri prima con l'app Flutter ≥ 2.x per migrare". |
| Auto-update (`upgrader`) | Distribuzione via release GitHub / AppImage / dmg / msi. |

## 4. Decisioni

| # | Decisione | Scelta |
|---|---|---|
| 1 | Compatibilità dati | 100% con formato 4 (round-trip con Flutter) |
| 2 | Piattaforme | Linux, macOS, Windows |
| 3 | Scope v1 | Vault + workspace + template, OTP/TOTP, sync Google Drive |
| 4 | Layout repo | Cartella `desktop-rs/` nello stesso repo, workspace Cargo |
| 5 | Biometria / fast unlock | Fuori scope v1 |
| 6 | Crypto | Crate RustCrypto (`aes-gcm`, `pbkdf2`, `hkdf`, `sha2`, `hmac`) |
| 7 | Segreti locali (token OAuth, sync password) | Keyring di sistema via crate `keyring`, fallback `secrets.enc` (vedi §14) |

## 5. Formato dati (contratto di compatibilità)

Questa sezione è **normativa**: il codice Rust deve riprodurre esattamente questi byte. Riferimenti Dart tra parentesi.

### 5.1 Directory dati

`<documents>/Paranoid/` dove `<documents>` è `getApplicationDocumentsDirectory()` di Flutter (`lib/config/store.dart:185`):

| OS | Percorso |
|---|---|
| Linux | `$XDG_DOCUMENTS_DIR` (tipicamente `~/Documents`) |
| Windows | `%USERPROFILE%\Documents` |
| macOS | **Sandboxed** (`com.apple.security.app-sandbox` attivo): `~/Library/Containers/<bundle-id>/Data/Documents`. L'app Rust non è sandboxata di default, quindi deve cercare prima il container e poi `~/Documents`, con override da CLI/config (`--data-dir`). |

Crate suggerito: `directories` / `dirs` (`dirs::document_dir()`). Override sempre disponibile via `--data-dir`.

### 5.2 File su disco

| File | Contenuto | Cifrato |
|---|---|---|
| `vault.meta` | JSON: `version`, `dt`, `enc`, `format`, `salt` (b64), `iterations`, `kdf` | no (contiene solo check token) |
| `vault.enc` | `{"entries":[VaultEntry…]}` | sì (`enc3`) |
| `templates.enc` | `{"templates":[FormTemplate…]}` | sì |
| `otp.enc` | `{"otpEntries":[OtpEntry…]}` | sì |
| `workspaces.enc` | `{"version":1,"workspaces":[Workspace…]}` | sì |
| `tombstones.enc` | `{"tombstones":[Tombstone…]}` | sì |
| `sync_manifest.json` | `{"version","lastModified","deviceId"}` | no |
| `vault.json` | copia in chiaro se `saveJSON` attivo | no (opzionale, vedi §11) |

Tutte le scritture sono atomiche: scrivere `<file>.tmp` e poi `rename`. Il `.tmp` deve stare nella stessa directory.

### 5.3 Derivazione chiave (`lib/utils.dart`, `lib/config/store.dart:661`)

Parametri di `vault.meta` letti dal file; default se assenti: `iterations = 600000`, `kdf` assente = schema legacy.

**Schema `pbkdf2_hkdf` (corrente):**

```
prk       = PBKDF2-HMAC-SHA256(password_utf8, salt, iterations, dkLen = 32)
keyMat[96] = HKDF-Expand-SHA256(prk, info = "paranoid_v2_key_material", L = 96)
key1 = keyMat[0..32]   key2 = keyMat[32..64]   key3 = keyMat[64..96]
```

- `HKDF-Expand` **senza** fase Extract (il PRK è l'output PBKDF2 diretto), `T(i) = HMAC(prk, T(i-1) || info || i)`.
- Iterazioni correnti: **210 000** (`PBKDF2_ITERATIONS`). Salt 16 byte random.

**Schema legacy (senza campo `kdf`):** `keyMat = PBKDF2(password, salt, iterations, dkLen = 96)` direttamente. Va supportato in lettura; alla prima apertura va migrato (§5.5).

### 5.4 `enc3` / `dec3` — cifratura a triplo strato (String)

Usata per tutti i file `*.enc` (`lib/models/vault.dart:enc3`).

```
n1,n2,n3 = 3 nonce random da 12 byte
c1 = base64( AES-256-GCM(key1, n1, plaintext_utf8) )        // ct || tag(16)
c2 = base64( AES-256-GCM(key2, n2, utf8(c1)) )
c3 = base64( AES-256-GCM(key3, n3, utf8(c2)) )
output = "gcm:" + base64(n1 || n2 || n3) + ":" + c3
```

> ⚠️ **Trappola di compatibilità:** gli strati 2 e 3 cifrano la **stringa base64** dello strato precedente (come testo UTF‑8), non i byte grezzi. Il risultato è che il ciphertext cresce ~×1.33 per strato. Il Rust deve fare lo stesso, altrimenti i file non sono interoperabili.

Decifratura: strip di `gcm:`, split al primo `:` successivo, decode dei 36 byte di nonce, poi strato 3 → 2 → 1. Un tag GCM non valido è un errore ("wrong key or tampered").

### 5.5 `vault.meta` e verifica password

```json
{ "version": "2.0.1", "dt": 1700000000000, "enc": "gcm:<b64 nonce>:<b64 ct>",
  "format": 4, "salt": "<b64 16B>", "iterations": 210000, "kdf": "pbkdf2_hkdf" }
```

- `enc` è un **singolo strato** AES-256-GCM con `key1`: plaintext `paranoid_enc_check_v4`, nonce 12 byte, formato `gcm:` + b64(nonce) + `:` + b64(ct||tag).
- Password corretta ⇔ decifratura GCM riuscita **e** plaintext uguale.
- **Migrazione KDF** (se `kdf` assente o `iterations != 210000`): ri-derivare con nuovo salt + HKDF, ri-cifrare `vault.enc`, `tombstones.enc`, `otp.enc`, `workspaces.enc` (⚠️ la funzione Dart `_migrateKdf` **non** ri-cifra `templates.enc`; è un bug latente da verificare — vedi §14), riscrivere `vault.meta`. Il Rust deve farlo per tutti i file e per `templates.enc`.
- Il Rust deve **rifiutare** di scrivere un vault se `format > 4` (futuro) per non corromperlo.

### 5.6 Formati legacy (1–3)

`dec3` in Dart accetta ancora SIC/MD5 (sunset a 3.0.0). **Decisione v1:** non portare questo codice. Se `format < 4` l'app Rust mostra un errore chiaro con istruzioni per migrare con l'app Flutter. Riduce superficie d'attacco e codice crittografico deprecato.

### 5.7 `enc3` su byte (backup `.xzip`)

`encBytes3` (distinta da `enc3`): output binario `GCM_MAGIC("GCM\0") || n1(12) || n2(12) || n3(12) || ct`, con strati sui **byte** (non base64). Il file `.xzip` è `salt(16) || encBytes3(zip)`, chiave derivata con **PBKDF2 diretto a 96 byte** (nessun HKDF) a 210 000 iterazioni dalla password di backup. Per backward compat va letto anche il formato SIC (IV da 16 byte) solo se strettamente necessario — default: non supportato (§5.6).

### 5.8 Modelli JSON

Nomi dei campi e default identici a Dart. Campi sconosciuti vanno **preservati** al round-trip (`#[serde(flatten)] extra: Map<String, Value>`) così versioni future di Flutter non perdono dati quando Rust riscrive.

| Modello | Campi |
|---|---|
| `VaultEntry` | `id`, `title`, `values: {fieldId: string}`, `idTemplate`, `customFields: [FieldDescription]`, `icon?`, `iconColor?`, `lastModified` (ms), `workspaceIds: [string]` |
| `FormTemplate` | `id`, `name` (salvato **lowercase**), `fields: [FieldDescription]`, `icon?`, `iconColor?`, `preferred` (default false), `lastModified` |
| `FieldDescription` | `id`, `name`, `type` (`text`/`date`/`number`/`url`/`section`/`file`, default `text`), `sensitive`, `url`, `required` |
| `OtpEntry` | `id`, `serviceName`, `username`, `secret`, `algorithm` (`SHA1`/`SHA256`/`SHA512`), `digits` (6), `period` (30), `icon?`, `iconColor?`, `order`, `lastModified`, `workspaceIds` |
| `Workspace` | `id`, `name`, `lastModified` |
| `Tombstone` | `id`, `type` (`entry`/`template`/`otp`/`workspace`), `deletedAt` (ms) |
| `SyncManifest` | `version`, `lastModified`, `deviceId` |

Tutti i timestamp sono **millisecondi da epoch** (interi). Gli ID sono UUID v4 stringa.

### 5.9 Template di default

Se non esistono template, creare `website` (`name`, `url`[url], `username`, `password`[sensitive]) ed `email` (`email`, `password`[sensitive], `imap`, `smtp`, `imap_port`[number], `smtp_port`[number]) con **id = nome** (`"website"`, `"email"`), come `AppStore.createTemplates()`.

## 6. Sync Google Drive (contratto)

### 6.1 File remoti

Cartella Drive `ParanoidPasswordManager` (configurabile). File: `sync_manifest.json`, `vault.enc`, `templates.json` (**in chiaro**), `tombstones.json` (**in chiaro**), `otp.enc`, `workspaces.enc`. Scope OAuth: `drive.file`.

> ⚠️ `templates.json` e `tombstones.json` remoti sono in chiaro per design attuale (la cifratura locale è stata aggiunta dopo). Il Rust deve mantenere lo stesso comportamento per interoperare. Segnalare in §14 come problema di sicurezza noto, da risolvere in una versione di formato successiva coordinata con Flutter.

Upload: dati in parallelo, **manifest per ultimo**. Download: tutti in parallelo.

### 6.2 Chiave di sync

- Se esiste `syncPassword`: `syncHash = base64(PBKDF2(syncPassword, "paranoid_sync_v1_kdf_salt", 210000, 96B))` (**PBKDF2 diretto, senza HKDF**).
- `syncKeyMaterial = PBKDF2(password = syncHash, salt = utf8(syncHash[0..16]), 210000, 96B)` (PBKDF2 diretto a 96 byte).
- Se non esiste: `syncKeyMaterial = derivedKey` del vault.
- `vault.enc`, `otp.enc`, `workspaces.enc` remoti sono cifrati con `enc3(…, syncKeyMaterial)`.

### 6.3 Algoritmo di merge (`sync_engine.dart`)

Per ogni tipo (`entry`, `template`, `otp`, `workspace`):

1. Unire tombstone locali+remote per `(type,id)` tenendo il `deletedAt` maggiore.
2. Per ogni id presente in locale o remoto:
   - se esiste tombstone: tenere l'item più recente **solo se** `lastModified > deletedAt`, altrimenti scartare;
   - se in entrambi: vince `lastModified` maggiore (a parità vince **locale**);
   - altrimenti l'unico presente.
3. Replay tombstone `workspace`: rimuovere l'id da `workspaceIds` di tutte le voci e OTP; se era il workspace corrente, resettare a `""`.
4. Salvare in locale (bump manifest, **senza** notificare lo scheduler), poi push.

Confronto manifest: `local.isOlderThan(remote)` ⇔ `remote.version > local.version` oppure (uguali e `remote.lastModified > local.lastModified`).

### 6.4 Scheduler

Debounce 5 s dopo modifica locale; polling ogni 60 s; backoff in caso di errore fino a 300 s; una sola sync alla volta con flag `pendingResync`; stop al lock e quando la finestra perde il focus.

### 6.5 OAuth desktop

Flusso loopback (RFC 8252): server HTTP su `127.0.0.1:<porta libera>`, apertura browser, PKCE, `prompt=consent` + `access_type=offline` per ottenere sempre il refresh token. Crate: `oauth2` + `reqwest` + `tiny_http`/`axum`. Client ID/Secret da config utente (come ora: `GOOGLE_CLIENT_ID`/`GOOGLE_CLIENT_SECRET` in `.env`) con possibilità di embedding a build-time via `option_env!`. Token persistiti nel keyring di sistema, chiave `google_drive_credentials`.

Le query Drive devono usare l'escape `\` e `'` (`_escapeQueryValue`).

## 7. Funzionalità e schermate da portare

| Schermata Flutter | Equivalente egui | Note |
|---|---|---|
| `create_master_password` | `ui::create_vault` | Indicatore forza password; conferma doppia; generatore |
| `master_password_screen` | `ui::unlock` | Progress bar KDF reale; rate-limit esponenziale 1,2,4…300 s (non in debug) |
| `loading_screen` | stato `Loading` | Caricamento in thread worker |
| `home` | `ui::home` | Lista, ricerca (`match` su titolo + campi non sensibili), filtro workspace, menu, sync status |
| `entry_view` | `ui::entry_view` | Campi sensibili mascherati, copia con auto-clear clipboard 30 s |
| `entry_edit` + `template_choose` | `ui::entry_edit` | Cambio template, campi custom, workspace, icona/colore |
| `template_manager/edit/field_edit` | `ui::templates` | CRUD, duplica, preferiti |
| `workspace_selection` | `ui::workspaces` | CRUD con regole di unicità case-insensitive |
| `otp_list/edit` | `ui::otp` | Countdown TOTP, riordino, import/export 2FAS, import URI `otpauth://` |
| `config_screen` (Security/Sync/Misc) | `ui::settings` | Inactivity timeout, save JSON, sync, backup |
| `export_data_screen`, backup | `ui::backup` | `.zip` in chiaro e `.xzip` cifrato, dialog file nativi (`rfd`) |
| Icone | font icone | Vedi §9 |

Da replicare anche: auto-lock per inattività (timer; su desktop basato su assenza di input), lock alla chiusura, clipboard clear, rate-limiting login.
Non portati: biometria, fast unlock, screenshot blocking (`no_screenshot`, mobile only), scanner QR camera.

## 8. Architettura

```
desktop-rs/
├── Cargo.toml                  # [workspace]
├── crates/
│   ├── paranoid-core/          # NESSUNA dipendenza da UI
│   │   ├── crypto/             # kdf.rs, hkdf.rs, enc3.rs, bytes3.rs, check_token.rs
│   │   ├── model/              # vault_entry, form_template, field, otp_entry, workspace, tombstone, manifest
│   │   ├── store/              # vault_dir.rs (io atomico), vault.rs, otp.rs, workspaces.rs, templates.rs
│   │   ├── otp/                # totp.rs (RFC 6238), uri.rs (otpauth), twofas.rs
│   │   ├── backup/             # zip + xzip
│   │   └── sync/               # backend trait, engine (merge puro), scheduler
│   ├── paranoid-gdrive/        # backend Google Drive (reqwest + oauth2)
│   └── paranoid-app/           # eframe/egui: UI, stato, worker thread
└── tests/fixtures/             # vault di riferimento generati da Flutter
```

**Stato e concorrenza.** `eframe` è sincrono, immediate-mode. Il lavoro pesante (PBKDF2 ~1–3 s, I/O, rete) gira su thread worker (`std::thread` + `crossbeam-channel` o `tokio` solo nel crate gdrive); la UI riceve eventi via canale e chiama `ctx.request_repaint()`. Nessun lock tenuto durante il paint.

**Sicurezza in memoria.** `zeroize::Zeroizing<[u8;96]>` per la chiave derivata, `secrecy::SecretString` per password; `mlock`/`VirtualLock` best-effort (`region` o `memsec`); azzerare al lock/chiusura. Campi sensibili in UI mai loggati.

**Clipboard.** `arboard`, con thread di auto-clear a 30 s cancellabile; cancellare solo se il contenuto è ancora quello copiato.

**Crate previsti:** `eframe`/`egui`, `aes-gcm`, `pbkdf2`, `hkdf`, `hmac`, `sha1`, `sha2`, `base64`, `serde`/`serde_json`, `uuid`, `zeroize`, `secrecy`, `zip`, `rfd`, `arboard`, `directories`, `keyring`, `reqwest` (rustls), `oauth2`, `thiserror`, `tracing`.

## 9. UI / Design

- Seguire `TEMPLATE.md` (palette dark-blu: `DEEP_DARK #161620`, `NAVY_DARK #0D1030`, `PRIMARY #3E6AE6`, `SECONDARY #6D85D3`, `ERROR #CF6679`, ecc.) mappata in un `Theme` egui custom (`Visuals`).
- Layout desktop a due pannelli (lista | dettaglio) al posto della navigazione a stack mobile.
- Icone: le icone sono nomi di `material_design_icons_flutter` (`lib/icons.dart`) salvati come stringhe nel vault. Serve una tabella nome → glifo con il font **Material Design Icons** (TTF incluso con `include_bytes!`); icona sconosciuta → fallback generico, il valore originale va preservato al salvataggio.
- Il campo `icon` e `iconColor` non vanno mai riscritti se l'utente non li modifica.

## 10. Test e verifica

1. **Golden fixtures da Flutter.** Un piccolo script Dart (`dart run`) genera una directory `Paranoid/` completa con password nota (`vault.meta`, tutti gli `*.enc`, manifest, backup `.xzip`). Il Rust deve decifrarla e produrre gli stessi dati.
2. **Round-trip inverso.** Rust scrive un vault; un test Dart (`flutter test`) lo apre con `Vault.checkMasterPassword()` + `entriesLoad()`.
3. **Vettori noti** per PBKDF2/HKDF (RFC 6070 e RFC 5869) e TOTP (RFC 6238, SHA1/256/512).
4. **Merge**: portare i casi di `test/models/*` e testare proprietà (idempotenza, commutatività su `lastModified` distinti, tombstone vs. ricreazione).
5. **Parser**: `otpauth://`, 2FAS JSON (anche export → import).
6. CI: `cargo fmt --check`, `clippy -D warnings`, `cargo test` su ubuntu/macos/windows.

## 11. Sicurezza

- `saveJSON` (copia in chiaro `vault.json`): replicare ma **default off** e con avviso; cancellare il file stantio quando disattivato (come `entriesSave`).
- Nessun logging di password, chiavi, segreti OTP.
- Nessun fallback a stringhe non cifrate se la decifratura fallisce.
- Rate-limit di login in-memory; non bypassabile cambiando schermata.
- Binario con `panic = "abort"` e `strip` in release; niente `unwrap()` su input del file.
- Aggiornare la lista di rischi noti: `templates.json`/`tombstones.json` remoti in chiaro (§6.1), `_migrateKdf` che dimentica `templates.enc` (§5.5).

## 12. Distribuzione

| OS | Artefatto |
|---|---|
| Linux | AppImage (sostituisce `work/scripts/linux_build_appimage.py`) |
| macOS | `.app` firmato + `.dmg` universal (`cargo-bundle`/`cargo-packager`) |
| Windows | `.msi`/installer + exe portabile |

Version in un unico punto (`Cargo.toml` workspace) e allineata a `pubspec.yaml` dallo script `work/scripts/version-update.sh`.

## 13. Piano a fasi (indicativo)

1. **Core crypto + modelli** — KDF, `enc3`/`dec3`, check token, modelli serde, fixture e test di compatibilità. *Gate: apre il vault Flutter di test.*
2. **Store + vault CRUD senza UI** — lettura/scrittura atomica, migrazione KDF, tombstone, workspace, template.
3. **UI base** — creazione vault, unlock, home, vista/modifica voce, copia clipboard.
4. **Template, workspace, ricerca, settings, auto-lock.**
5. **OTP** — TOTP, lista, import/export 2FAS, URI.
6. **Backup** — `.zip`/`.xzip` import/export.
7. **Sync** — backend Drive, OAuth loopback, engine, scheduler, banner stato.
8. **Packaging, CI, documentazione, release.**

## 14. Decisioni prese sulle domande aperte e rischi residui

1. **Segreti locali:** keyring di sistema (`keyring`: libsecret / Keychain / Credential Manager). **Fallback** se non disponibile (es. Linux senza Secret Service): file `secrets.enc` cifrato con `enc3` usando la chiave derivata dalla master password; disponibile solo a vault sbloccato.
2. **macOS:** l'app Rust legge e scrive il vault nel **container sandboxato** di Flutter (`~/Library/Containers/<bundle-id>/Data/Documents/Paranoid`), con override `--data-dir`.
3. **Credenziali Google OAuth:** stesso comportamento di Flutter. Default incorporato a build-time (`option_env!("GOOGLE_CLIENT_ID")`/`GOOGLE_CLIENT_SECRET`, da secrets CI, mai nel repo) con override dell'utente nelle impostazioni Sync, salvato nel keyring e prioritario sul default.
4. **Sync in chiaro:** `templates.json` e `tombstones.json` remoti restano **in chiaro** per compatibilità con Flutter. Rischio noto, da risolvere con un cambio di formato coordinato su entrambi i client.

### Rischi residui

- **`_migrateKdf` non ri-cifra `templates.enc`:** verificare con una fixture se è un bug reale in Flutter; se sì correggerlo anche lato Dart.
- **Icone:** serve l'elenco dei nomi in `lib/icons.dart` e il font; verificare la licenza di redistribuzione.
- **Convivenza:** mantenere le cartelle `linux/ macos/ windows/` di Flutter finché la parità non è raggiunta.
