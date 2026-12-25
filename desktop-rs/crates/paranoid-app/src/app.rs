use crate::clipboard::ClipboardManager;
use crate::glyphs::Ico;
use crate::keyring_store::KeyringStore;
use crate::paths::AppPaths;
use crate::session::{sync_error_text, Session, SyncNotice, SyncWatch};
use crate::tray::{Tray, TrayAction};
use crate::ui::auth::{auth_screen, AuthEnv, AuthState, Mode};
use crate::ui::entry::{edit_entry, show_entry, EntryForm, EntryViewState};
use crate::ui::manage::{edit_template, templates, workspaces};
use crate::ui::otp::{edit_otp, otp_list, otp_tools, OtpForm, OtpToolsForm};
use crate::ui::password::{change_password, PasswordForm};
use crate::ui::settings::{restart_sync, settings, status_text, sync_now, SettingsForm};
use crate::ui::widgets::*;
use crate::ui::{backup::backup, import::import, Env, Nav, Toasts};
use crate::view::{Confirm, ConfirmAction, View};
use crate::{icons, theme};
use eframe::egui::{self, RichText};
use paranoid_core::backup::apply_backup;
use paranoid_core::model::FieldType;
use paranoid_core::security::LoginThrottle;
use paranoid_core::settings::{EntrySort, FallbackSecrets, FileSecrets, SecretStore, Settings};
use paranoid_core::store::Vault;
use paranoid_core::sync::{sync_busy, SyncCommand};
use std::sync::Arc;
use std::time::{Duration, Instant};

/// Maximum width of the detail column, in points.
const DETAIL_MAX_WIDTH: f32 = 820.0;

#[derive(Default, Clone)]
pub struct Options {
    pub data_dir: Option<std::path::PathBuf>,
    pub config_dir: Option<std::path::PathBuf>,
    /// Do not use the OS keyring (secrets go to the encrypted file only).
    pub no_keyring: bool,
    /// Do not create the tray icon (closing the window quits the app).
    pub no_tray: bool,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Tab {
    Passwords,
    Otp,
}

enum Screen {
    Create,
    Unlock,
    Main,
}

struct MainState {
    tab: Tab,
    prev_tab: Tab,
    search: String,
    /// When set, the password list shows only the entries with this tag.
    tag_filter: Option<String>,
    view: View,
    confirm: Option<Confirm>,
    /// Navigation held back until the user discards the unsaved entry edits.
    leave: Option<PendingLeave>,
}

/// Where the user asked to go while the entry form had unsaved changes.
struct PendingLeave {
    tab: Tab,
    nav: Nav,
}

/// Longest time the shutdown may stall before the process is ended anyway; a
/// running sync is never cut short, the watchdog waits for it.
const QUIT_WATCHDOG: Duration = Duration::from_secs(8);

pub struct ParanoidApp {
    opts: Options,
    paths: AppPaths,
    settings: Settings,
    screen: Screen,
    session: Option<Session>,
    auth: AuthState,
    throttle: LoginThrottle,
    clipboard: ClipboardManager,
    toasts: Toasts,
    main: MainState,
    workspace: String,
    started: Instant,
    last_activity: Instant,
    was_focused: bool,
    tray: Option<Tray>,
    quitting: bool,
    /// Quit requested while a sync is running: waits for it, then closes.
    quit_after_sync: bool,
    sync_watch: SyncWatch,
    repaint: Arc<dyn Fn() + Send + Sync>,
}

impl ParanoidApp {
    pub fn new(ctx: &egui::Context, opts: Options) -> Self {
        theme::apply(ctx);
        let paths = AppPaths::resolve(opts.data_dir.clone(), opts.config_dir.clone());
        let mut toasts = Toasts::default();
        let settings = Settings::load(&paths.settings_path).unwrap_or_else(|e| {
            toasts.err(format!("Cannot read settings: {e}"));
            Settings::default()
        });
        let c = ctx.clone();
        let repaint: Arc<dyn Fn() + Send + Sync> = Arc::new(move || c.request_repaint());
        let screen = if Vault::exists(&paths.vault_dir) {
            Screen::Unlock
        } else {
            Screen::Create
        };
        let tray = if opts.no_tray { None } else { Tray::start(ctx) };
        Self {
            opts,
            paths,
            settings,
            screen,
            session: None,
            auth: AuthState::default(),
            throttle: LoginThrottle::default(),
            clipboard: ClipboardManager::system(),
            toasts,
            main: MainState {
                tab: Tab::Passwords,
                prev_tab: Tab::Passwords,
                search: String::new(),
                tag_filter: None,
                view: View::Welcome,
                confirm: None,
                leave: None,
            },
            workspace: String::new(),
            started: Instant::now(),
            last_activity: Instant::now(),
            was_focused: true,
            tray,
            quitting: false,
            quit_after_sync: false,
            sync_watch: SyncWatch::default(),
            repaint,
        }
    }

    /// Callback that brings the window to the front (used when a second
    /// launch is detected); safe to call from any thread.
    pub fn show_handle(&self, ctx: &egui::Context) -> Arc<dyn Fn() + Send + Sync> {
        if let Some(tray) = &self.tray {
            return tray.show_handle();
        }
        let ctx = ctx.clone();
        Arc::new(move || {
            crate::tray::show_window(&ctx);
        })
    }

