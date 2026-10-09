mod app;
mod clipboard;
mod dialogs;
mod icons;
mod keyring_store;
mod paths;
mod session;
mod theme;
mod tray;
mod ui;
mod view;

use app::{Options, ParanoidApp};
use eframe::egui;

fn parse_args() -> Options {
    let mut o = Options::default();
    let mut a = std::env::args().skip(1);
    while let Some(arg) = a.next() {
        match arg.as_str() {
            "--data-dir" => o.data_dir = a.next().map(Into::into),
            "--config-dir" => o.config_dir = a.next().map(Into::into),
            "--no-keyring" => o.no_keyring = true,
            "--no-tray" => o.no_tray = true,
            "-h" | "--help" => {
                println!("paranoid [--data-dir DIR] [--config-dir DIR] [--no-keyring] [--no-tray]\n\n  --data-dir DIR    folder that contains the 'Paranoid' vault folder (default: Documents)\n  --config-dir DIR  folder for settings.json\n  --no-keyring      keep secrets only in the encrypted file, never in the OS keyring\n  --no-tray         no tray icon: closing the window quits the app");
                std::process::exit(0);
            }
            other => eprintln!("ignoring unknown argument: {other}"),
        }
    }
    o
}

fn main() -> eframe::Result {
    let opts = parse_args();
    let native = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_title("Paranoid Password Manager")
            .with_inner_size([1100.0, 720.0])
            .with_min_inner_size([760.0, 480.0]),
        ..Default::default()
    };
    eframe::run_native(
        "Paranoid Password Manager",
        native,
        Box::new(move |cc| Ok(Box::new(ParanoidApp::new(&cc.egui_ctx, opts.clone())))),
    )
}
