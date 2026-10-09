use crate::model::{OtpAlgorithm, OtpEntry};
use percent_encoding::{percent_decode_str, utf8_percent_encode, AsciiSet, NON_ALPHANUMERIC};

// Same unreserved set as Dart's Uri.encodeComponent.
const COMPONENT: &AsciiSet = &NON_ALPHANUMERIC
    .remove(b'-')
    .remove(b'_')
    .remove(b'.')
    .remove(b'!')
    .remove(b'~')
    .remove(b'*')
    .remove(b'\'')
    .remove(b'(')
    .remove(b')');

/// Parses `otpauth://totp/Issuer:account?secret=…&issuer=…&algorithm=…&digits=…&period=…`.
pub fn parse_otpauth_uri(uri: &str) -> Option<OtpEntry> {
    let u = url::Url::parse(uri.trim()).ok()?;
    if u.scheme() != "otpauth" || !u.host_str()?.eq_ignore_ascii_case("totp") {
        return None;
    }
    let q: std::collections::HashMap<String, String> = u
        .query_pairs()
        .map(|(k, v)| (k.into_owned(), v.into_owned()))
        .collect();
    let secret = q.get("secret").filter(|s| !s.is_empty())?;

    let raw = u.path().strip_prefix('/').unwrap_or(u.path());
    let label = percent_decode_str(raw).decode_utf8_lossy().into_owned();
    let (mut service, username) = match label.split_once(':') {
        Some((a, b)) => (a.trim().to_string(), b.trim().to_string()),
        None => (label.clone(), String::new()),
    };
    if let Some(issuer) = q.get("issuer").filter(|s| !s.is_empty()) {
        service = issuer.clone();
    }
    let mut e = OtpEntry::new(&service, &secret.to_uppercase());
    e.username = username;
    e.algorithm = OtpAlgorithm::parse(q.get("algorithm").map(String::as_str));
    e.digits = q.get("digits").and_then(|s| s.parse().ok()).unwrap_or(6);
    e.period = q.get("period").and_then(|s| s.parse().ok()).unwrap_or(30);
    Some(e)
}

pub fn build_otpauth_uri(e: &OtpEntry) -> String {
    let enc = |s: &str| utf8_percent_encode(s, COMPONENT).to_string();
    let label = if e.username.is_empty() {
        enc(&e.service_name)
    } else {
        format!("{}:{}", enc(&e.service_name), enc(&e.username))
    };
    format!(
        "otpauth://totp/{label}?secret={}&issuer={}&algorithm={}&digits={}&period={}",
        enc(&e.secret),
        enc(&e.service_name),
        e.algorithm.as_str(),
        e.digits,
        e.period
    )
}