    fn on_unlocked(&mut self, mut vault: Vault) {
        vault.save_plain_json = self.settings.save_json;
        let file = FileSecrets::new(vault.dir(), vault.key().clone());
        let secrets: Arc<dyn SecretStore> = if self.opts.no_keyring {
            Arc::new(file)
        } else {
            Arc::new(FallbackSecrets {
                primary: Box::new(KeyringStore),
                fallback: Box::new(file),
            })
        };
        self.workspace = vault.reconcile_workspace(&self.settings.current_workspace_id);
        let mut session = Session::new(vault, secrets);
        let repaint = self.repaint.clone();
        // A failure is kept in `sync_problem`, like the other reasons not to start.
        let _ = session.start_sync(&self.settings, Arc::new(move || repaint()));
        if let Some(p) = session.sync_problem() {
            self.toasts.err(p);
        }
        self.sync_watch = SyncWatch::default();
        self.session = Some(session);
        self.main = MainState {
            tab: Tab::Passwords,
            prev_tab: Tab::Passwords,
            search: String::new(),
            tag_filter: None,
            view: View::Welcome,
            confirm: None,
            leave: None,
        };
        self.screen = Screen::Main;
        self.last_activity = Instant::now();
    }

    pub fn lock(&mut self) {
        if let Some(s) = self.session.take() {
            if let Err(e) = s.lock() {
                self.toasts
                    .err(format!("Could not save before locking: {e}"));
            }
        }
        self.auth.reset();
        self.main.view = View::Welcome;
        self.main.confirm = None;
        self.main.search.clear();
        self.main.tag_filter = None;
        self.screen = Screen::Unlock;
    }

    /// Hides the window in the tray. With an auto-lock timeout the vault stays
    /// unlocked (pending edits are saved) until the timeout elapses, so reopening
    /// within that period does not ask for the password; with "Never" it locks now.
    fn hide_to_tray(&mut self, ctx: &egui::Context) {
        let Some(tray) = &self.tray else { return };
        tray.set_hidden(true);
        match self.session.as_mut() {
            Some(s) if self.settings.inactivity_timeout_min > 0 => {
                if let Err(e) = s.flush() {
                    self.toasts.err(format!("Save failed: {e}"));
                }
                self.main.confirm = None;
                self.last_activity = Instant::now();
            }
            _ => self.lock(),
        }
        crate::tray::hide_window(ctx);
    }

    /// Closes the window for real: with a tray the close request is not
    /// turned into hide-to-tray. The vault is locked in `on_exit`. A running
    /// sync is not interrupted: the quit is done as soon as it ends.
    fn quit(&mut self, ctx: &egui::Context) {
        if self.start_final_sync() {
            self.quit_after_sync = true;
            ctx.request_repaint();
            return;
        }
        self.quit_now(ctx);
    }

    /// Saves the last edits; true when a sync is running or has changes to
    /// push, which is then done at once instead of after the usual delay.
    fn start_final_sync(&mut self) -> bool {
        let Some(s) = self.session.as_mut() else {
            return sync_busy();
        };
        if let Err(e) = s.flush() {
            self.toasts.err(format!("Save failed: {e}"));
        }
        if !sync_busy() {
            return false;
        }
        s.sync_send(SyncCommand::ForceSync);
        true
    }

    /// Shows the result of manual syncs and new sync failures.
    fn report_sync(&mut self) {
        let Some(state) = self.session.as_ref().and_then(|s| s.sync_state()) else {
            return;
        };
        match self.sync_watch.update(&state) {
            Some(SyncNotice::Done) => self.toasts.ok("Synced with Google Drive"),
            Some(SyncNotice::Failed(e)) => self.toasts.err(format!("Sync failed: {e}")),
            None => {}
        }
    }

    /// Ends the process without waiting for the sync. Safe: the upload marker
    /// on disk makes the next start complete it.
    fn abandon_sync_and_exit(&self) -> ! {
        // Holding the vault lock, no other thread can be halfway through a save.
        let _vault = self.session.as_ref().map(|s| s.vault());
        std::process::exit(0);
    }

    fn quit_now(&mut self, ctx: &egui::Context) {
        self.quit_after_sync = false;
        self.quitting = true;
        // Save first, then arm a watchdog: if the normal shutdown ever stalls
        // the process still ends instead of staying frozen (never mid-sync).
        if let Some(s) = self.session.as_mut() {
            if let Err(e) = s.flush() {
                eprintln!("could not save before quitting: {e}");
            }
        }
        std::thread::spawn(|| {
            std::thread::sleep(QUIT_WATCHDOG);
            while sync_busy() {
                std::thread::sleep(Duration::from_millis(200));
            }
            std::process::exit(0);
        });
        ctx.send_viewport_cmd(egui::ViewportCommand::Close);
    }

