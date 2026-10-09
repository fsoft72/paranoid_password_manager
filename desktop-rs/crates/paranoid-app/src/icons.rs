//! Icon catalogue. The vault stores icon *names* from the Flutter app
//! (`lib/icons.dart`); here each name maps to a glyph or a brand monogram.

pub struct IconInfo {
    pub key: &'static str,
    pub category: &'static str,
    /// Emoji/symbol, or a 1–2 letter monogram for brands.
    pub glyph: &'static str,
}

macro_rules! icons {
    ($(($k:expr, $c:expr, $g:expr)),* $(,)?) => {
        pub const ICONS: &[IconInfo] = &[$(IconInfo { key: $k, category: $c, glyph: $g }),*];
    };
}

icons![
    ("folder", "General", "📁"),
    ("key", "General", "🔑"),
    ("creditCard", "General", "💳"),
    ("bank", "General", "🏦"),
    ("web", "General", "🌐"),
    ("email", "General", "✉"),
    ("account", "General", "👤"),
    ("wifi", "General", "📶"),
    ("shield", "General", "🛡"),
    ("database", "General", "🗄"),
    ("server", "General", "🖥"),
    ("cellphone", "General", "📱"),
    ("desktopClassic", "General", "🖥"),
    ("application", "General", "App"),
    ("cloud", "General", "☁"),
    ("note", "General", "📝"),
    ("pound", "General", "#"),
    ("wallet", "General", "👛"),
    ("briefcase", "General", "💼"),
    ("file", "General", "📄"),
    ("music", "General", "♪"),
    ("video", "General", "🎬"),
    ("image", "General", "🖼"),
    ("shopping", "General", "$"),
    ("facebook", "Social Media", "f"),
    ("instagram", "Social Media", "Ig"),
    ("twitter", "Social Media", "X"),
    ("linkedin", "Social Media", "in"),
    ("whatsapp", "Social Media", "Wa"),
    ("snapchat", "Social Media", "Sc"),
    ("tiktok", "Social Media", "Tt"),
    ("skype", "Social Media", "S"),
    ("slack", "Social Media", "Sl"),
    ("google", "Tech Companies", "G"),
    ("microsoft", "Tech Companies", "Ms"),
    ("apple", "Tech Companies", "Ap"),
    ("dropbox", "Tech Companies", "Db"),
    ("github", "Tech Companies", "Gh"),
    ("gitlab", "Tech Companies", "Gl"),
    ("android", "Tech Companies", "An"),
    ("spotify", "Entertainment", "Sp"),
    ("youtube", "Entertainment", "▶"),
    ("netflix", "Entertainment", "N"),
    ("twitch", "Entertainment", "Tw"),
    ("steam", "Entertainment", "St"),
    ("playstation", "Entertainment", "PS"),
    ("xbox", "Entertainment", "Xb"),
    ("nintendo", "Entertainment", "Ns"),
    ("visa", "Payment & Finance", "Vi"),
    ("mastercard", "Payment & Finance", "Mc"),
    ("bitcoin", "Payment & Finance", "Btc"),
    ("ethereum", "Payment & Finance", "Ξ"),
    ("aws", "Cloud Services", "aws"),
    ("azure", "Cloud Services", "Az"),
    ("googleCloud", "Cloud Services", "GC"),
    ("digitalOcean", "Cloud Services", "DO"),
    ("office365", "Productivity", "O"),
    ("googleDrive", "Productivity", "Gd"),
    ("googleMail", "Productivity", "M"),
    ("outlook", "Productivity", "Ol"),
];

pub fn categories() -> Vec<&'static str> {
    let mut c: Vec<&'static str> = vec![];
    for i in ICONS {
        if !c.contains(&i.category) {
            c.push(i.category);
        }
    }
    c
}

pub fn lookup(key: &str) -> Option<&'static IconInfo> {
    ICONS.iter().find(|i| i.key == key)
}

/// Glyph for an icon name; unknown/absent → generic document symbol.
pub fn glyph(key: Option<&str>) -> &'static str {
    key.and_then(lookup).map(|i| i.glyph).unwrap_or("📄")
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn catalogue_matches_flutter_icon_count() {
        assert_eq!(ICONS.len(), 60);
        assert_eq!(categories().len(), 7);
        assert_eq!(glyph(Some("key")), "🔑");
        assert_eq!(glyph(Some("nope")), "📄");
        assert_eq!(glyph(None), "📄");
        let mut keys: Vec<_> = ICONS.iter().map(|i| i.key).collect();
        keys.sort();
        keys.dedup();
        assert_eq!(keys.len(), 60);
    }
}
