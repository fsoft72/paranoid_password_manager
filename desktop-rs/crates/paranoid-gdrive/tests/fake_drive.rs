//! Runs the real backend against an in-process fake of the Google OAuth + Drive v3 endpoints.
use paranoid_core::crypto::*;
use paranoid_core::model::*;
use paranoid_core::settings::*;
use paranoid_core::store::Vault;
use paranoid_core::sync::*;
use paranoid_gdrive::*;
use std::collections::HashMap;
use std::sync::atomic::AtomicBool;
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Default)]
struct State {
    files: Vec<(String, String, Option<String>, String, bool)>, // id, name, parent, content, is_folder
    next: u32,
    valid_token: String,
    refreshes: u32,
    auth_codes: u32,
    last_challenge: String,
    verifier_ok: bool,
    queries: Vec<String>,
    downloads: u32,
    /// File names of the uploads, in the order the server handled them.
    uploads: Vec<String>,
    /// Ids moved to the trash (a trashed folder trashes its children too).
    trashed: Vec<String>,
    /// Store uploads truncated while still answering 200.
    corrupt_uploads: bool,
}

impl State {
    /// Whether the file or its parent folder is in the trash.
    fn is_trashed(&self, id: &str, parent: Option<&str>) -> bool {
        self.trashed
            .iter()
            .any(|t| t == id || Some(t.as_str()) == parent)
    }
}

fn unquote(q: &str) -> Vec<String> {
    // extracts every '...' literal, honouring \' and \\ escapes
    let (mut out, mut cur, mut inq, mut esc) = (vec![], String::new(), false, false);
    for c in q.chars() {
        if inq {
            if esc {
                cur.push(c);
                esc = false;
            } else if c == '\\' {
                esc = true;
            } else if c == '\'' {
                out.push(std::mem::take(&mut cur));
                inq = false;
            } else {
                cur.push(c);
            }
        } else if c == '\'' {
            inq = true;
        }
    }
    out
}