    /// While a quit waits for the sync: shows a notice and completes the quit.
    fn wait_for_sync_to_quit(&mut self, ctx: &egui::Context) {
        if !self.quit_after_sync {
            return;
        }
        if !sync_busy() {
            self.quit_now(ctx);
            return;
        }
        // Modal: blocks the whole window until the sync is done.
        let mut abandon = false;
        egui::Modal::new(egui::Id::new("quit_waits_for_sync")).show(ctx, |ui| {
            ui.set_width(320.0);
            ui.vertical_centered(|ui| {
                ui.add_space(6.0);
                ui.spinner();
                ui.add_space(8.0);
                heading(ui, "Syncing…");
                ui.add_space(4.0);
                muted(
                    ui,
                    "Please wait: the app will close when the sync is finished.",
                );
                ui.add_space(6.0);
                abandon = ui
                    .button("Quit without syncing")
                    .on_hover_text("The changes are saved here and sent at the next start")
                    .clicked();
                ui.add_space(6.0);
            });
        });
        if abandon {
            self.abandon_sync_and_exit();
        }
        ctx.request_repaint_after(Duration::from_millis(200));
    }

    /// Handles the window close button and the tray menu requests.
    fn handle_tray(&mut self, ctx: &egui::Context) {
        if self.tray.is_none() {
            // No tray: the close button quits, but never in the middle of a sync.
            if ctx.input(|i| i.viewport().close_requested())
                && !self.quitting
                && self.start_final_sync()
            {
                ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
                self.quit_after_sync = true;
            }
            return;
        }
        if ctx.input(|i| i.viewport().close_requested()) && !self.quitting {
            ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
            self.hide_to_tray(ctx);
        }
        while let Some(action) = self.tray.as_ref().and_then(|t| t.poll()) {
            match action {
                TrayAction::Hide => self.hide_to_tray(ctx),
                TrayAction::Lock => self.lock(),
                TrayAction::Sync => {
                    if let Some(s) = self.session.as_mut() {
                        sync_now(s, &mut self.toasts);
                    }
                }
                TrayAction::Quit => self.quit(ctx),
            }
        }
    }

    fn track_activity(&mut self, ctx: &egui::Context) {
        // Check the timeout before recording new input: a hidden window may not
        // run its update loop, and the events that come with reopening it must
        // not restart an inactivity period that already expired.
        let mins = self.settings.inactivity_timeout_min;
        let timeout = Duration::from_secs(mins as u64 * 60);
        if mins > 0 && self.session.is_some() && self.last_activity.elapsed() >= timeout {
            self.lock();
        }
        let active = ctx.input(|i| {
            i.pointer.delta() != egui::Vec2::ZERO
                || i.pointer.any_down()
                || !i.events.is_empty()
                || i.smooth_scroll_delta != egui::Vec2::ZERO
        });
        if active {
            self.last_activity = Instant::now();
        }
        let focused = ctx.input(|i| i.viewport().focused.unwrap_or(true));
        if focused && !self.was_focused {
            if let Some(s) = &self.session {
                s.sync_send(SyncCommand::Resumed);
            }
        }
        self.was_focused = focused;
        if mins > 0 && self.session.is_some() {
            ctx.request_repaint_after(Duration::from_secs(5));
        }
    }

