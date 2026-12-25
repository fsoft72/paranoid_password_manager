use crate::auth::*;
use crate::report::{hint_for, DiagnosticReport, StepStatus};
use paranoid_core::model::{now_ms, SyncManifest};
use paranoid_core::settings::{SecretStore, SECRET_GOOGLE_CREDENTIALS};
use paranoid_core::sync::{SyncBackend, SyncPayload};
use paranoid_core::{Error, Result};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::time::Duration;

const MANIFEST_FILE: &str = "sync_manifest.json";
const VAULT_FILE: &str = "vault.enc";
const TEMPLATES_FILE: &str = "templates.json";
const TOMBSTONES_FILE: &str = "tombstones.json";
const OTP_FILE: &str = "otp.enc";
const WORKSPACES_FILE: &str = "workspaces.enc";
const FOLDER_MIME: &str = "application/vnd.google-apps.folder";
const CONNECT_TIMEOUT: Duration = Duration::from_secs(15);
const REQUEST_TIMEOUT: Duration = Duration::from_secs(60);
/// File contents: the size is not known in advance.
const DOWNLOAD_TIMEOUT: Duration = Duration::from_secs(300);
/// Slowest upload speed still accepted (256 kbit/s).
const MIN_UPLOAD_BYTES_PER_SEC: u64 = 32_000;
/// Every file a sync can read, manifest first.
const ALL_FILES: [&str; 6] = [
    MANIFEST_FILE,
    VAULT_FILE,
    TEMPLATES_FILE,
    TOMBSTONES_FILE,
    OTP_FILE,
    WORKSPACES_FILE,
];

/// Escapes a value for a Drive query string literal (`\` and `'`).
pub fn escape_query_value(v: &str) -> String {
    v.replace('\\', "\\\\").replace('\'', "\\'")
}

#[derive(Deserialize)]
struct FileList {
    #[serde(default)]
    files: Vec<DriveFile>,
}
#[derive(Deserialize)]
struct DriveFile {
    id: String,
    #[serde(default)]
    name: String,
}

/// What Drive says it stored, used to verify an upload.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct StoredFile {
    #[serde(default)]
    trashed: bool,
    /// Missing when Drive has not computed it.
    #[serde(default)]
    sha256_checksum: Option<String>,
}

/// Builds one request given the HTTP client and a bearer token.
type Build<'a> = Box<
    dyn Fn(&reqwest::blocking::Client, &str) -> reqwest::blocking::RequestBuilder
        + Send
        + Sync
        + 'a,
>;

/// A fully read HTTP response.
struct Reply {
    status: u16,
    body: String,
}

impl Reply {
    fn is_success(&self) -> bool {
        (200..300).contains(&self.status)
    }

    fn is_not_found(&self) -> bool {
        self.status == 404
    }

    /// The body, or a descriptive error for a non-2xx status.
    fn into_body(self) -> Result<String> {
        if !self.is_success() {
            return Err(Error::Sync(format!(
                "Google Drive returned {}: {}",
                self.status, self.body
            )));
        }
        Ok(self.body)
    }
}

pub struct GoogleDriveBackend {
    http: reqwest::blocking::Client,
    ep: Endpoints,
    client_id: String,
    client_secret: String,
    folder_name: String,
    folder_id: Option<String>,
    /// File name → id inside the app folder. Ids are stable (uploads update in
    /// place), so a cached id is reused until a 404 shows it is stale; a missing
    /// name is never trusted and triggers a fresh listing.
    file_ids: Option<HashMap<String, String>>,
    creds: Option<Credentials>,
    secrets: Arc<dyn SecretStore>,
}

fn net(e: reqwest::Error) -> Error {
    Error::Network(describe_net(&e))
}

/// Time allowed to upload `bytes`: a large vault on a slow line must not hit
/// the fixed request timeout and fail forever.
fn upload_timeout(bytes: usize) -> Duration {
    REQUEST_TIMEOUT + Duration::from_secs(bytes as u64 / MIN_UPLOAD_BYTES_PER_SEC)
}