fn start(state: Arc<Mutex<State>>) -> String {
    let server = tiny_http::Server::http("127.0.0.1:0").unwrap();
    let base = format!(
        "http://127.0.0.1:{}",
        server.server_addr().to_ip().unwrap().port()
    );
    std::thread::spawn(move || {
        for mut req in server.incoming_requests() {
            // One thread per request: the client sends uploads concurrently.
            let state = state.clone();
            std::thread::spawn(move || {
                let url = url::Url::parse(&format!("http://h{}", req.url())).unwrap();
                let q: HashMap<String, String> = url
                    .query_pairs()
                    .map(|(k, v)| (k.into_owned(), v.into_owned()))
                    .collect();
                let mut body = String::new();
                req.as_reader().read_to_string(&mut body).unwrap();
                let auth = req
                    .headers()
                    .iter()
                    .find(|h| h.field.equiv("Authorization"))
                    .map(|h| h.value.to_string())
                    .unwrap_or_default();
                let ctype = req
                    .headers()
                    .iter()
                    .find(|h| h.field.equiv("Content-Type"))
                    .map(|h| h.value.to_string())
                    .unwrap_or_default();
                // The vault upload is slow on purpose: if it were sent in
                // parallel with the templates, the templates would land first.
                if req.url().starts_with("/upload/files") && body.contains(r#""name":"vault.enc""#)
                {
                    std::thread::sleep(Duration::from_millis(150));
                }
                let mut st = state.lock().unwrap();
                let path = url.path().to_string();
                let method = req.method().as_str().to_string();
                let json = |v: serde_json::Value| {
                    tiny_http::Response::from_string(v.to_string()).with_header(
                        tiny_http::Header::from_bytes(
                            &b"Content-Type"[..],
                            &b"application/json"[..],
                        )
                        .unwrap(),
                    )
                };
                let resp = if path == "/token" {
                    let f: HashMap<String, String> = url::form_urlencoded::parse(body.as_bytes())
                        .into_owned()
                        .collect();
                    if f["grant_type"] == "authorization_code" {
                        st.auth_codes += 1;
                        use base64::Engine;
                        use sha2::Digest;
                        let ch = base64::engine::general_purpose::URL_SAFE_NO_PAD
                            .encode(sha2::Sha256::digest(f["code_verifier"].as_bytes()));
                        st.verifier_ok = f["code"] == "the-code" && ch == st.last_challenge;
                        st.valid_token = "AT1".into();
                        json(
                            serde_json::json!({"access_token":"AT1","refresh_token":"RT","expires_in":3600,"scope":"https://www.googleapis.com/auth/drive.file"}),
                        )
                    } else {
                        st.refreshes += 1;
                        st.valid_token = format!("AT-refreshed-{}", st.refreshes);
                        json(serde_json::json!({"access_token":st.valid_token,"expires_in":3600}))
                    }
                } else if auth != format!("Bearer {}", st.valid_token) {
                    json(serde_json::json!({"error":"unauthorized"})).with_status_code(401)
                } else if method == "GET" && path == "/drive/files" {
                    let lits = unquote(&q["q"]);
                    st.queries.push(q["q"].clone());
                    let is_folder_q = q["q"].contains("mimeType");
                    let is_name_q = q["q"].contains("name =");
                    let res: Vec<_> = st
                        .files
                        .iter()
                        .filter(|f| !st.is_trashed(&f.0, f.2.as_deref()))
                        .filter(|f| {
                            if is_folder_q {
                                f.4 && f.1 == lits[0]
                            } else if is_name_q {
                                !f.4 && f.1 == lits[0] && f.2.as_deref() == Some(lits[1].as_str())
                            } else {
                                // whole-folder listing: '<folder id>' in parents
                                !f.4 && f.2.as_deref() == Some(lits[0].as_str())
                            }
                        })
                        .map(|f| serde_json::json!({"id":f.0,"name":f.1}))
                        .collect();
                    json(serde_json::json!({"files":res}))
                } else if method == "POST" && path == "/drive/files" {
                    let m: serde_json::Value = serde_json::from_str(&body).unwrap();
                    st.next += 1;
                    let id = format!("id{}", st.next);
                    st.files.push((
                        id.clone(),
                        m["name"].as_str().unwrap().into(),
                        None,
                        String::new(),
                        true,
                    ));
                    json(serde_json::json!({"id":id}))
                } else if method == "GET" && path.starts_with("/drive/files/") {
                    let id = path.trim_start_matches("/drive/files/").to_string();
                    let metadata_only = q.get("alt").map(String::as_str) != Some("media");
                    if !metadata_only {
                        st.downloads += 1;
                    }
                    match st.files.iter().find(|f| f.0 == id) {
                        Some(f) if metadata_only => {
                            use sha2::Digest;
                            let sum: String = sha2::Sha256::digest(f.3.as_bytes())
                                .iter()
                                .map(|b| format!("{b:02x}"))
                                .collect();
                            json(serde_json::json!({
                                "id": f.0,
                                "name": f.1,
                                "trashed": st.is_trashed(&f.0, f.2.as_deref()),
                                "sha256Checksum": sum,
                            }))
                        }
                        Some(f) => tiny_http::Response::from_string(format!("  {}\n", f.3)),
                        None => json(serde_json::json!({})).with_status_code(404),
                    }
                } else if path.starts_with("/upload/files")
                    && q.get("uploadType").map(String::as_str) == Some("multipart")
                {
                    let b = ctype.split("boundary=").nth(1).unwrap().to_string();
                    let parts: Vec<&str> = body
                        .split(&format!("--{b}"))
                        .filter(|p| p.contains("\r\n\r\n"))
                        .collect();
                    let meta: serde_json::Value =
                        serde_json::from_str(parts[0].split("\r\n\r\n").nth(1).unwrap().trim_end())
                            .unwrap();
                    let mut content = parts[1]
                        .split_once("\r\n\r\n")
                        .unwrap()
                        .1
                        .strip_suffix("\r\n")
                        .unwrap()
                        .to_string();
                    if st.corrupt_uploads {
                        content.truncate(content.len() / 2);
                    }
                    st.uploads
                        .push(meta["name"].as_str().unwrap_or_default().into());
                    if method == "PATCH" {
                        let id = path.trim_start_matches("/upload/files/");
                        match st.files.iter_mut().find(|f| f.0 == id) {
                            Some(f) => {
                                f.3 = content;
                                json(serde_json::json!({"id":id}))
                            }
                            None => json(serde_json::json!({})).with_status_code(404),
                        }
                    } else {
                        st.next += 1;
                        let id = format!("id{}", st.next);
                        st.files.push((
                            id.clone(),
                            meta["name"].as_str().unwrap().into(),
                            Some(meta["parents"][0].as_str().unwrap().into()),
                            content,
                            false,
                        ));
                        json(serde_json::json!({"id":id}))
                    }
                } else {
                    json(serde_json::json!({})).with_status_code(404)
                };
                drop(st);
                let _ = req.respond(resp.with_header(
                    tiny_http::Header::from_bytes(&b"Connection"[..], &b"close"[..]).unwrap(),
                ));
            });
        }
    });
    base
}

fn backend(base: &str, secrets: Arc<dyn SecretStore>, folder: &str) -> GoogleDriveBackend {
    GoogleDriveBackend::with_endpoints(
        "cid",
        "csecret",
        folder,
        secrets,
        Endpoints {
            auth: format!("{base}/auth"),
            token: format!("{base}/token"),
            api: format!("{base}/drive"),
            upload: format!("{base}/upload"),
        },
    )
}

#[test]
fn oauth_pkce_sign_in_persists_credentials_and_syncs_roundtrip() {
    let state = Arc::new(Mutex::new(State::default()));
    let base = start(state.clone());
    let secrets: Arc<dyn SecretStore> = Arc::new(MemorySecrets::default());
    let mut b = backend(&base, secrets.clone(), "Paranoid'Folder\\x");
    assert!(!b.is_authenticated());
    assert!(b.fetch_remote_manifest().is_err()); // not signed in

    // Browser simulation: parse the auth URL, then hit the loopback redirect.
    let st2 = state.clone();
    let open = move |auth_url: &str| {
        let u = url::Url::parse(auth_url).unwrap();
        let q: HashMap<String, String> = u
            .query_pairs()
            .map(|(k, v)| (k.into_owned(), v.into_owned()))
            .collect();
        assert_eq!(q["code_challenge_method"], "S256");
        assert_eq!(q["prompt"], "consent");
        assert_eq!(q["access_type"], "offline");
        assert_eq!(q["scope"], DRIVE_SCOPE);
        st2.lock().unwrap().last_challenge = q["code_challenge"].clone();
        let redirect = format!("{}?code=the-code&state={}", q["redirect_uri"], q["state"]);
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(100));
            let _ = reqwest::blocking::get(redirect);
        });
    };
    b.sign_in(&open, Duration::from_secs(10), &AtomicBool::new(false))
        .unwrap();
    assert!(b.is_authenticated());
    assert!(
        state.lock().unwrap().verifier_ok,
        "PKCE verifier must match challenge"
    );
    assert!(secrets
        .get(SECRET_GOOGLE_CREDENTIALS)
        .unwrap()
        .unwrap()
        .contains("RT"));

    // A fresh backend restores the saved credentials (no new sign-in).
    let mut b = backend(&base, secrets.clone(), "Paranoid'Folder\\x");
    assert!(b.is_authenticated());
    assert!(b.test_connection().unwrap());

    // Full sync through the real engine.
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "dev", 1000).unwrap();
    v.add_entry(VaultEntry::new("Cloud ☕"));
    v.add_otp(OtpEntry::new("o", "JBSWY3DPEHPK3PXP"));
    v.create_workspace("W").unwrap();
    let k = derive_sync_key(&hash_sync_password("sync")).unwrap();
    assert_eq!(
        check_for_updates(&mut b, &v.manifest).unwrap(),
        SyncCheckResult::FirstSync
    );
    perform_sync(&mut b, &mut v, &k).unwrap();
    assert_eq!(
        check_for_updates(&mut b, &v.manifest).unwrap(),
        SyncCheckResult::UpToDate
    );

    let names: Vec<String> = state
        .lock()
        .unwrap()
        .files
        .iter()
        .filter(|f| !f.4)
        .map(|f| f.1.clone())
        .collect();
    for n in [
        "vault.enc",
        "templates.json",
        "tombstones.json",
        "otp.enc",
        "workspaces.enc",
        "sync_manifest.json",
    ] {
        assert!(names.contains(&n.to_string()), "missing {n} in {names:?}");
    }
    // queries escape quote and backslash in the folder name
    assert!(state
        .lock()
        .unwrap()
        .queries
        .iter()
        .all(|q| !q.contains("Paranoid'Folder") || q.contains("Paranoid\\'Folder\\\\x")));

    // Second device pulls it
    let tmp2 = tempfile::tempdir().unwrap();
    let mut v2 = Vault::create_with_iterations(tmp2.path(), "other", "dev2", 1000).unwrap();
    perform_sync(&mut b, &mut v2, &k).unwrap();
    assert_eq!(v2.entries[0].title, "Cloud ☕");
    assert_eq!(v2.otp.len(), 1);

    // Uploading again updates in place (PATCH) instead of duplicating files
    v2.add_entry(VaultEntry::new("second"));
    perform_sync(&mut b, &mut v2, &k).unwrap();
    let n = state
        .lock()
        .unwrap()
        .files
        .iter()
        .filter(|f| f.1 == "vault.enc")
        .count();
    assert_eq!(n, 1);

    // sign-out removes stored credentials
    b.disconnect().unwrap();
    assert!(secrets.get(SECRET_GOOGLE_CREDENTIALS).unwrap().is_none());
}