    fn main_ui(&mut self, ctx: &egui::Context) {
        let Some(session) = self.session.as_mut() else {
            return;
        };
        // debounced autosave
        if let Err(e) = session.flush_if_due() {
            self.toasts.err(format!("Save failed: {e}"));
        }
        if let Some(d) = session.save_due_in() {
            ctx.request_repaint_after(d + Duration::from_millis(20));
        }

        let mut nav: Option<Nav> = None;
        let mut confirm = self.main.confirm.take();
        let mut env = Env {
            session,
            settings: &mut self.settings,
            paths: &self.paths,
            clipboard: &self.clipboard,
            toasts: &mut self.toasts,
            repaint: &self.repaint,
            workspace: &mut self.workspace,
            confirm: &mut confirm,
        };
        let main = &mut self.main;
        if main.tab != main.prev_tab {
            // leaving a tab closes the item that belongs to it
            let stale = match main.tab {
                Tab::Otp => matches!(main.view, View::Entry(_) | View::EditEntry(_)),
                Tab::Passwords => matches!(main.view, View::EditOtp(_) | View::OtpTools(_)),
            };
            if stale {
                main.view = View::Welcome;
            }
            main.prev_tab = main.tab;
        }

        // ---- nav rail --------------------------------------------------------
        egui::SidePanel::left("rail")
            .exact_width(64.0)
            .resizable(false)
            .frame(
                egui::Frame::new()
                    .fill(theme::NAVY_DARK)
                    .stroke(egui::Stroke::new(1.0_f32, theme::FIELD_ROW_BORDER))
                    .inner_margin(egui::Margin::symmetric(8, 10)),
            )
            .show(ctx, |ui| {
                ui.spacing_mut().item_spacing.y = 6.0;
                ui.vertical_centered(|ui| {
                    brand_mark(ui);
                    ui.add_space(14.0);
                    rail_tab(ui, &mut main.tab, Tab::Passwords, Ico::Key, "Passwords");
                    rail_tab(ui, &mut main.tab, Tab::Otp, Ico::Token, "2FA tokens");
                });
                ui.with_layout(egui::Layout::bottom_up(egui::Align::Center), |ui| {
                    ui.spacing_mut().item_spacing.y = 6.0;
                    if rail_button(ui, Ico::Lock, "Lock the vault (Ctrl+L)").clicked() {
                        nav = Some(Nav::Lock);
                    }
                    let more = rail_button(ui, Ico::Menu, "Menu");
                    let menu_id = egui::Id::new("main_menu");
                    if more.clicked() {
                        ui.memory_mut(|m| m.toggle_popup(menu_id));
                    }
                    egui::popup::popup_above_or_below_widget(
                        ui,
                        menu_id,
                        &more,
                        egui::AboveOrBelow::Above,
                        egui::PopupCloseBehavior::CloseOnClick,
                        |ui| {
                            ui.set_min_width(200.0);
                            flat_menu_style(ui);
                            if ui.button("Templates").clicked() {
                                nav = Some(Nav::To(View::Templates));
                            }
                            if ui.button("Workspaces").clicked() {
                                nav = Some(Nav::To(View::Workspaces(Box::default())));
                            }
                            if ui.button("2FA import / export").clicked() {
                                main.tab = Tab::Otp;
                                nav = Some(Nav::To(View::OtpTools(Box::<OtpToolsForm>::default())));
                            }
                            if ui.button("Backup").clicked() {
                                nav = Some(Nav::To(View::Backup(Box::default())));
                            }
                            if ui.button("Import from others...").clicked() {
                                nav = Some(Nav::To(View::Import(Box::default())));
                            }
                            if ui.button("Change master password").clicked() {
                                nav = Some(Nav::To(View::ChangePassword(
                                    Box::<PasswordForm>::default(),
                                )));
                            }
                            if env.settings.sync_enabled && ui.button("Sync now").clicked() {
                                sync_now(env.session, env.toasts);
                            }
                            ui.separator();
                            if ui.button("About").clicked() {
                                nav = Some(Nav::To(View::About));
                            }
                            if ui.button("Quit").clicked() {
                                nav = Some(Nav::Quit);
                            }
                        },
                    );
                    if rail_button(ui, Ico::Sliders, "Settings").clicked() {
                        nav = Some(Nav::To(View::Settings(Box::new(SettingsForm::load(&env)))));
                    }
                    let dot = match (env.session.sync_state(), env.session.sync_problem()) {
                        (Some(st), _) => {
                            let (txt, c) = status_text(st.status);
                            Some(match &st.last_error {
                                // Red until a sync succeeds, also while retrying.
                                Some(e) => (theme::ERROR, format!("{txt}\n{}", sync_error_text(e))),
                                None => (c, txt.to_string()),
                            })
                        }
                        (None, Some(p)) => Some((theme::ERROR, p.to_string())),
                        (None, None) => None,
                    };
                    if let Some((c, tip)) = dot {
                        if sync_dot(ui, c, &tip).clicked() {
                            let mut f = SettingsForm::load(&env);
                            f.tab = crate::ui::settings::Tab::Sync;
                            nav = Some(Nav::To(View::Settings(Box::new(f))));
                        }
                    }
                });
            });

        // ---- list ----------------------------------------------------------
        egui::SidePanel::left("list")
            .resizable(true)
            .default_width(340.0)
            .width_range(280.0..=520.0)
            .frame(
                egui::Frame::new()
                    .fill(theme::DEEP_DARK)
                    .stroke(egui::Stroke::new(1.0_f32, theme::FIELD_ROW_BORDER))
                    .inner_margin(egui::Margin::same(12)),
            )
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.label(semibold(
                        if main.tab == Tab::Passwords {
                            "Passwords"
                        } else {
                            "2FA tokens"
                        },
                        18.0,
                    ));
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        let label = if main.tab == Tab::Passwords {
                            "New"
                        } else {
                            "New token"
                        };
                        if primary_button(ui, &format!("+  {label}")).clicked() {
                            nav = Some(Nav::To(if main.tab == Tab::Passwords {
                                let tpl = default_template(&env);
                                let t = env.session.vault().template(&tpl).cloned();
                                View::EditEntry(Box::new(EntryForm::new_entry(
                                    t.as_ref(),
                                    env.workspace,
                                )))
                            } else {
                                View::EditOtp(Box::new(OtpForm::new_token(env.workspace)))
                            }));
                        }
                    });
                });
                ui.add_space(2.0);
                search_box(ui, &mut main.search);
                ui.horizontal(|ui| {
                    workspace_combo(ui, &mut env);
                    let v = env.session.vault();
                    let (n, o) = (v.entries.len(), v.otp.len());
                    drop(v);
                    let (count, noun) = if main.tab == Tab::Passwords {
                        (n, "item")
                    } else {
                        (o, "token")
                    };
                    muted(
                        ui,
                        &format!("{count} {noun}{}", if count == 1 { "" } else { "s" }),
                    );
                    if main.tab == Tab::Passwords {
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            sort_combo(ui, &mut env);
                        });
                    }
                    if main.tab == Tab::Otp {
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            if ui
                                .small_button("Import / export")
                                .on_hover_text("Import or export tokens as 2FAS JSON")
                                .clicked()
                            {
                                nav = Some(Nav::To(View::OtpTools(Box::<OtpToolsForm>::default())));
                            }
                        });
                    }
                });
                ui.add_space(2.0);
                let n = match main.tab {
                    Tab::Passwords => {
                        tag_filter_chip(ui, &mut main.tag_filter);
                        entry_list(
                            ui,
                            &mut env,
                            &main.search,
                            main.tag_filter.as_deref(),
                            &main.view,
                        )
                    }
                    Tab::Otp => otp_list(ui, &mut env, &main.search),
                };
                if n.is_some() {
                    nav = n;
                }
            });

        // ---- detail ---------------------------------------------------------
        egui::CentralPanel::default()
            .frame(
                egui::Frame::new()
                    .fill(theme::DEEP_DARK)
                    .inner_margin(egui::Margin::symmetric(28, 22)),
            )
            .show(ctx, |ui| {
                if matches!(main.view, View::About) {
                    // The panel margin is part of the backdrop: it fills the whole pane.
                    let pane = ui.max_rect().expand2(egui::vec2(28.0, 22.0));
                    crate::ui::about::paint_backdrop(ctx, ui, pane);
                }
                // Cap the reading width: very wide windows keep a comfortable column.
                let full = ui.max_rect();
                let col = egui::Rect::from_min_size(
                    full.min,
                    egui::vec2(
                        if matches!(main.view, View::About) {
                            full.width()
                        } else {
                            full.width().min(DETAIL_MAX_WIDTH)
                        },
                        full.height(),
                    ),
                );
                let n = ui
                    .scope_builder(egui::UiBuilder::new().max_rect(col), |ui| {
                        match &mut main.view {
                            View::Welcome => welcome(ui, &mut env),
                            View::Entry(st) => show_entry(ui, &mut env, st),
                            View::EditEntry(f) => edit_entry(ui, &mut env, f),
                            View::EditOtp(f) => edit_otp(ui, &mut env, f),
                            View::OtpTools(f) => otp_tools(ui, &mut env, f),
                            View::Templates => templates(ui, &mut env),
                            View::EditTemplate(f) => edit_template(ui, &mut env, f),
                            View::Workspaces(f) => workspaces(ui, &mut env, f),
                            View::Settings(f) => settings(ui, &mut env, f),
                            View::Backup(f) => backup(ui, &mut env, f),
                            View::Import(f) => import(ui, &mut env, f),
                            View::ChangePassword(f) => change_password(ui, &mut env, f),
                            View::About => crate::ui::about::about(ui, &mut env),
                        }
                    })
                    .inner;
                if n.is_some() {
                    nav = n;
                }
            });

        // ---- confirm dialog --------------------------------------------------
        if let Some(c) = env.confirm.as_ref() {
            let (mut yes, mut no) = (false, false);
            modal(ctx, &c.title, |ui| {
                ui.label(&c.body);
                ui.add_space(8.0);
                ui.horizontal(|ui| {
                    if danger_button(ui, "Confirm").clicked() {
                        yes = true;
                    }
                    if ui.button("Cancel").clicked() {
                        no = true;
                    }
                });
            });
            if yes {
                let c = env.confirm.take().unwrap();
                if let Some(n) = apply_confirm(&mut env, c.action) {
                    nav = Some(n);
                }
            } else if no {
                *env.confirm = None;
            }
        }

        if ctx.input(|i| i.modifiers.command && i.key_pressed(egui::Key::L)) {
            nav = Some(Nav::Lock);
        }

        self.main.confirm = confirm;
        self.guard_unsaved_entry(ctx, &mut nav);
        match nav {
            Some(Nav::To(v)) => self.main.view = v,
            Some(Nav::FilterTag(tag)) => self.filter_by_tag(tag),
            Some(Nav::Lock) => self.lock(),
            Some(Nav::Quit) => self.quit(ctx),
            None => {}
        }
    }
}

