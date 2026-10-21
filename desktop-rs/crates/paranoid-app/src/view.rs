use crate::ui::{
    backup::BackupForm,
    entry::{EntryForm, EntryViewState},
    import::ImportForm,
    manage::{TemplateForm, WorkspacesForm},
    otp::{OtpForm, OtpToolsForm},
    password::PasswordForm,
    settings::SettingsForm,
};
use paranoid_core::backup::BackupData;

pub enum View {
    Welcome,
    Entry(EntryViewState),
    EditEntry(Box<EntryForm>),
    EditOtp(Box<OtpForm>),
    OtpTools(Box<OtpToolsForm>),
    Templates,
    EditTemplate(Box<TemplateForm>),
    Workspaces(Box<WorkspacesForm>),
    Settings(Box<SettingsForm>),
    Backup(Box<BackupForm>),
    Import(Box<ImportForm>),
    ChangePassword(Box<PasswordForm>),
    About,
}

/// Destructive actions that need a confirmation click.
pub enum ConfirmAction {
    DeleteEntry(String),
    DeleteOtp(String),
    DeleteTemplate(String),
    DeleteWorkspace(String),
    ClearOtp,
    ApplyBackup(Box<BackupData>),
}

/// True when going to `nav` (or to another tab, `tab_changed`) would drop an
/// entry form with unsaved changes. Locking never asks: it must always work.
pub fn leaves_unsaved_entry(view: &View, tab_changed: bool, nav: Option<&crate::ui::Nav>) -> bool {
    use crate::ui::Nav;
    let View::EditEntry(form) = view else {
        return false;
    };
    if !form.is_dirty() {
        return false;
    }
    tab_changed || matches!(nav, Some(Nav::To(_) | Nav::Quit))
}

pub struct Confirm {
    pub title: String,
    pub body: String,
    pub action: ConfirmAction,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ui::Nav;
    use paranoid_core::model::VaultEntry;

    fn dirty_form() -> View {
        let mut f = EntryForm::edit(VaultEntry::new("x"));
        f.entry.title = "changed".into();
        View::EditEntry(Box::new(f))
    }

    #[test]
    fn leaving_a_dirty_entry_form_needs_a_confirmation() {
        let to_welcome = Nav::To(View::Welcome);
        assert!(leaves_unsaved_entry(
            &dirty_form(),
            false,
            Some(&to_welcome)
        ));
        assert!(leaves_unsaved_entry(&dirty_form(), false, Some(&Nav::Quit)));
        assert!(leaves_unsaved_entry(&dirty_form(), true, None)); // tab switch
        assert!(!leaves_unsaved_entry(&dirty_form(), false, None));
        assert!(!leaves_unsaved_entry(
            &dirty_form(),
            false,
            Some(&Nav::Lock)
        ));
        let clean = View::EditEntry(Box::new(EntryForm::edit(VaultEntry::new("x"))));
        assert!(!leaves_unsaved_entry(&clean, true, Some(&to_welcome)));
        assert!(!leaves_unsaved_entry(
            &View::Welcome,
            true,
            Some(&to_welcome)
        ));
    }
}