/// Signed-in backend with stored credentials (no browser flow).
fn signed_in(base: &str, state: &Arc<Mutex<State>>) -> GoogleDriveBackend {
    state.lock().unwrap().valid_token = "AT".into();
    let secrets: Arc<dyn SecretStore> = Arc::new(MemorySecrets::default());
    let c = Credentials {
        access_token: "AT".into(),
        refresh_token: Some("RT".into()),
        expiry_ms: now_ms() + 3_600_000,
        scopes: vec![DRIVE_SCOPE.into()],
    };
    secrets
        .set(
            SECRET_GOOGLE_CREDENTIALS,
            &serde_json::to_string(&c).unwrap(),
        )
        .unwrap();
    backend(base, secrets, "F")
}

#[test]
fn checks_list_the_folder_once_and_recover_from_stale_ids() {
    let state = Arc::new(Mutex::new(State::default()));
    let base = start(state.clone());
    let mut b = signed_in(&base, &state);
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "dev", 1000).unwrap();
    v.add_entry(VaultEntry::new("x"));
    let k = derive_sync_key(&hash_sync_password("sync")).unwrap();
    perform_sync(&mut b, &mut v, &k).unwrap();

    // A check lists the folder again (one request): cached ids keep working
    // on files moved to the trash, so they cannot be trusted across cycles.
    let before = state.lock().unwrap().queries.len();
    assert_eq!(
        check_for_updates(&mut b, &v.manifest).unwrap(),
        SyncCheckResult::UpToDate
    );
    assert_eq!(state.lock().unwrap().queries.len(), before + 1);

    // Another device deleted and recreated every file: ids are stale → relist.
    {
        let mut st = state.lock().unwrap();
        for f in st.files.iter_mut().filter(|f| !f.4) {
            f.0 = format!("new-{}", f.0);
        }
    }
    let remote = b.fetch_remote_data().unwrap().unwrap();
    assert_eq!(remote.manifest, v.manifest);
    v.add_entry(VaultEntry::new("y"));
    v.save().unwrap();
    b.upload_data(&build_payload(&v, &k).unwrap()).unwrap();
    let st = state.lock().unwrap();
    assert_eq!(st.files.iter().filter(|f| f.1 == "vault.enc").count(), 1);
    assert!(st
        .files
        .iter()
        .filter(|f| !f.4)
        .all(|f| f.0.starts_with("new-")));
}

