//! Password strength, login throttling and a password generator.

pub const MIN_PASSWORD_LENGTH: usize = 5;

/// Strength score 0–5 (one point each: length ≥ 5, upper, lower, digit, symbol).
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

/// Default length offered by the password generator.
pub const DEFAULT_GENERATED_LENGTH: usize = 24;
/// One symbol every `SYMBOL_EVERY` characters (at least one when enabled).
pub const SYMBOL_EVERY: usize = 10;

const LOWER_CHARS: &[u8] = b"abcdefghijklmnopqrstuvwxyz";
const UPPER_CHARS: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ";
const DIGIT_CHARS: &[u8] = b"0123456789";
const SYMBOL_CHARS: &[u8] = b"!@#$%^&*()-_=+[]{};:,.?/";

/// Number of symbols placed in a generated password of `len` characters.
pub fn symbol_count(len: usize) -> usize {
    (len / SYMBOL_EVERY).max(1)
}

/// Random password using the OS CSPRNG; guarantees one char of every selected class.
/// Symbols are kept to a few (see [`symbol_count`]) so the result stays easy to
/// type: the rest is drawn from letters and digits.
pub fn generate_password(len: usize, upper: bool, digits: bool, symbols: bool) -> String {
    use rand::{seq::SliceRandom, Rng};
    let mut classes: Vec<&[u8]> = vec![LOWER_CHARS];
    if upper {
        classes.push(UPPER_CHARS);
    }
    if digits {
        classes.push(DIGIT_CHARS);
    }
    let len = len.max(classes.len() + usize::from(symbols));
    let mut rng = rand::rngs::OsRng;
    let pick = |set: &[u8], rng: &mut rand::rngs::OsRng| set[rng.gen_range(0..set.len())];
    let mut out: Vec<u8> = classes.iter().map(|c| pick(c, &mut rng)).collect();
    if symbols {
        for _ in 0..symbol_count(len) {
            out.push(pick(SYMBOL_CHARS, &mut rng));
        }
    }
    let pool: Vec<u8> = classes.iter().flat_map(|c| c.iter().copied()).collect();
    while out.len() < len {
        out.push(pick(&pool, &mut rng));
    }
    out.shuffle(&mut rng);
    String::from_utf8(out).expect("generated password is ASCII")
}

/// Whether `c` is one of the generator's symbol characters.
pub fn is_generator_symbol(c: char) -> bool {
    c.is_ascii() && SYMBOL_CHARS.contains(&(c as u8))
}
