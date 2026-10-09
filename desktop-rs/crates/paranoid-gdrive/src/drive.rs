use crate::auth::*;
use paranoid_core::model::{now_ms, SyncManifest};
use paranoid_core::settings::{SecretStore, SECRET_GOOGLE_CREDENTIALS};
use paranoid_core::sync::{SyncBackend, SyncPayload};
use paranoid_core::{Error, Result};
use serde::Deserialize;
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
}

pub struct GoogleDriveBackend {
    http: reqwest::blocking::Client,
    ep: Endpoints,
    client_id: String,
    client_secret: String,
    folder_name: String,
    folder_id: Option<String>,
    creds: Option<Credentials>,
    secrets: Arc<dyn SecretStore>,
}

fn net(e: reqwest::Error) -> Error {
    Error::Network(e.to_string())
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
                .timeout(Duration::from_secs(60))
                .build()
                .expect("http client"),
            ep,
            client_id: client_id.to_string(),
            client_secret: client_secret.to_string(),
            folder_name: name.to_string(),
            folder_id: None,
            creds: None,
            secrets,
        };
        b.restore_credentials();
        b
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
    fn send(
        &mut self,
        build: &dyn Fn(&reqwest::blocking::Client, &str) -> reqwest::blocking::RequestBuilder,
    ) -> Result<reqwest::blocking::Response> {
        let t = self.token()?;
        let mut r = build(&self.http, &t).send().map_err(net)?;
        if r.status().as_u16() == 401 {
            let t = self.force_refresh()?;
            r = build(&self.http, &t).send().map_err(net)?;
        }
        if !r.status().is_success() {
            let s = r.status();
            let body = r.text().unwrap_or_default();
            return Err(Error::Sync(format!("Google Drive returned {s}: {body}")));
        }
        Ok(r)
    }

    fn list(&mut self, q: &str) -> Result<Vec<DriveFile>> {
        let api = self.ep.api.clone();
        let q = q.to_string();
        let r = self.send(&|h, t| {
            h.get(format!("{api}/files")).bearer_auth(t).query(&[
                ("q", q.as_str()),
                ("spaces", "drive"),
                ("fields", "files(id,name)"),
            ])
        })?;
        Ok(r.json::<FileList>().map_err(net)?.files)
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
        let api = self.ep.api.clone();
        let meta = serde_json::json!({"name": self.folder_name, "mimeType": FOLDER_MIME});
        let r = self.send(&|h, t| h.post(format!("{api}/files")).bearer_auth(t).json(&meta))?;
        let f: DriveFile = r.json().map_err(net)?;
        self.folder_id = Some(f.id.clone());
        Ok(f.id)
    }

    fn find_file(&mut self, name: &str) -> Result<Option<String>> {
        let folder = self.ensure_folder()?;
        let q = format!(
            "name = '{}' and '{}' in parents and trashed = false",
            escape_query_value(name),
            escape_query_value(&folder)
        );
        Ok(self.list(&q)?.into_iter().next().map(|f| f.id))
    }

    fn download(&mut self, id: &str) -> Result<String> {
        let api = self.ep.api.clone();
        let id = id.to_string();
        let r = self.send(&|h, t| {
            h.get(format!("{api}/files/{id}"))
                .bearer_auth(t)
                .query(&[("alt", "media")])
        })?;
        Ok(r.text().map_err(net)?.trim().to_string())
    }

    fn upload_file(&mut self, name: &str, content: &str) -> Result<()> {
        let existing = self.find_file(name)?;
        let folder = self.ensure_folder()?;
        let boundary = format!("paranoid{}", now_ms());
        let meta = match &existing {
            Some(_) => serde_json::json!({ "name": name }),
            None => serde_json::json!({ "name": name, "parents": [folder] }),
        };
        let body = multipart_related(&boundary, &meta.to_string(), content);
        let ctype = format!("multipart/related; boundary={boundary}");
        let upload = self.ep.upload.clone();
        self.send(&|h, t| {
            let req = match &existing {
                Some(id) => h.patch(format!("{upload}/files/{id}")),
                None => h.post(format!("{upload}/files")),
            };
            req.bearer_auth(t)
                .query(&[("uploadType", "multipart")])
                .header("Content-Type", &ctype)
                .body(body.clone())
        })?;
        Ok(())
    }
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
        match self.find_file(MANIFEST_FILE)? {
            None => Ok(None),
            Some(id) => Ok(Some(serde_json::from_str(&self.download(&id)?)?)),
        }
    }

    fn fetch_remote_data(&mut self) -> Result<Option<SyncPayload>> {
        let Some(manifest_id) = self.find_file(MANIFEST_FILE)? else {
            return Ok(None);
        };
        let (Some(vault_id), Some(templates_id)) =
            (self.find_file(VAULT_FILE)?, self.find_file(TEMPLATES_FILE)?)
        else {
            return Ok(None); // incomplete remote data → treated as first sync
        };
        let manifest: SyncManifest = serde_json::from_str(&self.download(&manifest_id)?)?;
        let encrypted_vault = self.download(&vault_id)?;
        let templates_json = self.download(&templates_id)?;
        let tombstones_json = match self.find_file(TOMBSTONES_FILE)? {
            Some(id) => self.download(&id)?,
            None => r#"{"tombstones":[]}"#.to_string(),
        };
        let mut opt = |name: &str| -> Result<Option<String>> {
            match self.find_file(name)? {
                Some(id) => Ok(Some(self.download(&id)?).filter(|s| !s.is_empty())),
                None => Ok(None),
            }
        };
        Ok(Some(SyncPayload {
            encrypted_vault,
            templates_json,
            tombstones_json,
            manifest,
            encrypted_otp: opt(OTP_FILE)?,
            encrypted_workspaces: opt(WORKSPACES_FILE)?,
        }))
    }

    fn upload_data(&mut self, p: &SyncPayload) -> Result<()> {
        self.upload_file(VAULT_FILE, &p.encrypted_vault)?;
        self.upload_file(TEMPLATES_FILE, &p.templates_json)?;
        self.upload_file(TOMBSTONES_FILE, &p.tombstones_json)?;
        if let Some(o) = &p.encrypted_otp {
            self.upload_file(OTP_FILE, o)?;
        }
        if let Some(w) = &p.encrypted_workspaces {
            self.upload_file(WORKSPACES_FILE, w)?;
        }
        // Manifest last, so a reader never sees a new manifest with old data.
        self.upload_file(MANIFEST_FILE, &serde_json::to_string(&p.manifest)?)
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
        self.persist_credentials()
    }
}