/// The vault is uploaded (and acknowledged) before the templates, so a
/// partial upload can only leave a new vault next to old templates, which
/// decodes fine (each payload is migrated by its own `format`).
#[test]
fn vault_is_uploaded_before_templates_and_manifest_last() {
    let state = Arc::new(Mutex::new(State::default()));
    let base = start(state.clone());
    let mut b = signed_in(&base, &state);
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "dev", 1000).unwrap();
    v.add_entry(VaultEntry::new("x"));
    let k = derive_sync_key(&hash_sync_password("sync")).unwrap();
    for _ in 0..2 {
        // first round creates the files, second round updates them in place
        state.lock().unwrap().uploads.clear();
        b.upload_data(&build_payload(&v, &k).unwrap()).unwrap();
        let ups = state.lock().unwrap().uploads.clone();
        let pos = |n: &str| ups.iter().position(|u| u == n).unwrap();
        assert!(pos("vault.enc") < pos("templates.json"), "{ups:?}");
        assert_eq!(ups.last().unwrap(), "sync_manifest.json", "{ups:?}");
    }
}

#[test]
fn expired_token_is_refreshed_and_401_retried() {
    let state = Arc::new(Mutex::new(State {
        valid_token: "NEW".into(),
        ..Default::default()
    }));
    let base = start(state.clone());
    let secrets: Arc<dyn SecretStore> = Arc::new(MemorySecrets::default());
    // stored token is invalid on the server but not expired locally → server answers 401 → refresh
    let c = Credentials {
        access_token: "STALE".into(),
        refresh_token: Some("RT".into()),
        expiry_ms: now_ms() + 3_600_000,
        scopes: vec![DRIVE_SCOPE.into()],
    };
    secrets
        .set(
            SECRET_GOOGLE_CREDENTIALS,
            &serde_json::to_string(&c).unwrap(),
        )
        .unwrap();
    let mut b = backend(&base, secrets.clone(), "F");
    assert!(b.test_connection().unwrap());
    assert_eq!(state.lock().unwrap().refreshes, 1);
    assert!(secrets
        .get(SECRET_GOOGLE_CREDENTIALS)
        .unwrap()
        .unwrap()
        .contains("refreshed"));
    assert!(secrets
        .get(SECRET_GOOGLE_CREDENTIALS)
        .unwrap()
        .unwrap()
        .contains("\"RT\"")); // refresh token kept
}