impl ParanoidApp {
    /// Lists every entry with `tag`: search and workspace are cleared so that
    /// no entry with that tag stays hidden.
    fn filter_by_tag(&mut self, tag: String) {
        self.main.tag_filter = Some(tag);
        self.main.search.clear();
        if self.workspace.is_empty() {
            return;
        }
        self.workspace.clear();
        self.settings.current_workspace_id.clear();
        if let Err(e) = self.settings.save(&self.paths.settings_path) {
            self.toasts.err(format!("Cannot save settings: {e}"));
        }
    }

    /// Holds back `nav` (or a tab switch) that would drop unsaved entry edits
    /// and asks "Discard changes?"; a confirmed discard releases it.
    fn guard_unsaved_entry(&mut self, ctx: &egui::Context, nav: &mut Option<Nav>) {
        let main = &mut self.main;
        if main.leave.is_some() {
            let (mut discard, mut keep) = (false, false);
            modal(ctx, "Discard changes?", |ui| {
                ui.label("This entry has unsaved changes.");
                ui.add_space(8.0);
                ui.horizontal(|ui| {
                    discard = danger_button(ui, "Discard").clicked();
                    keep = ui.button("Keep editing").clicked();
                });
            });
            if discard {
                let p = main.leave.take().unwrap();
                main.tab = p.tab;
                *nav = Some(p.nav);
                return;
            }
            if keep {
                main.leave = None;
            }
        }
        let tab_changed = main.tab != main.prev_tab;
        if !crate::view::leaves_unsaved_entry(&main.view, tab_changed, nav.as_ref()) {
            return;
        }
        main.leave = Some(PendingLeave {
            tab: main.tab,
            nav: nav.take().unwrap_or(Nav::To(View::Welcome)),
        });
        main.tab = main.prev_tab;
    }
}

