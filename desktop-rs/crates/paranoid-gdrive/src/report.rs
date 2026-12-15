//! Step-by-step connection diagnostics for the Google Drive backend.

/// Outcome of one diagnostic step.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StepStatus {
    Ok,
    Warn,
    Fail,
    Skipped,
}

impl StepStatus {
    /// Short tag used in the plain-text report.
    pub fn tag(self) -> &'static str {
        match self {
            StepStatus::Ok => "OK",
            StepStatus::Warn => "WARN",
            StepStatus::Fail => "FAIL",
            StepStatus::Skipped => "SKIP",
        }
    }
}

/// One line of the report: what was checked, the result and an optional fix hint.
#[derive(Debug, Clone)]
pub struct DiagStep {
    pub name: String,
    pub status: StepStatus,
    pub detail: String,
    pub hint: Option<String>,
}

/// Full result of a connection test.
#[derive(Debug, Clone, Default)]
pub struct DiagnosticReport {
    pub steps: Vec<DiagStep>,
}

impl DiagnosticReport {
    /// Appends a step.
    pub fn push(
        &mut self,
        name: &str,
        status: StepStatus,
        detail: impl Into<String>,
        hint: Option<String>,
    ) {
        self.steps.push(DiagStep {
            name: name.to_string(),
            status,
            detail: detail.into(),
            hint,
        });
    }

    /// True when no step failed (warnings are allowed).
    pub fn is_ok(&self) -> bool {
        self.steps.iter().all(|s| s.status != StepStatus::Fail)
    }

    /// Plain-text report, suitable for copying into a bug report.
    pub fn to_text(&self) -> String {
        let mut out = String::from("Google Drive sync test\n");
        for s in &self.steps {
            out.push_str(&format!("[{}] {}: {}\n", s.status.tag(), s.name, s.detail));
            if let Some(h) = &s.hint {
                out.push_str(&format!("      -> {h}\n"));
            }
        }
        out.push_str(if self.is_ok() {
            "Result: all checks passed\n"
        } else {
            "Result: connection FAILED\n"
        });
        out
    }
}

/// Suggests a fix for a Google API / OAuth error message, when it is recognisable.
pub fn hint_for(error: &str) -> Option<String> {
    let e = error.to_lowercase();
    let h = if e.contains("invalid_grant") {
        "The sign-in expired or was revoked. Sign out and sign in again."
    } else if e.contains("invalid_client") || e.contains("unauthorized_client") {
        "Client ID / secret rejected by Google. Check the custom OAuth client in Settings."
    } else if e.contains("accessnotconfigured") || e.contains("has not been used") {
        "The Google Drive API is not enabled for this OAuth project. Enable it in Google Cloud Console."
    } else if e.contains("insufficientpermissions")
        || e.contains("insufficient authentication scopes")
    {
        "The granted scopes are not enough. Sign out and sign in again, accepting every permission."
    } else if e.contains("storagequotaexceeded") {
        "Your Google Drive storage is full."
    } else if e.contains("ratelimit") || e.contains("429") {
        "Google is rate limiting requests. Wait a few minutes and retry."
    } else if e.contains("dns") || e.contains("resolve") {
        "DNS lookup failed. Check the internet connection and DNS settings."
    } else if e.contains("timed out") || e.contains("timeout") {
        "The request timed out. Check the connection, proxy or firewall."
    } else if e.contains("certificate") || e.contains("tls") || e.contains("ssl") {
        "TLS error. Check the system clock and any proxy that intercepts HTTPS."
    } else if e.contains("connect") {
        "Cannot reach Google. Check the internet connection, proxy or firewall."
    } else {
        return None;
    };
    Some(h.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn text_lists_steps_hints_and_verdict() {
        let mut r = DiagnosticReport::default();
        r.push("Network", StepStatus::Ok, "reachable", None);
        r.push(
            "Token",
            StepStatus::Fail,
            "invalid_grant",
            hint_for("invalid_grant"),
        );
        let t = r.to_text();
        assert!(t.contains("[OK] Network: reachable"));
        assert!(t.contains("[FAIL] Token: invalid_grant"));
        assert!(t.contains("-> The sign-in expired"));
        assert!(t.contains("connection FAILED"));
        assert!(!r.is_ok());
    }

    #[test]
    fn warnings_do_not_fail_the_report() {
        let mut r = DiagnosticReport::default();
        r.push("About", StepStatus::Warn, "x", None);
        assert!(r.is_ok());
    }
}
