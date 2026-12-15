//! System tray icon: lets the app stay resident after the window is closed.
//!
//! Linux uses the StatusNotifierItem D-Bus protocol (`ksni`, no native libs),
//! Windows and macOS use `tray-icon`. When no tray host is available the
//! tray is simply not started and closing the window quits the app.

use eframe::egui;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::Arc;

const ICON_PNG: &[u8] = include_bytes!("../assets/icon-256.png");
#[cfg(target_os = "linux")]
const TRAY_ID: &str = "paranoid-password-manager";
const TRAY_TITLE: &str = "Paranoid Password Manager";

/// True when winit will pick the Wayland backend (it prefers it whenever
/// `WAYLAND_DISPLAY` is set).
fn is_wayland() -> bool {
    cfg!(target_os = "linux") && std::env::var_os("WAYLAND_DISPLAY").is_some_and(|v| !v.is_empty())
}

/// Hides the window. Wayland has no way to hide a toplevel (winit ignores
/// `Visible(false)` there), so it is minimized instead.
pub fn hide_window(ctx: &egui::Context) {
    if is_wayland() {
        ctx.send_viewport_cmd(egui::ViewportCommand::Minimized(true));
        return;
    }
    ctx.send_viewport_cmd(egui::ViewportCommand::Visible(false));
}

/// Shows and focuses the window again (undoes `hide_window`).
pub fn show_window(ctx: &egui::Context) {
    ctx.send_viewport_cmd(egui::ViewportCommand::Visible(true));
    ctx.send_viewport_cmd(egui::ViewportCommand::Minimized(false));
    ctx.send_viewport_cmd(egui::ViewportCommand::Focus);
    ctx.request_repaint();
}

/// Requests coming from the tray menu that the app must handle on its UI thread.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayAction {
    /// Hide the window to the tray (locks the vault unless an auto-lock timeout is set).
    Hide,
    /// Lock the vault now.
    Lock,
    /// Start a sync now.
    Sync,
    /// Quit the application for real.
    Quit,
}

/// Handle to a running tray icon.
pub struct Tray {
    rx: Receiver<TrayAction>,
    hidden: Arc<AtomicBool>,
    shared: Shared,
    _backend: Backend,
}

impl Tray {
    /// Starts the tray icon; returns `None` when the platform has no tray host.
    pub fn start(ctx: &egui::Context) -> Option<Self> {
        let (tx, rx) = channel();
        let hidden = Arc::new(AtomicBool::new(false));
        let shared = Shared {
            tx,
            hidden: hidden.clone(),
            ctx: ctx.clone(),
        };
        match Backend::start(shared.clone()) {
            Ok(backend) => Some(Self {
                rx,
                hidden,
                shared,
                _backend: backend,
            }),
            Err(e) => {
                eprintln!("tray icon not available, closing the window will quit: {e}");
                None
            }
        }
    }

    /// Next pending menu request, if any.
    pub fn poll(&self) -> Option<TrayAction> {
        self.rx.try_recv().ok()
    }

    /// Callback that shows and focuses the window; safe to call from any thread.
    pub fn show_handle(&self) -> Arc<dyn Fn() + Send + Sync> {
        let shared = self.shared.clone();
        Arc::new(move || shared.show())
    }

    /// Records that the window is hidden in the tray (or visible again).
    pub fn set_hidden(&self, hidden: bool) {
        self.hidden.store(hidden, Ordering::SeqCst);
    }
}

/// State shared with the tray backend (which may run on another thread).
#[derive(Clone)]
struct Shared {
    tx: Sender<TrayAction>,
    hidden: Arc<AtomicBool>,
    ctx: egui::Context,
}

impl Shared {
    /// Left click on the icon: show the window if hidden, otherwise hide it.
    fn toggle(&self) {
        if self.hidden.load(Ordering::SeqCst) {
            self.show();
        } else {
            self.send(TrayAction::Hide);
        }
    }

    /// Shows and focuses the window. Done here (not in `update`) because a
    /// hidden window may not run its update loop.
    fn show(&self) {
        self.hidden.store(false, Ordering::SeqCst);
        show_window(&self.ctx);
    }

    /// Forwards a request to the app. While the window is hidden the vault is
    /// either locked or already saved (edits need the window), so quitting then
    /// can exit right away, except that a running sync is let to finish first.
    fn send(&self, action: TrayAction) {
        if action == TrayAction::Quit && self.hidden.load(Ordering::SeqCst) {
            std::thread::spawn(|| {
                while paranoid_core::sync::sync_busy() {
                    std::thread::sleep(std::time::Duration::from_millis(200));
                }
                std::process::exit(0);
            });
            return;
        }
        let _ = self.tx.send(action);
        self.ctx.request_repaint();
    }
}

