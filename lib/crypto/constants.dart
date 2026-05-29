// ignore_for_file: constant_identifier_names

// Shared cryptographic constants used across the KDF and AES helpers.

/// Number of PBKDF2 iterations for key derivation.
/// OWASP 2023 recommendation for PBKDF2-HMAC-SHA256 is 210,000.
const PBKDF2_ITERATIONS = 210000;

/// Length of cryptographic salt in bytes.
const SALT_LENGTH = 16;

/// Length of derived key material in bytes (3 x 32-byte keys for triple encryption).
const KEY_MATERIAL_LENGTH = 96;

/// Length of initialization vector in bytes.
const IV_LENGTH = 16;

/// Length of GCM nonce in bytes (96-bit, per NIST SP 800-38D).
const GCM_NONCE_LENGTH = 12;

/// AES-256 key size in bytes.
const AES_KEY_SIZE_BYTES = 32;

/// Magic bytes identifying GCM-encrypted data: ASCII "GCM\0".
const GCM_MAGIC = [0x47, 0x43, 0x4D, 0x00];

/// KDF scheme identifier for the v2 key derivation: PBKDF2 (32 bytes) + HKDF-Expand.
///
/// Stored in `vault.meta` so the app knows which derivation path to use.
/// Vaults without this field use the legacy scheme (96-byte direct PBKDF2).
const KDF_PBKDF2_HKDF = 'pbkdf2_hkdf';

/// HKDF-Expand context string for v2 key derivation.
///
/// This value is baked into every v2-derived key - changing it would
/// invalidate all vaults saved with the v2 scheme.
const HKDF_INFO = 'paranoid_v2_key_material';