#[test]
fn sign_in_can_be_cancelled_and_times_out() {
    let mut b = backend(
        "http://127.0.0.1:9",
        Arc::new(MemorySecrets::default()),
        "F",
    );
    let r = b.sign_in(&|_| {}, Duration::from_millis(400), &AtomicBool::new(false));
    assert!(r.unwrap_err().to_string().contains("timed out"));
    let r = b.sign_in(&|_| {}, Duration::from_secs(5), &AtomicBool::new(true));
    assert!(r.unwrap_err().to_string().contains("cancelled"));
    let mut nocfg = GoogleDriveBackend::new("", "", "F", Arc::new(MemorySecrets::default()));
    assert!(nocfg
        .sign_in(&|_| {}, Duration::from_secs(1), &AtomicBool::new(false))
        .is_err());
}

#[test]
fn query_escaping() {
    assert_eq!(escape_query_value(r"a'b\c"), r"a\'b\\c");
}

#[test]
fn diagnose_reports_every_step_when_healthy() {
    let state = Arc::new(Mutex::new(State::default()));
    let base = start(state.clone());
    let mut b = signed_in(&base, &state);
    let rep = b.diagnose();
    let text = rep.to_text();
    assert!(rep.is_ok(), "{text}");
    for name in [
        "Network",
        "Sign-in",
        "Access token",
        "App folder",
        "Remote files",
    ] {
        assert!(text.contains(name), "missing {name}: {text}");
    }
}