/// Decodes the bundled icon to straight RGBA8 pixels.
fn load_icon_rgba() -> Result<(Vec<u8>, u32, u32), String> {
    let mut decoder = png::Decoder::new(std::io::Cursor::new(ICON_PNG));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().map_err(|e| e.to_string())?;
    let mut buf = vec![0; reader.output_buffer_size().ok_or("icon too large")?];
    let info = reader.next_frame(&mut buf).map_err(|e| e.to_string())?;
    buf.truncate(info.buffer_size());
    let rgba = match info.color_type {
        png::ColorType::Rgba => buf,
        png::ColorType::Rgb => buf
            .as_chunks::<3>()
            .0
            .iter()
            .flat_map(|p| [p[0], p[1], p[2], 255])
            .collect(),
        other => return Err(format!("unsupported icon color type {other:?}")),
    };
    Ok((rgba, info.width, info.height))
}

#[cfg(any(windows, target_os = "macos"))]
use desktop::Backend;
#[cfg(target_os = "linux")]
use linux::Backend;
#[cfg(not(any(target_os = "linux", windows, target_os = "macos")))]
use none::Backend;

#[cfg(target_os = "linux")]
mod linux {
    use super::*;
    use ksni::blocking::TrayMethods;
    use ksni::menu::{MenuItem, StandardItem};

    struct Sni(Shared);

    impl ksni::Tray for Sni {
        fn id(&self) -> String {
            TRAY_ID.into()
        }

        fn title(&self) -> String {
            TRAY_TITLE.into()
        }

        fn icon_pixmap(&self) -> Vec<ksni::Icon> {
            let Ok((mut data, w, h)) = load_icon_rgba() else {
                return vec![];
            };
            // StatusNotifierItem wants ARGB32
            for px in data.as_chunks_mut::<4>().0 {
                px.rotate_right(1);
            }
            vec![ksni::Icon {
                width: w as i32,
                height: h as i32,
                data,
            }]
        }

        fn activate(&mut self, _x: i32, _y: i32) {
            self.0.toggle();
        }

        fn menu(&self) -> Vec<MenuItem<Self>> {
            let item = |label: &str, f: fn(&Shared)| -> MenuItem<Self> {
                StandardItem {
                    label: label.into(),
                    activate: Box::new(move |t: &mut Self| f(&t.0)),
                    ..Default::default()
                }
                .into()
            };
            vec![
                item("Show / Hide", Shared::toggle),
                item("Lock now", |s| s.send(TrayAction::Lock)),
                item("Sync now", |s| s.send(TrayAction::Sync)),
                MenuItem::Separator,
                item("Quit", |s| s.send(TrayAction::Quit)),
            ]
        }
    }

    pub struct Backend(#[allow(dead_code)] ksni::blocking::Handle<Sni>);

    impl Backend {
        pub fn start(shared: Shared) -> Result<Self, String> {
            Sni(shared).spawn().map(Self).map_err(|e| e.to_string())
        }
    }
}

#[cfg(any(windows, target_os = "macos"))]
mod desktop {
    use super::*;
    use tray_icon::menu::{Menu, MenuEvent, MenuItem};
    use tray_icon::{
        Icon, MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent,
    };

    /// Must be created on the main thread (the eframe creator closure is).
    pub struct Backend(#[allow(dead_code)] TrayIcon);

    impl Backend {
        pub fn start(shared: Shared) -> Result<Self, String> {
            let (rgba, w, h) = load_icon_rgba()?;
            let icon = Icon::from_rgba(rgba, w, h).map_err(|e| e.to_string())?;
            let toggle = MenuItem::new("Show / Hide", true, None);
            let lock = MenuItem::new("Lock now", true, None);
            let sync = MenuItem::new("Sync now", true, None);
            let quit = MenuItem::new("Quit", true, None);
            let menu = Menu::new();
            menu.append_items(&[
                &toggle,
                &lock,
                &sync,
                &tray_icon::menu::PredefinedMenuItem::separator(),
                &quit,
            ])
            .map_err(|e| e.to_string())?;

            let (t_id, l_id, s_id, q_id) = (
                toggle.id().clone(),
                lock.id().clone(),
                sync.id().clone(),
                quit.id().clone(),
            );
            let menu_shared = shared.clone();
            MenuEvent::set_event_handler(Some(move |e: MenuEvent| {
                if e.id == t_id {
                    menu_shared.toggle();
                } else if e.id == l_id {
                    menu_shared.send(TrayAction::Lock);
                } else if e.id == s_id {
                    menu_shared.send(TrayAction::Sync);
                } else if e.id == q_id {
                    menu_shared.send(TrayAction::Quit);
                }
            }));
            TrayIconEvent::set_event_handler(Some(move |e: TrayIconEvent| {
                if let TrayIconEvent::Click {
                    button: MouseButton::Left,
                    button_state: MouseButtonState::Up,
                    ..
                } = e
                {
                    shared.toggle();
                }
            }));

            let tray = TrayIconBuilder::new()
                .with_tooltip(TRAY_TITLE)
                .with_icon(icon)
                .with_menu(Box::new(menu))
                .with_menu_on_left_click(false)
                .build()
                .map_err(|e| e.to_string())?;
            Ok(Self(tray))
        }
    }
}

#[cfg(not(any(target_os = "linux", windows, target_os = "macos")))]
mod none {
    use super::*;

    pub struct Backend;

    impl Backend {
        pub fn start(_shared: Shared) -> Result<Self, String> {
            Err("unsupported platform".into())
        }
    }
}