/// Lowercase hex SHA-256, the format of Drive's `sha256Checksum`.
fn sha256_hex(data: &str) -> String {
    Sha256::digest(data.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

/// Full error text with the cause chain and a classification (timeout, connect...).
pub(crate) fn describe_net(e: &reqwest::Error) -> String {
    let mut out = e.to_string();
    let mut src = std::error::Error::source(e);
    while let Some(s) = src {
        out.push_str(&format!(": {s}"));
        src = s.source();
    }
    if e.is_timeout() {
        out.push_str(" (timed out)");
    } else if e.is_connect() {
        out.push_str(" (connection failed)");
    }
    out
}

impl GoogleDriveBackend {
    pub fn new(
        client_id: &str,
        client_secret: &str,
        folder_name: &str,
        secrets: Arc<dyn SecretStore>,
    ) -> Self {
        Self::with_endpoints(
            client_id,
            client_secret,
            folder_name,
            secrets,
            Endpoints::default(),
        )
    }

    pub fn with_endpoints(
        client_id: &str,
        client_secret: &str,
        folder_name: &str,
        secrets: Arc<dyn SecretStore>,
        ep: Endpoints,
    ) -> Self {
        let name = if folder_name.trim().is_empty() {
            "ParanoidPasswordManager"
        } else {
            folder_name.trim()
        };
        let mut b = Self {
            http: reqwest::blocking::Client::builder()
                .connect_timeout(CONNECT_TIMEOUT)
                // No idle connections: syncs are a minute apart, and one left
                // over from before a suspend would hang until the timeout.
                .pool_max_idle_per_host(0)
                .timeout(REQUEST_TIMEOUT)
                .build()
                .expect("http client"),
            ep,
            client_id: client_id.to_string(),
            client_secret: client_secret.to_string(),
            folder_name: name.to_string(),
            folder_id: None,
            file_ids: None,
            creds: None,
            secrets,
        };
        b.restore_credentials();
        b
    }

    /// Runs every connection check in order and reports each result; never
    /// returns early, so one report shows everything that is wrong.
    pub fn diagnose(&mut self) -> DiagnosticReport {
        let mut r = DiagnosticReport::default();
        self.diag_config(&mut r);
        let reachable = self.diag_network(&mut r);
        let signed_in = self.diag_credentials(&mut r);
        let token_ok = if reachable && signed_in {
            self.diag_token(&mut r)
        } else {
            r.push(
                "Access token",
                StepStatus::Skipped,
                "needs network and sign-in",
                None,
            );
            false
        };
        if !token_ok {
            for n in [
                "Drive account",
                "App folder",
                "Remote files",
                "Remote manifest",
            ] {
                r.push(n, StepStatus::Skipped, "needs a valid access token", None);
            }
            return r;
        }
        self.diag_account(&mut r);
        if self.diag_folder(&mut r) {
            self.diag_files(&mut r);
        } else {
            r.push(
                "Remote files",
                StepStatus::Skipped,
                "needs the app folder",
                None,
            );
            r.push(
                "Remote manifest",
                StepStatus::Skipped,
                "needs the app folder",
                None,
            );
        }
        r
    }

    fn diag_config(&self, r: &mut DiagnosticReport) {
        if !self.has_client_config() {
            r.push(
                "OAuth client",
                StepStatus::Fail,
                "client ID or secret is empty",
                Some(
                    "This build has no embedded client. Rebuild with GOOGLE_CLIENT_ID / GOOGLE_CLIENT_SECRET in the project .env, or enter a custom client in Settings."
                        .into(),
                ),
            );
            return;
        }
        let id = &self.client_id;
        let shown: String = id.chars().take(12).collect();
        r.push(
            "OAuth client",
            StepStatus::Ok,
            format!(
                "client ID {shown}... (secret set), folder \"{}\"",
                self.folder_name
            ),
            None,
        );
    }

    /// Probes the API host without credentials: any HTTP answer means reachable.
    fn diag_network(&self, r: &mut DiagnosticReport) -> bool {
        let url = format!("{}/about", self.ep.api);
        let t = std::time::Instant::now();
        match self.http.get(&url).send() {
            Ok(resp) => {
                r.push(
                    "Network",
                    StepStatus::Ok,
                    format!(
                        "{url} answered HTTP {} in {} ms",
                        resp.status().as_u16(),
                        t.elapsed().as_millis()
                    ),
                    None,
                );
                true
            }
            Err(e) => {
                let d = describe_net(&e);
                r.push(
                    "Network",
                    StepStatus::Fail,
                    format!("{url}: {d}"),
                    hint_for(&d),
                );
                false
            }
        }
    }

    fn diag_credentials(&self, r: &mut DiagnosticReport) -> bool {
        let Some(c) = &self.creds else {
            r.push(
                "Sign-in",
                StepStatus::Fail,
                "no stored Google credentials",
                Some("Sign in with Google.".into()),
            );
            return false;
        };
        let left = (c.expiry_ms - now_ms()) / 1000;
        let expiry = if left > 0 {
            format!("access token valid for {left} s")
        } else {
            "access token expired".to_string()
        };
        let (status, refresh, hint) = match c.refresh_token {
            Some(_) => (StepStatus::Ok, "refresh token present", None),
            None => (
                StepStatus::Warn,
                "NO refresh token",
                Some("The session cannot be renewed. Sign out and sign in again.".to_string()),
            ),
        };
        r.push(
            "Sign-in",
            status,
            format!("{refresh}, {expiry}, scopes: {}", c.scopes.join(" ")),
            hint,
        );
        true
    }

    /// Forces a token refresh: the only way to prove the refresh token still works.
    fn diag_token(&mut self, r: &mut DiagnosticReport) -> bool {
        match self.force_refresh() {
            Ok(_) => {
                r.push(
                    "Access token",
                    StepStatus::Ok,
                    "refreshed successfully",
                    None,
                );
                true
            }
            Err(e) => {
                let d = e.to_string();
                r.push("Access token", StepStatus::Fail, d.clone(), hint_for(&d));
                false
            }
        }
    }

    fn diag_account(&mut self, r: &mut DiagnosticReport) {
        let url = format!("{}/about", self.ep.api);
        let res = self.send(Box::new(move |h, t| {
            h.get(&url)
                .bearer_auth(t)
                .query(&[("fields", "user(emailAddress),storageQuota(limit,usage)")])
        }));
        match res {
            Ok(body) => {
                let v: serde_json::Value = serde_json::from_str(&body).unwrap_or_default();
                let mail = v["user"]["emailAddress"].as_str().unwrap_or("unknown");
                let num = |k: &str| {
                    v["storageQuota"][k]
                        .as_str()
                        .and_then(|s| s.parse::<f64>().ok())
                };
                let gb = |b: f64| format!("{:.2} GB", b / 1e9);
                let quota = match (num("usage"), num("limit")) {
                    (Some(u), Some(l)) => format!(", storage {} of {}", gb(u), gb(l)),
                    (Some(u), None) => format!(", storage {} used (unlimited)", gb(u)),
                    _ => String::new(),
                };
                r.push(
                    "Drive account",
                    StepStatus::Ok,
                    format!("{mail}{quota}"),
                    None,
                );
            }
            Err(e) => {
                let d = e.to_string();
                r.push("Drive account", StepStatus::Warn, d.clone(), hint_for(&d));
            }
        }
    }

    fn diag_folder(&mut self, r: &mut DiagnosticReport) -> bool {
        self.folder_id = None;
        match self.ensure_folder() {
            Ok(id) => {
                r.push(
                    "App folder",
                    StepStatus::Ok,
                    format!("\"{}\" found or created (id {id})", self.folder_name),
                    None,
                );
                true
            }
            Err(e) => {
                let d = e.to_string();
                r.push("App folder", StepStatus::Fail, d.clone(), hint_for(&d));
                false
            }
        }
    }

    fn diag_files(&mut self, r: &mut DiagnosticReport) {
        self.file_ids = None;
        if let Err(e) = self.refresh_file_ids() {
            let d = e.to_string();
            r.push("Remote files", StepStatus::Fail, d.clone(), hint_for(&d));
            r.push(
                "Remote manifest",
                StepStatus::Skipped,
                "needs the file list",
                None,
            );
            return;
        }
        let ids = self.file_ids.clone().unwrap_or_default();
        let missing: Vec<&str> = ALL_FILES
            .iter()
            .copied()
            .filter(|n| !ids.contains_key(*n))
            .collect();
        if ids.is_empty() {
            r.push(
                "Remote files",
                StepStatus::Ok,
                "folder is empty (first sync will upload everything)",
                None,
            );
        } else if missing.is_empty() {
            r.push(
                "Remote files",
                StepStatus::Ok,
                format!("all {} sync files present", ALL_FILES.len()),
                None,
            );
        } else {
            r.push(
                "Remote files",
                StepStatus::Ok,
                format!(
                    "{} of {} present, missing: {}",
                    ALL_FILES.len() - missing.len(),
                    ALL_FILES.len(),
                    missing.join(", ")
                ),
                None,
            );
        }
        match self.fetch_remote_manifest() {
            Ok(Some(_)) => r.push(
                "Remote manifest",
                StepStatus::Ok,
                "downloaded and parsed",
                None,
            ),
            Ok(None) => r.push(
                "Remote manifest",
                StepStatus::Ok,
                "none yet (nothing uploaded)",
                None,
            ),
            Err(e) => {
                let d = e.to_string();
                r.push("Remote manifest", StepStatus::Fail, d.clone(), hint_for(&d));
            }
        }
    }

    fn restore_credentials(&mut self) {
        if let Ok(Some(j)) = self.secrets.get(SECRET_GOOGLE_CREDENTIALS) {
            self.creds = serde_json::from_str(&j).ok();
        }
    }

    fn persist_credentials(&self) -> Result<()> {
        match &self.creds {
            Some(c) => self
                .secrets
                .set(SECRET_GOOGLE_CREDENTIALS, &serde_json::to_string(c)?),
            None => self.secrets.delete(SECRET_GOOGLE_CREDENTIALS),
        }
    }

    pub fn has_client_config(&self) -> bool {
        !self.client_id.is_empty() && !self.client_secret.is_empty()
    }

    /// Interactive browser sign-in; `open_url` should launch the system browser.
    pub fn sign_in(
        &mut self,
        open_url: &dyn Fn(&str),
        timeout: Duration,
        cancel: &AtomicBool,
    ) -> Result<()> {
        if !self.has_client_config() {
            return Err(Error::Sync(
                "Google client ID / secret not configured".into(),
            ));
        }
        let c = interactive_sign_in(
            &self.http,
            &self.ep,
            &self.client_id,
            &self.client_secret,
            open_url,
            timeout,
            cancel,
            now_ms(),
        )?;
        self.creds = Some(c);
        self.folder_id = None;
        self.file_ids = None;
        self.persist_credentials()
    }

    fn token(&mut self) -> Result<String> {
        let c = self
            .creds
            .clone()
            .ok_or_else(|| Error::Sync("Not authenticated with Google Drive".into()))?;
        if !c.is_expired(now_ms()) {
            return Ok(c.access_token);
        }
        self.force_refresh()
    }

    fn force_refresh(&mut self) -> Result<String> {
        let c = self
            .creds
            .clone()
            .ok_or_else(|| Error::Sync("Not authenticated with Google Drive".into()))?;
        let n = refresh(
            &self.http,
            &self.ep,
            &self.client_id,
            &self.client_secret,
            &c,
            now_ms(),
        )?;
        let t = n.access_token.clone();
        self.creds = Some(n);
        self.persist_credentials()?;
        Ok(t)
    }

    /// Sends a request, refreshing the token and retrying once on 401.
    fn send(&mut self, build: Build) -> Result<String> {
        let reply = self.send_parallel(vec![build])?.remove(0);
        reply.into_body()
    }

    /// Sends the requests concurrently and returns the replies in input order
    /// (status not checked). Requests answered 401 are resent once with a
    /// refreshed token.
    fn send_parallel(&mut self, builds: Vec<Build>) -> Result<Vec<Reply>> {
        let all: Vec<usize> = (0..builds.len()).collect();
        let token = self.token()?;
        let mut replies = run_parallel(&self.http, &token, &builds, &all)?;
        let unauthorized: Vec<usize> = all
            .into_iter()
            .filter(|&i| replies[i].status == 401)
            .collect();
        if unauthorized.is_empty() {
            return Ok(replies);
        }
        let token = self.force_refresh()?;
        let retried = run_parallel(&self.http, &token, &builds, &unauthorized)?;
        for (i, r) in unauthorized.into_iter().zip(retried) {
            replies[i] = r;
        }
        Ok(replies)
    }

    fn list(&mut self, q: &str) -> Result<Vec<DriveFile>> {
        let url = format!("{}/files", self.ep.api);
        let q = q.to_string();
        let body = self.send(Box::new(move |h, t| {
            h.get(&url).bearer_auth(t).query(&[
                ("q", q.as_str()),
                ("spaces", "drive"),
                ("fields", "files(id,name)"),
                ("pageSize", "100"),
            ])
        }))?;
        Ok(serde_json::from_str::<FileList>(&body)?.files)
    }

    fn ensure_folder(&mut self) -> Result<String> {
        if let Some(id) = &self.folder_id {
            return Ok(id.clone());
        }
        let q = format!(
            "name = '{}' and mimeType = '{FOLDER_MIME}' and trashed = false",
            escape_query_value(&self.folder_name)
        );
        if let Some(f) = self.list(&q)?.into_iter().next() {
            self.folder_id = Some(f.id.clone());
            return Ok(f.id);
        }
        let url = format!("{}/files", self.ep.api);
        let meta = serde_json::json!({"name": self.folder_name, "mimeType": FOLDER_MIME});
        let body = self.send(Box::new(move |h, t| {
            h.post(&url).bearer_auth(t).json(&meta)
        }))?;
        let f: DriveFile = serde_json::from_str(&body)?;
        self.folder_id = Some(f.id.clone());
        Ok(f.id)
    }

    /// Lists the whole app folder in one request and caches the file ids.
    fn refresh_file_ids(&mut self) -> Result<()> {
        let folder = self.ensure_folder()?;
        let q = format!(
            "'{}' in parents and trashed = false",
            escape_query_value(&folder)
        );
        let mut ids = HashMap::new();
        for f in self.list(&q)? {
            ids.entry(f.name).or_insert(f.id); // first match wins, as before
        }
        self.file_ids = Some(ids);
        Ok(())
    }

    /// Ids of `names` (in order). Lists the folder again when any name is not
    /// cached: another device may have created it since the last listing.
    fn file_ids_of(&mut self, names: &[&str]) -> Result<Vec<Option<String>>> {
        let complete = self
            .file_ids
            .as_ref()
            .is_some_and(|m| names.iter().all(|n| m.contains_key(*n)));
        if !complete {
            self.refresh_file_ids()?;
        }
        let m = self.file_ids.as_ref().expect("file ids listed");
        Ok(names.iter().map(|n| m.get(*n).cloned()).collect())
    }

    /// Downloads the files concurrently; `None` when an id is stale (404).
    fn download_all(&mut self, ids: &[String]) -> Result<Option<Vec<String>>> {
        let builds: Vec<Build> = ids
            .iter()
            .map(|id| {
                let url = format!("{}/files/{id}", self.ep.api);
                Box::new(move |h: &reqwest::blocking::Client, t: &str| {
                    h.get(&url)
                        .bearer_auth(t)
                        .timeout(DOWNLOAD_TIMEOUT)
                        .query(&[("alt", "media")])
                }) as Build
            })
            .collect();
        let replies = self.send_parallel(builds)?;
        if replies.iter().any(Reply::is_not_found) {
            self.file_ids = None;
            return Ok(None);
        }
        replies
            .into_iter()
            .map(|r| Ok(r.into_body()?.trim().to_string()))
            .collect::<Result<Vec<_>>>()
            .map(Some)
    }

    /// Uploads (creates or updates in place) the files concurrently.
    fn upload_files(&mut self, files: &[(&str, &str)]) -> Result<()> {
        let mut pending: Vec<(&str, &str)> = files.to_vec();
        for _ in 0..2 {
            let names: Vec<&str> = pending.iter().map(|(n, _)| *n).collect();
            let ids = self.file_ids_of(&names)?;
            let folder = self.ensure_folder()?;
            let upload = self.ep.upload.clone();
            let builds: Vec<Build> = pending
                .iter()
                .zip(&ids)
                .enumerate()
                .map(|(i, ((name, content), id))| {
                    let boundary = format!("paranoid{}x{i}", now_ms());
                    let meta = match id {
                        Some(_) => serde_json::json!({ "name": name }),
                        None => serde_json::json!({ "name": name, "parents": [folder] }),
                    };
                    let body = multipart_related(&boundary, &meta.to_string(), content);
                    let ctype = format!("multipart/related; boundary={boundary}");
                    let url = match id {
                        Some(id) => format!("{upload}/files/{id}"),
                        None => format!("{upload}/files"),
                    };
                    let patch = id.is_some();
                    Box::new(move |h: &reqwest::blocking::Client, t: &str| {
                        let req = if patch { h.patch(&url) } else { h.post(&url) };
                        req.bearer_auth(t)
                            .timeout(upload_timeout(body.len()))
                            .query(&[("uploadType", "multipart")])
                            .header("Content-Type", &ctype)
                            .body(body.clone())
                    }) as Build
                })
                .collect();
            let replies = self.send_parallel(builds)?;

            let mut stale = Vec::new();
            for ((file, id), reply) in pending.iter().zip(&ids).zip(replies) {
                if id.is_some() && reply.is_not_found() {
                    stale.push(*file); // deleted elsewhere: list again and recreate
                    continue;
                }
                let body = reply.into_body()?;
                if id.is_none() {
                    let f: DriveFile = serde_json::from_str(&body)?;
                    if let Some(m) = self.file_ids.as_mut() {
                        m.insert(file.0.to_string(), f.id);
                    }
                }
            }
            if stale.is_empty() {
                return Ok(());
            }
            self.file_ids = None;
            pending = stale;
        }
        Err(Error::Sync(
            "Google Drive files keep disappearing during upload".into(),
        ))
    }
}

impl GoogleDriveBackend {
    /// Asks Drive what it stored and compares it with what was sent. Catches
    /// damaged uploads, files moved to the trash and another device writing at
    /// the same time; without this the sync would report a false success.
    fn verify_upload(&mut self, files: &[(&str, &str)]) -> Result<()> {
        let ids = self.file_ids.clone().unwrap_or_default();
        let r = self.check_stored(files, &ids);
        if r.is_err() {
            self.folder_id = None;
            self.file_ids = None;
        }
        r
    }

    fn check_stored(
        &mut self,
        files: &[(&str, &str)],
        ids: &HashMap<String, String>,
    ) -> Result<()> {
        let mut builds: Vec<Build> = Vec::new();
        for (name, _) in files {
            let id = ids
                .get(*name)
                .ok_or_else(|| Error::Sync(format!("upload verification: {name} has no id")))?;
            let url = format!("{}/files/{id}", self.ep.api);
            builds.push(Box::new(move |h, t| {
                h.get(&url)
                    .bearer_auth(t)
                    .query(&[("fields", "id,trashed,sha256Checksum")])
            }));
        }
        let replies = self.send_parallel(builds)?;
        for ((name, content), reply) in files.iter().zip(replies) {
            let stored: StoredFile = serde_json::from_str(&reply.into_body()?)?;
            if stored.trashed {
                return Err(Error::Sync(format!(
                    "upload verification failed: {name} is in the Google Drive trash"
                )));
            }
            if stored
                .sha256_checksum
                .is_some_and(|sum| sum != sha256_hex(content))
            {
                return Err(Error::Sync(format!(
                    "upload verification failed: {name} on Google Drive differs from the uploaded data (another device may be syncing)"
                )));
            }
        }
        Ok(())
    }
}

/// Runs the requests at `idx` on scoped threads and reads every body.
fn run_parallel(
    http: &reqwest::blocking::Client,
    token: &str,
    builds: &[Build],
    idx: &[usize],
) -> Result<Vec<Reply>> {
    std::thread::scope(|s| {
        let handles: Vec<_> = idx
            .iter()
            .map(|&i| {
                let build = &builds[i];
                s.spawn(move || -> Result<Reply> {
                    let r = build(http, token).send().map_err(net)?;
                    let status = r.status().as_u16();
                    Ok(Reply {
                        status,
                        body: r.text().map_err(net)?,
                    })
                })
            })
            .collect();
        handles
            .into_iter()
            .map(|h| h.join().expect("drive request thread panicked"))
            .collect()
    })
}

pub(crate) fn multipart_related(boundary: &str, meta_json: &str, content: &str) -> Vec<u8> {
    format!(
        "--{b}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n{meta}\r\n--{b}\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\n{content}\r\n--{b}--",
        b = boundary,
        meta = meta_json,
        content = content
    )
    .into_bytes()
}

impl SyncBackend for GoogleDriveBackend {
    fn name(&self) -> &str {
        "Google Drive"
    }

    fn is_authenticated(&self) -> bool {
        self.creds.is_some()
    }

    fn fetch_remote_manifest(&mut self) -> Result<Option<SyncManifest>> {
        // List again at every check: a trashed file is still readable by its
        // cached id, while the other devices already use a new one.
        self.file_ids = None;
        for _ in 0..2 {
            let folder_was_cached = self.folder_id.is_some();
            let Some(id) = self.file_ids_of(&[MANIFEST_FILE])?.remove(0) else {
                if !folder_was_cached {
                    return Ok(None);
                }
                // The cached folder may be gone or in the trash: find it again.
                self.folder_id = None;
                self.file_ids = None;
                continue;
            };
            if let Some(mut body) = self.download_all(&[id])? {
                return Ok(Some(serde_json::from_str(&body.remove(0))?));
            }
        }
        Err(Error::Sync(
            "Google Drive manifest id keeps changing".into(),
        ))
    }

    fn fetch_remote_data(&mut self) -> Result<Option<SyncPayload>> {
        for _ in 0..2 {
            let ids = self.file_ids_of(&ALL_FILES)?;
            // [manifest, vault, templates] are required; without them → first sync
            if ids[..3].iter().any(Option::is_none) {
                return Ok(None);
            }
            let present: Vec<String> = ids.iter().flatten().cloned().collect();
            let Some(bodies) = self.download_all(&present)? else {
                continue; // a stale id: the folder was listed again
            };
            let mut bodies = bodies.into_iter();
            let mut files: Vec<Option<String>> = ids
                .iter()
                .map(|id| id.as_ref().and_then(|_| bodies.next()))
                .collect();
            let mut take = |i: usize| files[i].take();
            let manifest: SyncManifest = serde_json::from_str(&take(0).unwrap_or_default())?;
            return Ok(Some(SyncPayload {
                manifest,
                encrypted_vault: take(1).unwrap_or_default(),
                templates_json: take(2).unwrap_or_default(),
                tombstones_json: take(3).unwrap_or_else(|| r#"{"tombstones":[]}"#.to_string()),
                encrypted_otp: take(4).filter(|s| !s.is_empty()),
                encrypted_workspaces: take(5).filter(|s| !s.is_empty()),
            }));
        }
        Err(Error::Sync("Google Drive file ids keep changing".into()))
    }

    fn upload_data(&mut self, p: &SyncPayload) -> Result<()> {
        // The vault first, on its own: an interrupted upload can then only
        // leave a new vault next to old templates, which decodes fine (each
        // payload is migrated by its own format). Old vault + new templates
        // would relabel every migrated field as `Field N`.
        self.upload_files(&[(VAULT_FILE, p.encrypted_vault.as_str())])?;
        let mut files = vec![
            (TEMPLATES_FILE, p.templates_json.as_str()),
            (TOMBSTONES_FILE, p.tombstones_json.as_str()),
        ];
        if let Some(o) = &p.encrypted_otp {
            files.push((OTP_FILE, o));
        }
        if let Some(w) = &p.encrypted_workspaces {
            files.push((WORKSPACES_FILE, w));
        }
        self.upload_files(&files)?;
        // Manifest last, so a reader never sees a new manifest with old data.
        let manifest = serde_json::to_string(&p.manifest)?;
        self.upload_files(&[(MANIFEST_FILE, &manifest)])?;
        files.push((VAULT_FILE, p.encrypted_vault.as_str()));
        files.push((MANIFEST_FILE, &manifest));
        self.verify_upload(&files)
    }

    fn test_connection(&mut self) -> Result<bool> {
        if !self.is_authenticated() {
            return Ok(false);
        }
        self.ensure_folder().map(|_| true)
    }

    fn disconnect(&mut self) -> Result<()> {
        self.creds = None;
        self.folder_id = None;
        self.file_ids = None;
        self.persist_credentials()
    }
}
