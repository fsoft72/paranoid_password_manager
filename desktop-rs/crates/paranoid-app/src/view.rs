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

pub struct Confirm {
    pub title: String,
    pub body: String,
    pub action: ConfirmAction,
}
