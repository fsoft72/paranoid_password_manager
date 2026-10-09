use crate::model::{OtpAlgorithm, OtpEntry};
use hmac::{Hmac, Mac};

const B32: &[u8; 32] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

/// Uppercases, strips whitespace/dashes/padding and drops anything outside the base32 alphabet.
fn sanitize_base32(s: &str) -> String {
    s.to_uppercase()
        .chars()
        .filter(|c| B32.contains(&(*c as u8)) && c.is_ascii())
        .collect()
}

fn decode_base32(s: &str) -> Vec<u8> {
    let mut out = Vec::new();
    let (mut buf, mut bits) = (0u32, 0u32);
    for c in s.bytes() {
        let v = B32.iter().position(|&x| x == c).unwrap() as u32;
        buf = (buf << 5) | v;
        bits += 5;
        if bits >= 8 {
            bits -= 8;
            out.push((buf >> bits) as u8);
            buf &= (1 << bits) - 1;
        }
    }
    out
}

fn hotp(secret: &[u8], counter: u64, algo: OtpAlgorithm, digits: u32) -> String {
    let msg = counter.to_be_bytes();
    let mac: Vec<u8> = match algo {
        OtpAlgorithm::Sha1 => {
            let mut m = <Hmac<sha1::Sha1> as Mac>::new_from_slice(secret).unwrap();
            m.update(&msg);
            m.finalize().into_bytes().to_vec()
        }
        OtpAlgorithm::Sha256 => {
            let mut m = <Hmac<sha2::Sha256> as Mac>::new_from_slice(secret).unwrap();
            m.update(&msg);
            m.finalize().into_bytes().to_vec()
        }
        OtpAlgorithm::Sha512 => {
            let mut m = <Hmac<sha2::Sha512> as Mac>::new_from_slice(secret).unwrap();
            m.update(&msg);
            m.finalize().into_bytes().to_vec()
        }
    };
    let off = (mac[mac.len() - 1] & 0x0f) as usize;
    let bin = ((mac[off] as u32 & 0x7f) << 24)
        | ((mac[off + 1] as u32) << 16)
        | ((mac[off + 2] as u32) << 8)
        | (mac[off + 3] as u32);
    let modulus = 10u64.pow(digits.min(10));
    format!("{:0width$}", bin as u64 % modulus, width = digits as usize)
}

/// Code at `now_ms`, formatted with a space in the middle ("123 456"), or a
/// placeholder of em-dashes if the secret is invalid.
pub fn generate_totp_at(e: &OtpEntry, now_ms: i64) -> String {
    let secret = sanitize_base32(&e.secret);
    if secret.is_empty() || e.period == 0 || !(1..=10).contains(&e.digits) {
        return "—".repeat(e.digits.max(1) as usize);
    }
    let key = decode_base32(&secret);
    let counter = (now_ms.max(0) as u64 / 1000) / e.period as u64;
    let code = hotp(&key, counter, e.algorithm, e.digits);
    format_code(&code)
}

pub fn generate_totp(e: &OtpEntry) -> String {
    generate_totp_at(e, crate::model::now_ms())
}

fn format_code(code: &str) -> String {
    if code.len() <= 4 {
        return code.to_string();
    }
    let mid = code.len() / 2;
    format!("{} {}", &code[..mid], &code[mid..])
}

pub fn seconds_remaining_at(period: u32, now_ms: i64) -> u32 {
    let p = period.max(1) as i64;
    (p - (now_ms / 1000) % p) as u32
}

pub fn seconds_remaining(period: u32) -> u32 {
    seconds_remaining_at(period, crate::model::now_ms())
}
