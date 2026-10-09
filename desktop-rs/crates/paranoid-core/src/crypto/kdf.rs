use super::*;
use hmac::{Hmac, Mac};
use sha2::Sha256;
use zeroize::{Zeroize, ZeroizeOnDrop};

/// 96 bytes of key material = three AES-256 keys. Zeroed on drop.
#[derive(Clone, Zeroize, ZeroizeOnDrop)]
pub struct KeyMaterial([u8; KEY_MATERIAL_LENGTH]);

impl KeyMaterial {
    pub fn from_slice(b: &[u8]) -> crate::Result<Self> {
        let arr: [u8; KEY_MATERIAL_LENGTH] = b
            .try_into()
            .map_err(|_| crate::Error::Format(format!("key material must be 96 bytes, got {}", b.len())))?;
        Ok(Self(arr))
    }
    pub fn as_bytes(&self) -> &[u8; KEY_MATERIAL_LENGTH] {
        &self.0
    }
    pub fn key(&self, i: usize) -> &[u8] {
        &self.0[i * 32..(i + 1) * 32]
    }
}

impl std::fmt::Debug for KeyMaterial {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("KeyMaterial(<redacted>)")
    }
}

/// PBKDF2-HMAC-SHA256.
pub fn pbkdf2_sha256(password: &[u8], salt: &[u8], iterations: u32, out: &mut [u8]) {
    pbkdf2::pbkdf2::<Hmac<Sha256>>(password, salt, iterations, out)
        .expect("HMAC accepts any key length");
}

/// HKDF-Expand (RFC 5869 §2.3) with HMAC-SHA256; no Extract step.
pub fn hkdf_expand(prk: &[u8], info: &[u8], length: usize) -> Vec<u8> {
    let n = length.div_ceil(32);
    assert!(n <= 255, "HKDF-Expand: requested length too large");
    let mut okm = Vec::with_capacity(n * 32);
    let mut t: Vec<u8> = Vec::new();
    for i in 1..=n {
        let mut mac = <Hmac<Sha256> as Mac>::new_from_slice(prk).expect("any key length");
        mac.update(&t);
        mac.update(info);
        mac.update(&[i as u8]);
        t = mac.finalize().into_bytes().to_vec();
        okm.extend_from_slice(&t);
    }
    okm.truncate(length);
    okm
}

/// Current scheme (`kdf: pbkdf2_hkdf`): PBKDF2 → 32 bytes, HKDF-Expand → 96 bytes.
pub fn derive_v2(password: &str, salt: &[u8], iterations: u32) -> KeyMaterial {
    let mut prk = [0u8; 32];
    pbkdf2_sha256(password.as_bytes(), salt, iterations, &mut prk);
    let mut okm = hkdf_expand(&prk, HKDF_INFO.as_bytes(), KEY_MATERIAL_LENGTH);
    let km = KeyMaterial::from_slice(&okm).expect("96 bytes");
    prk.zeroize();
    okm.zeroize();
    km
}

/// Legacy scheme (no `kdf` field in vault.meta): PBKDF2 directly to 96 bytes.
pub fn derive_legacy(password: &str, salt: &[u8], iterations: u32) -> KeyMaterial {
    let mut out = [0u8; KEY_MATERIAL_LENGTH];
    pbkdf2_sha256(password.as_bytes(), salt, iterations, &mut out);
    let km = KeyMaterial(out);
    out.zeroize();
    km
}

/// `hashSyncPassword`: base64 of PBKDF2(password, fixed salt, 210k, 96 bytes).
pub fn hash_sync_password(password: &str) -> String {
    use base64::Engine;
    let km = derive_legacy(password, SYNC_KDF_SALT.as_bytes(), PBKDF2_ITERATIONS);
    base64::engine::general_purpose::STANDARD.encode(km.as_bytes())
}

/// Sync key material derived from the stored sync hash
/// (`SyncEngine.performSync`): salt = first 16 chars of the hash.
pub fn derive_sync_key(sync_hash: &str) -> crate::Result<KeyMaterial> {
    if sync_hash.len() < SALT_LENGTH {
        return Err(crate::Error::Invalid("sync hash too short".into()));
    }
    let salt = &sync_hash.as_bytes()[..SALT_LENGTH];
    Ok(derive_legacy(sync_hash, salt, PBKDF2_ITERATIONS))
}
