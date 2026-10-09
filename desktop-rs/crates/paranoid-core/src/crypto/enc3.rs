use super::*;
use crate::{Error, Result};
use aes_gcm::{aead::consts::U12, aead::Aead, aes::Aes256, AesGcm, KeyInit, Nonce};
use base64::{engine::general_purpose::STANDARD as B64, Engine};

// AES-256-GCM with 12-byte nonce and 16-byte tag (ciphertext || tag), as pointycastle does.
type Gcm = AesGcm<Aes256, U12>;

fn seal(key: &[u8], nonce: &[u8], pt: &[u8]) -> Vec<u8> {
    let c = Gcm::new_from_slice(key).expect("32-byte key");
    c.encrypt(Nonce::from_slice(nonce), pt)
        .expect("encryption cannot fail")
}

fn open(key: &[u8], nonce: &[u8], ct: &[u8]) -> Result<Vec<u8>> {
    let c = Gcm::new_from_slice(key).expect("32-byte key");
    c.decrypt(Nonce::from_slice(nonce), ct)
        .map_err(|_| Error::AuthFailed)
}

fn b64d(s: &str) -> Result<Vec<u8>> {
    B64.decode(s.trim())
        .map_err(|e| Error::Format(format!("base64: {e}")))
}

/// Triple AES-256-GCM over a string. Layers 2 and 3 encrypt the *base64 text*
/// of the previous layer (UTF-8), exactly like the Flutter implementation.
/// Output: `gcm:` + base64(n1‖n2‖n3) + `:` + base64(ciphertext).
pub fn enc3(plain: &str, km: &KeyMaterial) -> String {
    let n1 = random_bytes::<12>();
    let n2 = random_bytes::<12>();
    let n3 = random_bytes::<12>();
    let c1 = B64.encode(seal(km.key(0), &n1, plain.as_bytes()));
    let c2 = B64.encode(seal(km.key(1), &n2, c1.as_bytes()));
    let c3 = B64.encode(seal(km.key(2), &n3, c2.as_bytes()));
    let mut nonces = Vec::with_capacity(36);
    nonces.extend_from_slice(&n1);
    nonces.extend_from_slice(&n2);
    nonces.extend_from_slice(&n3);
    format!("gcm:{}:{}", B64.encode(nonces), c3)
}

pub fn dec3(source: &str, km: &KeyMaterial) -> Result<String> {
    let s = source.trim();
    let rest = s
        .strip_prefix("gcm:")
        .ok_or_else(|| Error::Format("not a format-4 (gcm:) payload".into()))?;
    let (nonce_b64, ct) = rest
        .split_once(':')
        .ok_or_else(|| Error::Format("missing ciphertext".into()))?;
    let nonces = b64d(nonce_b64)?;
    if nonces.len() < 36 {
        return Err(Error::Format("nonce block too short".into()));
    }
    let (n1, n2, n3) = (&nonces[0..12], &nonces[12..24], &nonces[24..36]);
    let l3 = open(km.key(2), n3, &b64d(ct)?)?;
    let l2 = open(km.key(1), n2, &b64d(utf8(&l3)?)?)?;
    let l1 = open(km.key(0), n1, &b64d(utf8(&l2)?)?)?;
    String::from_utf8(l1).map_err(|e| Error::Format(format!("utf8: {e}")))
}

fn utf8(b: &[u8]) -> Result<&str> {
    std::str::from_utf8(b).map_err(|e| Error::Format(format!("utf8: {e}")))
}

/// Triple AES-256-GCM over raw bytes (backups): `GCM\0 ‖ n1 ‖ n2 ‖ n3 ‖ ciphertext`.
pub fn enc_bytes3(plain: &[u8], km: &KeyMaterial) -> Vec<u8> {
    let n1 = random_bytes::<12>();
    let n2 = random_bytes::<12>();
    let n3 = random_bytes::<12>();
    let c = seal(km.key(0), &n1, plain);
    let c = seal(km.key(1), &n2, &c);
    let c = seal(km.key(2), &n3, &c);
    let mut out = Vec::with_capacity(40 + c.len());
    out.extend_from_slice(&GCM_MAGIC);
    out.extend_from_slice(&n1);
    out.extend_from_slice(&n2);
    out.extend_from_slice(&n3);
    out.extend_from_slice(&c);
    out
}

pub fn dec_bytes3(source: &[u8], km: &KeyMaterial) -> Result<Vec<u8>> {
    if source.len() < 40 || source[..4] != GCM_MAGIC {
        return Err(Error::Format(
            "unsupported or legacy (non-GCM) encrypted data".into(),
        ));
    }
    let (n1, n2, n3) = (&source[4..16], &source[16..28], &source[28..40]);
    let c = open(km.key(2), n3, &source[40..])?;
    let c = open(km.key(1), n2, &c)?;
    open(km.key(0), n1, &c)
}

/// Single-layer check token stored in `vault.meta` (`enc`): `gcm:b64(nonce):b64(ct)`.
pub fn make_check_token(km: &KeyMaterial) -> String {
    let nonce = random_bytes::<12>();
    let ct = seal(km.key(0), &nonce, ENC_CHECK_PLAINTEXT.as_bytes());
    format!("gcm:{}:{}", B64.encode(nonce), B64.encode(ct))
}

pub fn verify_check_token(token: &str, km: &KeyMaterial) -> bool {
    let Some(rest) = token.strip_prefix("gcm:") else {
        return false;
    };
    let mut parts = rest.splitn(2, ':');
    let (Some(n), Some(ct)) = (parts.next(), parts.next()) else {
        return false;
    };
    let (Ok(nonce), Ok(ct)) = (b64d(n), b64d(ct)) else {
        return false;
    };
    if nonce.len() < 12 {
        return false;
    }
    match open(km.key(0), &nonce[..12], &ct) {
        Ok(pt) => pt == ENC_CHECK_PLAINTEXT.as_bytes(),
        Err(_) => false,
    }
}