#[test]
fn diagnose_explains_missing_sign_in_and_unreachable_network() {
    let secrets: Arc<dyn SecretStore> = Arc::new(MemorySecrets::default());
    let mut b = backend("http://127.0.0.1:1", secrets, "F");
    let rep = b.diagnose();
    let text = rep.to_text();
    assert!(!rep.is_ok());
    assert!(text.contains("[FAIL] Network"), "{text}");
    assert!(text.contains("[FAIL] Sign-in"), "{text}");
    assert!(text.contains("[SKIP] App folder"), "{text}");
}

/// Signed-in backend, a vault with one entry and its sync key.
fn synced_setup(
    base: &str,
    state: &Arc<Mutex<State>>,
) -> (tempfile::TempDir, GoogleDriveBackend, Vault, KeyMaterial) {
    let b = signed_in(base, state);
    let tmp = tempfile::tempdir().unwrap();
    let mut v = Vault::create_with_iterations(tmp.path(), "pw", "dev", 1000).unwrap();
    v.add_entry(VaultEntry::new("x"));
    let k = derive_sync_key(&hash_sync_password("sync")).unwrap();
    (tmp, b, v, k)
}

#[test]
fn an_upload_drive_did_not_store_correctly_is_an_error() {
    let state = Arc::new(Mutex::new(State::default()));
    let base = start(state.clone());
    let (_tmp, mut b, v, k) = synced_setup(&base, &state);
    state.lock().unwrap().corrupt_uploads = true;
    let e = b.upload_data(&build_payload(&v, &k).unwrap()).unwrap_err();
    assert!(e.to_string().contains("verif"), "{e}");
}

#[test]
fn a_trashed_folder_is_noticed_and_the_data_uploaded_again() {
    let state = Arc::new(Mutex::new(State::default()));
    let base = start(state.clone());
    let (_tmp, mut b, mut v, k) = synced_setup(&base, &state);
    perform_sync(&mut b, &mut v, &k).unwrap();

    let old = {
        let mut st = state.lock().unwrap();
        let id = st.files.iter().find(|f| f.4).unwrap().0.clone();
        st.trashed.push(id.clone());
        id
    };
    // The files are still readable by id, but no other device can see them.
    assert_eq!(b.fetch_remote_manifest().unwrap(), None);
    perform_sync(&mut b, &mut v, &k).unwrap();
    let st = state.lock().unwrap();
    assert!(st
        .files
        .iter()
        .any(|f| f.1 == "vault.enc" && f.2.as_deref() != Some(old.as_str())));
}

#[test]
fn an_upload_into_a_folder_trashed_meanwhile_is_an_error() {
    let state = Arc::new(Mutex::new(State::default()));
    let base = start(state.clone());
    let (_tmp, mut b, mut v, k) = synced_setup(&base, &state);
    perform_sync(&mut b, &mut v, &k).unwrap();
    {
        let mut st = state.lock().unwrap();
        let id = st.files.iter().find(|f| f.4).unwrap().0.clone();
        st.trashed.push(id);
    }
    assert!(b.upload_data(&build_payload(&v, &k).unwrap()).is_err());
}