fn default_template(env: &Env) -> String {
    let v = env.session.vault();
    v.templates
        .iter()
        .find(|t| t.preferred)
        .or_else(|| v.template("website"))
        .or_else(|| v.templates.first())
        .map(|t| t.id.clone())
        .unwrap_or_else(|| "website".into())
}

fn apply_confirm(env: &mut Env, action: ConfirmAction) -> Option<Nav> {
    match action {
        ConfirmAction::DeleteEntry(id) => {
            env.session.vault().delete_entry(&id);
            env.toasts.info("Entry deleted");
        }
        ConfirmAction::DeleteOtp(id) => {
            env.session.vault().delete_otp(&id);
            env.toasts.info("Token deleted");
        }
        ConfirmAction::DeleteTemplate(id) => {
            env.session.vault().delete_template(&id);
            env.toasts.info("Template deleted");
        }
        ConfirmAction::DeleteWorkspace(id) => {
            env.session.vault().delete_workspace(&id);
            if *env.workspace == id {
                env.workspace.clear();
                env.settings.current_workspace_id.clear();
                env.save_settings();
            }
            env.toasts.info("Workspace deleted");
        }
        ConfirmAction::ClearOtp => {
            env.session.vault().clear_otp();
            env.toasts.info("All tokens deleted");
        }
        ConfirmAction::ApplyBackup(data) => {
            apply_backup(&mut env.session.vault(), *data);
            env.session.mark_dirty();
            if let Err(e) = env.session.flush() {
                env.toasts.err(format!("Save failed: {e}"));
            } else {
                env.toasts.ok("Backup imported");
            }
            let ws = env.session.vault().reconcile_workspace(env.workspace);
            *env.workspace = ws;
            return Some(Nav::To(View::Welcome));
        }
    }
    env.session.mark_dirty();
    Some(Nav::To(View::Welcome))
}

/// Menu items without frame: a tinted row on hover, text aligned left.
fn flat_menu_style(ui: &mut egui::Ui) {
    ui.style_mut().spacing.button_padding = egui::vec2(10.0, 6.0);
    let w = &mut ui.visuals_mut().widgets;
    w.inactive.weak_bg_fill = egui::Color32::TRANSPARENT;
    w.inactive.bg_stroke = egui::Stroke::NONE;
    w.hovered.bg_stroke = egui::Stroke::NONE;
    w.active.bg_stroke = egui::Stroke::NONE;
    ui.style_mut().override_text_style = None;
}

/// App icon at the top of the nav rail.
fn brand_mark(ui: &mut egui::Ui) {
    let (rect, _) = ui.allocate_exact_size(egui::vec2(36.0, 36.0), egui::Sense::hover());
    let Some(tex) = crate::ui::about::logo(ui.ctx()) else {
        return;
    };
    egui::Image::from_texture(&tex)
        .fit_to_exact_size(rect.size())
        .corner_radius(egui::CornerRadius::same(8))
        .paint_at(ui, rect);
}

/// Nav rail tab: icon tile with an accent bar on the left edge when active.
fn rail_tab(ui: &mut egui::Ui, current: &mut Tab, tab: Tab, ico: Ico, tip: &str) {
    let active = *current == tab;
    let r = rail_tile(ui, ico, tip, active);
    if r.clicked() {
        *current = tab;
    }
}

/// Nav rail action (not a tab).
fn rail_button(ui: &mut egui::Ui, ico: Ico, tip: &str) -> egui::Response {
    rail_tile(ui, ico, tip, false)
}

fn rail_tile(ui: &mut egui::Ui, ico: Ico, tip: &str, active: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(egui::vec2(44.0, 44.0), egui::Sense::click());
    let resp = resp
        .on_hover_text(tip)
        .on_hover_cursor(egui::CursorIcon::PointingHand);
    let r = egui::CornerRadius::same(theme::RADIUS_CARD);
    if active {
        ui.painter().rect_filled(rect, r, theme::INPUT_FILL_BLUE);
        let bar = egui::Rect::from_min_size(
            egui::pos2(rect.left() - 8.0, rect.top() + 8.0),
            egui::vec2(3.0, rect.height() - 16.0),
        );
        ui.painter()
            .rect_filled(bar, egui::CornerRadius::same(1), theme::PRIMARY);
    } else if resp.hovered() {
        ui.painter().rect_filled(rect, r, theme::FIELD_ROW_BG);
    }
    let color = if active {
        theme::SECONDARY
    } else if resp.hovered() {
        theme::TEXT
    } else {
        theme::LABEL
    };
    crate::glyphs::paint(ui.painter(), rect.shrink(2.0), ico, color);
    resp
}

