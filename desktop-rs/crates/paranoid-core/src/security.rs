//! Password strength, login throttling and a password generator.

pub const MIN_PASSWORD_LENGTH: usize = 12;

/// Strength score 0–5 (one point each: length ≥ 12, upper, lower, digit, symbol).
/// A master password is accepted when the score is at least 5 (all criteria).
pub fn password_strength(p: &str) -> u8 {
    if p.is_empty() {
        return 0;
    }
    let mut s = 0;
    if p.chars().count() >= MIN_PASSWORD_LENGTH {
        s += 1;
    }
    if p.chars().any(|c| c.is_ascii_uppercase()) {
        s += 1;
    }
    if p.chars().any(|c| c.is_ascii_lowercase()) {
        s += 1;
    }
    if p.chars().any(|c| c.is_ascii_digit()) {
        s += 1;
    }
    if p.chars().any(|c| !c.is_ascii_alphanumeric()) {
        s += 1;
    }
    s
}

pub fn is_acceptable_master_password(p: &str) -> bool {
    password_strength(p) >= 5
}

pub fn strength_label(score: u8) -> &'static str {
    match score {
        0 | 1 => "Very weak",
        2 => "Weak",
        3 => "Fair",
        4 => "Strong",
        _ => "Very strong",
    }
}

/// Progressive lock-out after failed logins: 1, 2, 4 … 300 seconds.
#[derive(Debug, Default)]
pub struct LoginThrottle {
    failed: u32,
    locked_until_ms: u64,
}

impl LoginThrottle {
    pub fn record_failure(&mut self, now_ms: u64) {
        self.failed = self.failed.saturating_add(1);
        let secs = (1u64 << (self.failed - 1).min(20)).clamp(1, 300);
        self.locked_until_ms = now_ms + secs * 1000;
    }
    pub fn record_success(&mut self) {
        *self = Self::default();
    }
    pub fn remaining_ms(&self, now_ms: u64) -> u64 {
        self.locked_until_ms.saturating_sub(now_ms)
    }
    pub fn is_locked(&self, now_ms: u64) -> bool {
        self.remaining_ms(now_ms) > 0
    }
}

/// Random password using the OS CSPRNG; guarantees one char of every selected class.
pub fn generate_password(len: usize, upper: bool, digits: bool, symbols: bool) -> String {
    use rand::{seq::SliceRandom, Rng};
    let mut classes: Vec<&[u8]> = vec![b"abcdefghijklmnopqrstuvwxyz"];
    if upper {
        classes.push(b"ABCDEFGHIJKLMNOPQRSTUVWXYZ");
    }
    if digits {
        classes.push(b"0123456789");
    }
    if symbols {
        classes.push(b"!@#$%^&*()-_=+[]{};:,.?/");
    }
    let len = len.max(classes.len());
    let mut rng = rand::rngs::OsRng;
    let all: Vec<u8> = classes.iter().flat_map(|c| c.iter().copied()).collect();
    let mut out: Vec<u8> = classes
        .iter()
        .map(|c| c[rng.gen_range(0..c.len())])
        .collect();
    while out.len() < len {
        out.push(all[rng.gen_range(0..all.len())]);
    }
    out.shuffle(&mut rng);
    String::from_utf8(out).unwrap()
}
