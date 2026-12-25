use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use paranoid_core::{Error, Result};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

pub const DRIVE_SCOPE: &str = "https://www.googleapis.com/auth/drive.file";

/// Overridable so tests can point at a local fake server.
#[derive(Debug, Clone)]
pub struct Endpoints {
    pub auth: String,
    pub token: String,
    pub api: String,
    pub upload: String,
}

impl Default for Endpoints {
    fn default() -> Self {
        Self {
            auth: "https://accounts.google.com/o/oauth2/v2/auth".into(),
            token: "https://oauth2.googleapis.com/token".into(),
            api: "https://www.googleapis.com/drive/v3".into(),
            upload: "https://www.googleapis.com/upload/drive/v3".into(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Credentials {
    pub access_token: String,
    pub refresh_token: Option<String>,
    /// Unix ms at which the access token expires.
    pub expiry_ms: i64,
    pub scopes: Vec<String>,
}

impl Credentials {
    pub fn is_expired(&self, now_ms: i64) -> bool {
        self.expiry_ms - 60_000 <= now_ms
    }
}

#[derive(Deserialize)]
struct TokenResponse {
    access_token: String,
    #[serde(default)]
    refresh_token: Option<String>,
    #[serde(default)]
    expires_in: Option<i64>,
    #[serde(default)]
    scope: Option<String>,
}

fn net(e: reqwest::Error) -> Error {
    Error::Network(crate::drive::describe_net(&e))
}

fn parse_token(
    resp: reqwest::blocking::Response,
    prev_refresh: Option<&str>,
    now_ms: i64,
) -> Result<Credentials> {
    let status = resp.status();
    let text = resp.text().map_err(net)?;
    if !status.is_success() {
        return Err(Error::Sync(format!(
            "token endpoint returned {status}: {text}"
        )));
    }
    let t: TokenResponse = serde_json::from_str(&text)?;
    Ok(Credentials {
        access_token: t.access_token,
        refresh_token: t.refresh_token.or_else(|| prev_refresh.map(str::to_string)),
        expiry_ms: now_ms + t.expires_in.unwrap_or(3600) * 1000,
        scopes: t
            .scope
            .map(|s| s.split(' ').map(str::to_string).collect())
            .unwrap_or_else(|| vec![DRIVE_SCOPE.into()]),
    })
}

pub(crate) fn refresh(
    http: &reqwest::blocking::Client,
    ep: &Endpoints,
    client_id: &str,
    client_secret: &str,
    c: &Credentials,
    now_ms: i64,
) -> Result<Credentials> {
    let rt = c
        .refresh_token
        .as_deref()
        .ok_or_else(|| Error::Sync("no refresh token; sign in again".into()))?;
    let resp = http
        .post(&ep.token)
        .form(&[
            ("client_id", client_id),
            ("client_secret", client_secret),
            ("refresh_token", rt),
            ("grant_type", "refresh_token"),
        ])
        .send()
        .map_err(net)?;
    parse_token(resp, Some(rt), now_ms)
}

fn random_url_safe(n: usize) -> String {
    use rand::RngCore;
    let mut b = vec![0u8; n];
    rand::rngs::OsRng.fill_bytes(&mut b);
    URL_SAFE_NO_PAD.encode(b)
}

pub(crate) fn pkce_challenge(verifier: &str) -> String {
    URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()))
}

pub(crate) fn build_auth_url(
    ep: &Endpoints,
    client_id: &str,
    redirect: &str,
    challenge: &str,
    state: &str,
) -> String {
    let mut u = url::Url::parse(&ep.auth).expect("valid auth endpoint");
    u.query_pairs_mut()
        .append_pair("client_id", client_id)
        .append_pair("redirect_uri", redirect)
        .append_pair("response_type", "code")
        .append_pair("scope", DRIVE_SCOPE)
        .append_pair("code_challenge", challenge)
        .append_pair("code_challenge_method", "S256")
        .append_pair("state", state)
        .append_pair("access_type", "offline")
        // Always ask for consent so Google returns a refresh token.
        .append_pair("prompt", "consent");
    u.to_string()
}

#[allow(clippy::too_many_arguments)]
/// Interactive loopback sign-in (RFC 8252). Blocks until the browser redirects
/// back, `timeout` elapses or `cancel` is set.
pub(crate) fn interactive_sign_in(
    http: &reqwest::blocking::Client,
    ep: &Endpoints,
    client_id: &str,
    client_secret: &str,
    open_url: &dyn Fn(&str),
    timeout: Duration,
    cancel: &AtomicBool,
    now_ms: i64,
) -> Result<Credentials> {
    let server = tiny_http::Server::http("127.0.0.1:0")
        .map_err(|e| Error::Sync(format!("cannot start local listener: {e}")))?;
    let port = server
        .server_addr()
        .to_ip()
        .map(|a| a.port())
        .ok_or_else(|| Error::Sync("no local port".into()))?;
    let redirect = format!("http://127.0.0.1:{port}");
    let verifier = random_url_safe(48);
    let state = random_url_safe(16);
    open_url(&build_auth_url(
        ep,
        client_id,
        &redirect,
        &pkce_challenge(&verifier),
        &state,
    ));

    let deadline = Instant::now() + timeout;
    loop {
        if cancel.load(Ordering::Relaxed) {
            return Err(Error::Sync("sign-in cancelled".into()));
        }
        if Instant::now() >= deadline {
            return Err(Error::Sync("sign-in timed out".into()));
        }
        let Some(req) = server
            .recv_timeout(Duration::from_millis(250))
            .map_err(|e| Error::Sync(e.to_string()))?
        else {
            continue;
        };
        let parsed = url::Url::parse(&format!("http://localhost{}", req.url())).ok();
        let q: std::collections::HashMap<String, String> = parsed
            .map(|u| {
                u.query_pairs()
                    .map(|(k, v)| (k.into_owned(), v.into_owned()))
                    .collect()
            })
            .unwrap_or_default();
        if !q.contains_key("code") && !q.contains_key("error") {
            let _ = req.respond(tiny_http::Response::from_string("").with_status_code(404));
            continue; // favicon etc.
        }
        let reply = |msg: &str, req: tiny_http::Request| {
            let _ = req.respond(
                tiny_http::Response::from_string(format!("<html><body style=\"font-family:sans-serif\"><h3>{msg}</h3>You can close this tab.</body></html>"))
                    .with_header(tiny_http::Header::from_bytes(&b"Content-Type"[..], &b"text/html; charset=utf-8"[..]).unwrap()),
            );
        };
        if let Some(err) = q.get("error") {
            reply("Authorization failed", req);
            return Err(Error::Sync(format!("authorization denied: {err}")));
        }
        if q.get("state").map(String::as_str) != Some(state.as_str()) {
            reply("Invalid state", req);
            return Err(Error::Sync("OAuth state mismatch".into()));
        }
        let code = q["code"].clone();
        reply("Signed in to Paranoid Password Manager", req);
        let resp = http
            .post(&ep.token)
            .form(&[
                ("client_id", client_id),
                ("client_secret", client_secret),
                ("code", code.as_str()),
                ("code_verifier", verifier.as_str()),
                ("redirect_uri", redirect.as_str()),
                ("grant_type", "authorization_code"),
            ])
            .send()
            .map_err(net)?;
        return parse_token(resp, None, now_ms);
    }
}