/// Small coloured dot with the sync state as tooltip.
fn sync_dot(ui: &mut egui::Ui, color: egui::Color32, tip: &str) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(egui::vec2(44.0, 24.0), egui::Sense::click());
    ui.painter().circle_filled(rect.center(), 4.0, color);
    resp.on_hover_text(tip)
        .on_hover_cursor(egui::CursorIcon::PointingHand)
}

/// Search field with a vector magnifier and an inline clear button.
fn search_box(ui: &mut egui::Ui, search: &mut String) {
    let w = ui.available_width();
    let left = ui.available_rect_before_wrap().left();
    let resp = ui.add(
        crate::ui::widgets::input(search)
            .hint_text("Search")
            .margin(egui::vec2(34.0, 9.0))
            .desired_width(w),
    );
    let c = egui::pos2(left + 17.0, resp.rect.center().y);
    crate::glyphs::paint(
        ui.painter(),
        egui::Rect::from_center_size(c, egui::vec2(24.0, 24.0)),
        Ico::Search,
        if resp.has_focus() {
            theme::SECONDARY
        } else {
            theme::LABEL
        },
    );
    if !search.is_empty() {
        let r = egui::Rect::from_center_size(
            resp.rect.right_center() - egui::vec2(16.0, 0.0),
            egui::vec2(24.0, 24.0),
        );
        let cr = ui.interact(r, resp.id.with("clear"), egui::Sense::click());
        crate::glyphs::paint(
            ui.painter(),
            r,
            Ico::Close,
            if cr.hovered() {
                theme::TEXT
            } else {
                theme::LABEL
            },
        );
        if cr.on_hover_cursor(egui::CursorIcon::PointingHand).clicked() {
            search.clear();
        }
    }
}

fn workspace_combo(ui: &mut egui::Ui, env: &mut Env) {
    let list: Vec<(String, String)> = env
        .session
        .vault()
        .workspaces
        .iter()
        .map(|w| (w.id.clone(), w.name.clone()))
        .collect();
    if list.is_empty() {
        return;
    }
    let current = list
        .iter()
        .find(|w| w.0 == *env.workspace)
        .map(|w| w.1.clone())
        .unwrap_or_else(|| "All".into());
    let before = env.workspace.clone();
    egui::ComboBox::from_id_salt("ws")
        .selected_text(current)
        .width(150.0)
        .show_ui(ui, |ui| {
            ui.selectable_value(env.workspace, String::new(), "All");
            for (id, name) in &list {
                ui.selectable_value(env.workspace, id.clone(), name);
            }
        });
    if *env.workspace != before {
        env.settings.current_workspace_id = env.workspace.clone();
        env.save_settings();
    }
}

/// The active tag filter above the password list; its "x" removes the filter.
fn tag_filter_chip(ui: &mut egui::Ui, tag_filter: &mut Option<String>) {
    let Some(tag) = tag_filter.as_deref() else {
        return;
    };
    if removable_chip(ui, tag, "Remove filter") {
        *tag_filter = None;
    }
    ui.add_space(4.0);
}

/// Sort menu for the password list; the choice is saved in the settings.
fn sort_combo(ui: &mut egui::Ui, env: &mut Env) {
    let mut sort = env.settings.entry_sort;
    egui::ComboBox::from_id_salt("entry_sort")
        .selected_text(sort.label())
        .show_ui(ui, |ui| {
            for s in EntrySort::ALL {
                ui.selectable_value(&mut sort, s, s.label());
            }
        })
        .response
        .on_hover_text("Sort passwords");
    if sort != env.settings.entry_sort {
        env.settings.entry_sort = sort;
        env.save_settings();
    }
}

