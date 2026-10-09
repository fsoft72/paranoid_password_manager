fn main() {
    // Embed the application icon into the Windows executable.
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        #[cfg(windows)]
        {
            let mut res = winresource::WindowsResource::new();
            res.set_icon("assets/icon.ico");
            res.set("ProductName", "Paranoid Password Manager");
            res.set("FileDescription", "Paranoid Password Manager");
            let _ = res.compile();
        }
    }
}
