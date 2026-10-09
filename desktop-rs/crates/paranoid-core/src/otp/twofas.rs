use crate::model::{now_ms, OtpAlgorithm, OtpEntry};
use crate::{Error, Result};
use serde_json::{json, Value};

fn s<'a>(v: &'a Value, k: &str) -> Option<&'a str> {
    v.get(k).and_then(Value::as_str).filter(|x| !x.is_empty())
}

/// Parses a 2FAS backup (`services[]`) into OTP entries.
pub fn parse_2fas_json(text: &str) -> Result<Vec<OtpEntry>> {
    let root: Value = serde_json::from_str(text)?;
    let services = root
        .get("services")
        .and_then(Value::as_array)
        .ok_or_else(|| Error::Format("not a 2FAS export (missing services)".into()))?;
    Ok(services
        .iter()
        .map(|svc| {
            let otp = svc.get("otp").cloned().unwrap_or(json!({}));
            let service = s(&otp, "issuer").or_else(|| s(svc, "name")).unwrap_or("");
            let user = s(&otp, "account")
                .or_else(|| s(&otp, "label"))
                .unwrap_or("");
            let secret = svc
                .get("secret")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_uppercase();
            let mut e = OtpEntry::new(service, &secret);
            e.username = user.to_string();
            e.algorithm = OtpAlgorithm::parse(otp.get("algorithm").and_then(Value::as_str));
            e.digits = otp.get("digits").and_then(Value::as_u64).unwrap_or(6) as u32;
            e.period = otp.get("period").and_then(Value::as_u64).unwrap_or(30) as u32;
            e.order = svc
                .pointer("/order/position")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            e
        })
        .collect())
}

/// Builds a 2FAS-compatible export (schemaVersion 4).
pub fn build_2fas_json(entries: &[OtpEntry]) -> String {
    let services: Vec<Value> = entries
        .iter()
        .enumerate()
        .map(|(i, e)| {
            json!({
                "name": e.service_name,
                "secret": e.secret,
                "updatedAt": e.last_modified,
                "otp": {
                    "issuer": e.service_name, "account": e.username, "label": e.username,
                    "algorithm": e.algorithm.as_str(), "digits": e.digits, "period": e.period,
                    "tokenType": "TOTP",
                },
                "order": { "position": if e.order > 0 { e.order } else { i as i64 } },
            })
        })
        .collect();
    serde_json::to_string_pretty(&json!({
        "schemaVersion": 4, "services": services, "groups": [], "updatedAt": now_ms(),
    }))
    .unwrap()
}