fn entry_list(
    ui: &mut egui::Ui,
    env: &mut Env,
    search: &str,
    tag: Option<&str>,
    view: &View,
) -> Option<Nav> {
    struct Row {
        id: String,
        title: String,
        sub: String,
        icon: Option<String>,
        color: Option<String>,
        created: i64,
        updated: i64,
    }
    let sort = env.settings.entry_sort;
    let rows: Vec<Row> = {
        let v = env.session.vault();
        let ws = env.workspace.clone();
        let mut r: Vec<Row> = v
            .search_entries(search, Some(&ws))
            .into_iter()
            .filter(|e| tag.is_none_or(|t| e.has_tag(t)))
            .map(|e| {
                // First visible plain value as subtitle; the icon is the entry's own.
                let sub = e
                    .fields
                    .values()
                    .filter(|f| {
                        !f.sensitive
                            && f.field_type != FieldType::PASSWORD
                            && f.field_type != FieldType::SECTION
                            && f.field_type != FieldType::FILE
                    })
                    .find_map(|f| Some(f.value.clone()).filter(|s| !s.is_empty() && *s != e.title))
                    .unwrap_or_default();
                let (icon, color) = (e.icon.clone(), e.icon_color.clone());
                Row {
                    id: e.id.clone(),
                    title: e.title.clone(),
                    sub,
                    icon,
                    color,
                    created: e.created,
                    updated: e.updated,
                }
            })
            .collect();
        // Ties (and the default order) fall back to the title.
        r.sort_by(|a, b| {
            let by_title = a.title.to_lowercase().cmp(&b.title.to_lowercase());
            match sort {
                EntrySort::Alphabetical => by_title,
                EntrySort::Created => b.created.cmp(&a.created).then(by_title),
                EntrySort::Updated => b.updated.cmp(&a.updated).then(by_title),
            }
        });
        r
    };
    let selected = match view {
        View::Entry(s) => Some(s.id.as_str()),
        View::EditEntry(f) if !f.is_new => Some(f.entry.id.as_str()),
        _ => None,
    };
    if rows.is_empty() {
        ui.add_space(24.0);
        ui.vertical_centered(|ui| {
            muted(
                ui,
                if search.is_empty() && tag.is_none() {
                    "Nothing here yet. Use “+ New password”."
                } else {
                    "No matches."
                },
            )
        });
    }
    let mut nav = None;
    egui::ScrollArea::vertical()
        .auto_shrink([false, false])
        .show(ui, |ui| {
            for r in &rows {
                let is_sel = selected == Some(r.id.as_str());
                let fill = if is_sel {
                    theme::INPUT_FILL_BLUE
                } else {
                    theme::FIELD_ROW_BG
                };
                let resp = egui::Frame::new()
                    .fill(fill)
                    .stroke(egui::Stroke::new(
                        1.0_f32,
                        if is_sel {
                            theme::PRIMARY
                        } else {
                            theme::FIELD_ROW_BORDER
                        },
                    ))
                    .corner_radius(egui::CornerRadius::same(theme::RADIUS_CARD))
                    .inner_margin(egui::Margin::symmetric(10, 8))
                    .show(ui, |ui| {
                        ui.set_width(ui.available_width());
                        ui.horizontal(|ui| {
                            icon_badge(ui, r.icon.as_deref(), r.color.as_deref(), 34.0);
                            ui.vertical(|ui| {
                                ui.spacing_mut().item_spacing.y = 1.0;
                                ui.label(
                                    RichText::new(&r.title).family(theme::semibold()).size(14.0),
                                );
                                if !r.sub.is_empty() {
                                    muted(ui, &r.sub);
                                }
                            });
                        });
                    })
                    .response
                    .interact(egui::Sense::click());
                if resp.clicked() {
                    nav = Some(Nav::To(View::Entry(EntryViewState::new(&r.id))));
                }
            }
        });
    nav
}

fn welcome(ui: &mut egui::Ui, env: &mut Env) -> Option<Nav> {
    ui.add_space(40.0);
    ui.vertical_centered(|ui| {
        let (rect, _) = ui.allocate_exact_size(egui::vec2(64.0, 64.0), egui::Sense::hover());
        ui.painter().rect_filled(
            rect,
            egui::CornerRadius::same(theme::RADIUS_CARD),
            theme::INPUT_FILL_BLUE,
        );
        ui.painter().rect_stroke(
            rect,
            egui::CornerRadius::same(theme::RADIUS_CARD),
            egui::Stroke::new(1.0_f32, theme::PRIMARY.gamma_multiply(0.5)),
            egui::StrokeKind::Inside,
        );
        crate::glyphs::paint(ui.painter(), rect, Ico::Lock, theme::SECONDARY);
        ui.add_space(8.0);
        heading(ui, "Your vault is unlocked");
        muted(ui, "Select an item on the left or create a new one.");
        ui.add_space(12.0);
        let v = env.session.vault();
        muted(
            ui,
            &format!(
                "{} passwords · {} tokens · {} templates · {} workspaces",
                v.entries.len(),
                v.otp.len(),
                v.templates.len(),
                v.workspaces.len()
            ),
        );
        let _ = icons::ICONS.len();
    });
    None
}

impl eframe::App for ParanoidApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        self.handle_tray(ctx);
        self.wait_for_sync_to_quit(ctx);
        self.track_activity(ctx);
        self.report_sync();
        match self.screen {
            Screen::Main => self.main_ui(ctx),
            Screen::Create | Screen::Unlock => {
                let mode = if matches!(self.screen, Screen::Create) {
                    Mode::Create
                } else {
                    Mode::Unlock
                };
                let mut aenv = AuthEnv {
                    vault_dir: self.paths.vault_dir.clone(),
                    device_id: self.settings.device_id.clone(),
                    throttle: &mut self.throttle,
                    started: self.started,
                    repaint: self.repaint.clone(),
                };
                if let Some(v) = auth_screen(ctx, mode, &mut self.auth, &mut aenv) {
                    if let Err(e) = self.settings.save(&self.paths.settings_path) {
                        self.toasts.err(format!("Cannot save settings: {e}"));
                    }
                    self.on_unlocked(v);
                    ctx.request_repaint();
                }
            }
        }
        draw_toasts(ctx, &mut self.toasts);
    }

    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        self.lock();
        // The vault is saved and locked: leave now instead of waiting for the
        // tray and sync threads to be torn down, which could hang the app.
        std::process::exit(0);
    }
}

#[allow(dead_code)]
fn _keep(_: fn(&mut Env)) {
    let _ = restart_sync;
}
