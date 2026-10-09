//! Cryptographic primitives, byte-compatible with the Flutter app
//! (`lib/utils.dart`, `lib/models/vault.dart`).

mod enc3;
mod kdf;

pub use enc3::{dec3, dec_bytes3, enc3, enc_bytes3, make_check_token, verify_check_token};
pub use kdf::{
    derive_legacy, derive_sync_key, derive_v2, hash_sync_password, hkdf_expand, pbkdf2_sha256,
    KeyMaterial,
};

pub const PBKDF2_ITERATIONS: u32 = 210_000;
pub const SALT_LENGTH: usize = 16;
pub const KEY_MATERIAL_LENGTH: usize = 96;
pub const GCM_NONCE_LENGTH: usize = 12;
pub const GCM_MAGIC: [u8; 4] = [0x47, 0x43, 0x4D, 0x00];
pub const KDF_PBKDF2_HKDF: &str = "pbkdf2_hkdf";
pub const HKDF_INFO: &str = "paranoid_v2_key_material";
pub const ENC_CHECK_PLAINTEXT: &str = "paranoid_enc_check_v4";
pub const SYNC_KDF_SALT: &str = "paranoid_sync_v1_kdf_salt";

/// Random bytes from the OS CSPRNG.
pub fn random_bytes<const N: usize>() -> [u8; N] {
    use rand::RngCore;
    let mut b = [0u8; N];
    rand::rngs::OsRng.fill_bytes(&mut b);
    b
}
